import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications
import Combine

final class Panel: NSPanel { override var canBecomeKey: Bool { true } }

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    let engine = Engine(), gauges = Gauges(), host = Host(), prefs = UserDefaults.standard, screen = Screen()
    var status: NSStatusItem!, window: NSWindow!, panel: Panel!
    var titles: AnyCancellable?, eco = false, pushPending = false, activity: NSObjectProtocol?, hideAt: DispatchWorkItem?
    /// Nouvelle version de MAJ 3 Clics trouvée, déjà annoncée, et remplacement en cours (voir Update.swift).
    var newer: String?, announced: String?, replacing = false
    /// Essai automatique : ni notification, ni ouverture à la connexion, et aucun échange avec la vraie appli.
    static let test = Log.testFolder != nil, quitName = Notification.Name("fr.maj3clics.quit" + (test ? ".essai" : ""))
    let quiet = CommandLine.arguments.contains("--discret")

    func applicationDidFinishLaunching(_ n: Notification) {
        // Une seule copie à la fois.
        if !Self.test, let id = Bundle.main.bundleIdentifier, let o = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            o.activate(options: []); DistributedNotificationCenter.default().postNotificationName(.init("fr.maj3clics.show"), object: nil, deliverImmediately: true)
            if Self.updateAsked { DistributedNotificationCenter.default().postNotificationName(Self.updateName, object: nil, deliverImmediately: true) }
            exit(0)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showWindow), name: .init("fr.maj3clics.show"), object: nil)
        // Utilisé par l'installateur : « --quitter » demande la vraie fermeture, refusée pendant une opération.
        DistributedNotificationCenter.default().addObserver(forName: Self.quitName, object: nil, queue: .main) { [weak self] _ in if self?.engine.busy == false { self?.quitForReal() } }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(updateNow), name: Self.updateName, object: nil)
        prefs.register(defaults: ["daily": true, "self": true])
        screen.send = { [weak self] c, b in self?.command(c, b) }
        buildMenu(); buildStatus(); buildWindow(); buildPanel()

        engine.changed = { [weak self] in DispatchQueue.main.async { self?.push() } }
        engine.openApps = { Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path }) }
        engine.hostApps = { [host] in host.apps() }
        engine.storeUpdateAll = AppStoreRobot.run
        engine.emptyTrash = {
            var e: NSDictionary?
            DispatchQueue.main.sync { _ = NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&e) }
            // -128 : tu as répondu non au Finder ; -1743 : autorisation refusée.
            if let n = e?[NSAppleScript.errorNumber] as? Int { throw Fail(n == -128 ? "Annulé." : n == -1743 ? "Autorise MAJ 3 Clics à piloter le Finder, dans Réglages, Automatisation." : "Le Finder n'a pas pu vider la corbeille.") }
        }
        engine.quit = { path in
            let l = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == path }
            // Demande polie : l'appli peut proposer d'enregistrer. Jamais de fermeture forcée.
            DispatchQueue.main.sync { l.forEach { $0.terminate() } }
            for _ in 0..<60 { if l.allSatisfy({ $0.isTerminated }) { return true }; Thread.sleep(forTimeInterval: 0.5) }
            return false
        }
        engine.reopen = { path in
            let c = NSWorkspace.OpenConfiguration(); c.activates = false
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: c)
        }
        engine.keepAwake = { [weak self] on in
            guard let self = self else { return }
            if on { self.activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Mises à jour en cours") }
            else if let a = self.activity { ProcessInfo.processInfo.endActivity(a); self.activity = nil }
        }
        engine.finished = { [weak self] t, s, auto in DispatchQueue.main.async { self?.done(t, s, auto) } }

        if !Self.test {
            UNUserNotificationCenter.current().delegate = self
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        }
        if !Self.test, !prefs.bool(forKey: "installed") { prefs.set(true, forKey: "installed"); setLogin(true) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in self?.daily() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.daily() }

        if Self.updateAsked { updateNow() } else { startUpdateChecks() }
        DispatchQueue.global().async { [weak self] in self?.readEco() }
        #if DEMO
        engine.makeProviders = Demo.providers; start { engine.scan() }
        #endif

        // Ouverte par macOS à la connexion : on reste dans la barre des menus.
        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin && !quiet { showWindow() }
    }

    // MARK: Fenêtres

    func buildWindow() {
        // Barre latérale, barre d'outils, verre et couleurs sont ceux de macOS.
        let c = NSHostingController(rootView: MainView(m: screen))
        c.sizingOptions = []; c.sceneBridgingOptions = [.all]
        window = NSWindow(contentViewController: c)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        titles = screen.$tab.sink { [weak self] t in self?.window.title = (t ?? .maj).title }
        window.toolbarStyle = .unified
        window.setContentSize(MainView.size); window.contentMinSize = MainView.least
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center(); window.setFrameAutosaveName("fenetre")
    }
    func buildPanel() {
        panel = Panel(contentRect: NSRect(origin: .zero, size: FollowView.size(false)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.contentView = FollowView.glass(screen)
    }
    /// En haut à droite de l'écran, ou là où tu l'as laissée.
    func placePanel(_ size: NSSize) {
        let shown = panel.isVisible, f = panel.frame
        var o = NSPoint(x: f.maxX - size.width, y: f.maxY - size.height)
        if !shown {
            if let s = prefs.string(forKey: "panel") { let p = NSPointFromString(s); o = NSPoint(x: p.x - size.width, y: p.y - size.height) }
            let r = NSRect(origin: o, size: size)
            if prefs.string(forKey: "panel") == nil || !NSScreen.screens.contains(where: { $0.visibleFrame.contains(r) }), let v = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
                o = NSPoint(x: v.maxX - size.width - 16, y: v.maxY - size.height - 12)
            }
        }
        panel.setFrame(NSRect(origin: o, size: size), display: true, animate: shown)
    }
    func showPanel() {
        hideAt?.cancel(); hideAt = nil
        if panel.isVisible { return }
        placePanel(FollowView.size(screen.small))
        panel.orderFrontRegardless()
    }
    func hidePanel() {
        if panel.isVisible { prefs.set(NSStringFromPoint(NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)), forKey: "panel") }
        panel.orderOut(nil)
    }

    @objc func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        push()
    }
    /// Quitter (⌘Q ou le Dock) ferme la fenêtre : l'icône reste en haut. « Quitter complètement » est dans son menu.
    var reallyQuit = false
    @objc func quitForReal() { reallyQuit = true; NSApp.terminate(nil) }
    /// macOS ferme la session, redémarre ou s'éteint : ne pas le retenir.
    static var systemIsClosing: Bool { NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(0x7768793F)) != nil } // 'why?'
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { showWindow(); return true }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        if !reallyQuit && !Self.systemIsClosing { window.close(); return .terminateCancel }
        reallyQuit = false
        guard engine.phase == .installing || engine.phase == .optimizing else { return .terminateNow }
        let a = NSAlert(); a.messageText = "Une opération est en cours"; a.informativeText = "Quitter maintenant peut laisser une appli à moitié installée."
        a.addButton(withTitle: "La laisser finir"); a.addButton(withTitle: "Quitter quand même")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    // MARK: Barre des menus

    func buildMenu() {
        let m = NSMenu(), a = NSMenuItem(), w = NSMenuItem(), am = NSMenu(), wm = NSMenu(title: "Fenêtre")
        am.addItem(withTitle: "À propos de MAJ 3 Clics", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let u = NSMenuItem(title: Self.checkTitle, action: #selector(checkUpdate), keyEquivalent: ""); u.target = self; am.addItem(u)
        am.addItem(.separator())
        let s = NSMenuItem(title: "Réglages…", action: #selector(showSettings), keyEquivalent: ","); s.target = self; am.addItem(s)
        am.addItem(.separator())
        am.addItem(withTitle: "Masquer MAJ 3 Clics", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        am.addItem(withTitle: "Fermer (reste en haut)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        wm.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        wm.addItem(withTitle: "Réduire", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        a.submenu = am; w.submenu = wm; m.addItem(a); m.addItem(w); NSApp.mainMenu = m
    }
    /// Symbole système, blanc ou noir selon le fond, comme les autres icônes de la barre.
    static func icon(_ filled: Bool) -> NSImage? {
        let i = NSImage(systemSymbolName: filled ? "arrow.down.circle.fill" : "arrow.down.circle", accessibilityDescription: "MAJ 3 Clics")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
        i?.isTemplate = true
        return i
    }
    func buildStatus() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = Self.icon(false); status.button?.imagePosition = .imageLeading
        status.button?.target = self; status.button?.action = #selector(clicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        status.button?.setAccessibilityLabel("MAJ 3 Clics")
    }
    @objc func clicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true else {
            if window.isVisible && window.isKeyWindow { window.close() } else { showWindow() }
            return
        }
        let m = NSMenu()
        func add(_ t: String, _ s: Selector) { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; m.addItem(i) }
        add("Ouvrir", #selector(showWindow))
        if engine.busy { add("Afficher le suivi", #selector(follow)) } else { add("Rechercher maintenant", #selector(scanNow)) }
        m.addItem(.separator())
        if replacing { m.addItem(withTitle: "Mise à jour de MAJ 3 Clics en cours…", action: nil, keyEquivalent: "") }
        else {
            add(Self.checkTitle, #selector(checkUpdate))
            if let v = newer { add("Installer la mise à jour \(v) de MAJ 3 Clics", #selector(installUpdate)) }
        }
        m.addItem(.separator())
        add("Quitter complètement", #selector(quitForReal))
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: (status.button?.bounds.height ?? 22) + 5), in: status.button)
    }
    @objc func follow() { showPanel() }
    @objc func scanNow() { start { engine.scan() } }

    // MARK: Rythme

    /// Toute tâche de fond ouvre le suivi flottant.
    func start(_ f: () -> Void) { if replacing { return }; f(); if engine.busy { showPanel(); push() } }
    func daily() {
        guard !Self.test, prefs.bool(forKey: "daily"), !engine.busy, !replacing, !window.isVisible else { return }
        if Date().timeIntervalSince1970 - prefs.double(forKey: "lastAuto") < 86400 { return }
        prefs.set(Date().timeIntervalSince1970, forKey: "lastAuto")
        start { engine.scan(auto: true) }
    }
    func tick() {
        if engine.busy { push() }
        if window.isVisible && window.occlusionState.contains(.visible) { screen.live = gauges.read() }
    }
    func done(_ title: String, _ text: String, _ auto: Bool) {
        push()
        let ready = engine.items.contains { $0.selected && $0.installable && $0.state == .waiting }
        status.button?.image = Self.icon(ready)
        // La fenêtre d'Apple attend un clic : le suivi reste.
        if engine.phase != .done || !engine.items.contains(where: { $0.state == .user || $0.state == .failed }) {
            let w = DispatchWorkItem { [weak self] in if self?.engine.busy == false { self?.hidePanel() } }
            hideAt = w; DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
        }
        if window.isKeyWindow || (auto && !ready) { return }
        let c = UNMutableNotificationContent(); c.title = title; c.body = text
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "etat", content: c, trigger: nil))
    }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler h: @escaping () -> Void) {
        let update = r.notification.request.identifier == Self.updateNote && r.actionIdentifier == UNNotificationDefaultActionIdentifier
        DispatchQueue.main.async { if update { self.installUpdate() } else { self.showWindow() } }
        h()
    }
    /// Sans ceci, macOS cache l'annonce d'une nouvelle version quand la fenêtre est devant.
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) {
        h(n.request.identifier == Self.updateNote ? [.banner, .list] : [])
    }

    // MARK: Échanges avec l'écran

    func push() {
        if pushPending { return }
        pushPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [self] in
            pushPending = false
            var s = engine.snapshot()
            s["prefs"] = ["login": SMAppService.mainApp.status == .enabled, "daily": prefs.bool(forKey: "daily"), "self": prefs.bool(forKey: "self"), "fast": FastUI.on, "eco": eco]
            s["version"] = Self.version; s["newer"] = newer ?? ""; s["replacing"] = replacing
            screen.s = s
            status.button?.title = engine.busy ? " \(s["pct"] ?? 0) %" : ""
        }
    }
    func readEco() {
        let v = Optimize.lowPower(Shell.text("/usr/bin/pmset", ["-g", "custom"]))
        DispatchQueue.main.async { self.eco = v; self.push() }
    }
    func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { Log.write("Ouverture au démarrage : \(error.localizedDescription)") }
    }
    @objc func showSettings() { screen.tab = .reglages; showWindow() }
    func command(_ cmd: String, _ b: [String: Any]) {
        switch cmd {
        case "scan": start { engine.scan() }
        case "health": start { engine.checkHealth() }
        case "install": start { engine.install(closeApps: b["close"] as? Bool ?? false) }
        case "optimize": start { engine.optimize() }
        case "pick": engine.pick(b["id"] as? String ?? "", b["on"] as? Bool ?? false)
        case "closeApp": start { engine.close(b["path"] as? String ?? "") }
        case "set":
            let on = b["on"] as? Bool ?? false
            if b["key"] as? String == "fast" { start { engine.setting(on ? "Raccourcir les animations" : "Remettre les animations") { try FastUI.set(on) } } }
            else {
                start { engine.setting(on ? "Économiser la batterie" : "Remettre la puissance normale") { [weak self] in
                    guard try Optimize.admin([on ? "eco1" : "eco0"], why: "MAJ 3 Clics change le mode d'énergie sur batterie.").count == 1 else { throw Fail("macOS a refusé le réglage.") }
                    self?.readEco()
                } }
            }
        case "stop": engine.stop()
        case "selectAll": engine.selectAll(b["on"] as? Bool ?? false)
        case "select": engine.select(b["id"] as? String ?? "", b["on"] as? Bool ?? false)
        case "hide": window.close(); showPanel(); push()
        case "show": showWindow()
        case "closeOverlay": hidePanel()
        case "size": screen.small = b["small"] as? Bool ?? false; placePanel(FollowView.size(screen.small))
        case "update": if newer == nil { checkUpdate() } else { installUpdate() }
        case "github": open(SelfUpdate.page)
        case "log": NSWorkspace.shared.activateFileViewerSelecting([Log.file])
        case "perm": open(Links.appManagement)
        case "axperm": open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case "pref":
            let on = b["on"] as? Bool ?? false
            switch b["key"] as? String {
            case "login": setLogin(on)
            case "self": prefs.set(on, forKey: "self"); if on { dailyUpdate() }
            default: prefs.set(on, forKey: "daily")
            }
            push()
        case "open": if let c = engine.checks.first(where: { $0.id == b["id"] as? String }) { open(c.link) }
        default: break
        }
    }
    func open(_ link: String) {
        if link == "do:tab" { screen.tab = .opti; showWindow() }
        else if link.hasPrefix("do:svc-") { var next: String?; start { next = engine.calm(String(link.dropFirst(7))) }; if let n = next { open(n) } }
        else if link.hasPrefix("do:") { start { engine.optimize(only: String(link.dropFirst(3))) } }
        else if link == "restart" {
            // macOS affiche sa propre confirmation.
            let s = NSAppleScript(source: "tell application \"loginwindow\" to «event aevtrrst»"); s?.executeAndReturnError(nil)
        } else if link.hasPrefix("app:") {
            let n = String(link.dropFirst(4))
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/\(n).app"))
        } else if let u = URL(string: link) { NSWorkspace.shared.open(u) }
    }
}

// Essai sans écran : écrit ce que l'appli trouve, n'installe rien.
if CommandLine.arguments.contains("--rapport") {
    let e = Engine(), s = DispatchSemaphore(value: 0)
    e.finished = { _, _, _ in s.signal() }
    e.scan(); s.wait()
    let d = try! JSONSerialization.data(withJSONObject: e.snapshot(), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    print(String(decoding: d, as: UTF8.self))
    exit(0)
}
if CommandLine.arguments.contains("--quitter") {
    DistributedNotificationCenter.default().postNotificationName(App.quitName, object: nil, deliverImmediately: true)
    Thread.sleep(forTimeInterval: 0.5); exit(0)
}
let app = NSApplication.shared, delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
