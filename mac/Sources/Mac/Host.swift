import AppKit
import ApplicationServices

/// Applis ouvertes, avec ce qu'il faut pour ne jamais fermer celles qui servent.
final class Host {
    private var used: [String: Date] = [:]
    private let lock = NSLock()
    private var token: NSObjectProtocol?

    init() {
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self = self, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let p = a.bundleURL?.path else { return }
            self.lock.lock(); self.used[p] = Date(); self.lock.unlock()
        }
    }
    func apps() -> [HostApp] {
        var visible = Set<pid_t>()
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            if w[kCGWindowLayer as String] as? Int == 0, let p = w[kCGWindowOwnerPID as String] as? Int { visible.insert(pid_t(p)) }
        }
        lock.lock(); let u = used; lock.unlock()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // .regular : les applis de la barre des menus (Split, Batterie...) ne sont jamais touchées.
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current }.compactMap { a in
            guard let p = a.bundleURL?.path else { return nil }
            let seen = [u[p], a.launchDate].compactMap { $0 }.max()
            return HostApp(path: p, name: a.localizedName ?? (p as NSString).lastPathComponent, bundleID: a.bundleIdentifier ?? "", front: a.processIdentifier == front,
                           visible: visible.contains(a.processIdentifier), recent: seen.map { Date().timeIntervalSince($0) < 900 } ?? false)
        }
    }
}

/// Clique sur « Tout mettre à jour » dans l'App Store, comme tu le ferais. Demande l'autorisation Accessibilité, une fois.
enum AppStoreRobot {
    static let id = "com.apple.AppStore"
    static let labels = ["tout mettre à jour", "tout mettre a jour", "update all"]

    static func attribute(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    static func text(_ e: AXUIElement) -> String {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { attribute(e, $0) as? String }.joined(separator: " ").lowercased()
    }
    /// Bouton visible dans la fenêtre. Recherche bornée.
    static func button(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 3)
        var queue = (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [], i = 0
        while i < queue.count && i < 6000 {
            let e = queue[i]; i += 1
            if attribute(e, kAXRoleAttribute) as? String == kAXButtonRole as String {
                var t = text(e)
                if t.isEmpty, let kids = attribute(e, kAXChildrenAttribute) as? [AXUIElement] { t = kids.map(text).joined(separator: " ") }
                if labels.contains(where: { t.contains($0) }) { return e }
            }
            queue += (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        }
        return nil
    }
    static func pid() -> pid_t? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier }

    static func run(_ targets: [StoreProvider.Target], _ progress: @escaping Progress, _ stop: @escaping () -> Bool) throws -> Outcome {
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            return Outcome(state: .user, message: "Autorise MAJ 3 Clics dans Accessibilité, une seule fois, puis relance")
        }
        progress("Ouverture de l'App Store", -1)
        _ = try Shell.run("/usr/bin/open", ["macappstore://showUpdatesPage"])
        func left() -> [StoreProvider.Target] { targets.filter { t in InstalledApp.read(t.path).map { Version.newer(t.version, than: $0.short) } ?? false } }
        var found: AXUIElement?
        for _ in 0..<25 {
            if stop() { throw Fail("Arrêté.") }
            Thread.sleep(forTimeInterval: 1.5)
            if let p = pid(), let b = button(p) { found = b; break }
        }
        guard let b = found else {
            return left().isEmpty ? Outcome(state: .done, message: "Rien à mettre à jour dans l'App Store") : Outcome(state: .user, message: "Je ne trouve pas le bouton : clique sur « Tout mettre à jour » dans l'App Store")
        }
        guard AXUIElementPerformAction(b, kAXPressAction as CFString) == .success else { return Outcome(state: .user, message: "Clique sur « Tout mettre à jour » dans l'App Store") }
        Log.write("App Store : bouton « Tout mettre à jour » pressé")

        // Fini quand les versions attendues sont là et que le bouton a disparu.
        let start = Date(); var calm = 0
        while Date().timeIntervalSince(start) < 2400 {
            if stop() { return Outcome(state: .skipped, message: "Suivi arrêté, l'App Store continue de son côté") }
            Thread.sleep(forTimeInterval: 4)
            let l = left(), open = pid(), still = open.flatMap { button($0) } != nil
            progress(l.isEmpty ? "L'App Store termine" : "Reste : " + l.map { (($0.path as NSString).lastPathComponent as NSString).deletingPathExtension }.joined(separator: ", "), targets.isEmpty ? -1 : (targets.count - l.count) * 100 / targets.count)
            // Sans fenêtre App Store, l'absence du bouton ne prouve rien.
            let done = l.isEmpty && !still && open != nil
            calm = done ? calm + 1 : 0
            if calm >= 5 { return Outcome(state: .done, message: targets.isEmpty ? "L'App Store ne propose plus rien" : "\(targets.count) appli\(targets.count > 1 ? "s" : "") vérifiée\(targets.count > 1 ? "s" : ""), à jour") }
            if open == nil && l.isEmpty && !targets.isEmpty { return Outcome(state: .done, message: "Applis suivies à jour") }
        }
        return Outcome(state: .user, message: "Toujours en cours : regarde la fenêtre de l'App Store")
    }
}

/// Animations raccourcies. Les anciennes valeurs sont gardées pour revenir en arrière.
enum FastUI {
    static let dock: [String: Any] = ["autohide-delay": 0.0, "autohide-time-modifier": 0.15, "expose-animation-duration": 0.1, "launchanim": false, "mineffect": "scale"]
    static let global: [String: Any] = ["NSAutomaticWindowAnimationsEnabled": false, "NSWindowResizeTime": 0.001]
    static var on: Bool { UserDefaults.standard.bool(forKey: "fastUI") }
    static func set(_ on: Bool) throws {
        let d = UserDefaults.standard, dom: [(CFString, [String: Any])] = [("com.apple.dock" as CFString, dock), (kCFPreferencesAnyApplication, global)]
        if on == self.on { return }
        var saved = d.dictionary(forKey: "fastUIAvant") ?? [:]
        for (app, values) in dom {
            for (k, v) in values {
                if on { if let o = CFPreferencesCopyValue(k as CFString, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) { saved[k] = o } else { saved[k] = nil } }
                CFPreferencesSetValue(k as CFString, on ? v as CFPropertyList : saved[k] as CFPropertyList?, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            }
            guard CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { throw Fail("macOS a refusé le réglage.") }
        }
        d.set(on ? saved : [:], forKey: "fastUIAvant"); d.set(on, forKey: "fastUI")
        try Shell.run("/usr/bin/killall", ["Dock"])
    }
}
