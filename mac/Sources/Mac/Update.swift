import AppKit
import UserNotifications

/// Mise à jour de MAJ 3 Clics lui-même. Comme dans les autres utilitaires BinaryRulez : une notification l'installe d'un clic,
/// et « Installer la mise à jour » reste dans le menu de l'icône.
extension App {
    static let checkTitle = "Rechercher une mise à jour de MAJ 3 Clics", updateNote = "nouvelle-version"
    static let updateName = Notification.Name("fr.maj3clics.update")
    /// « --mettre-a-jour » : cherche une nouvelle version et l'installe, sans question.
    static let updateAsked = CommandLine.arguments.contains("--mettre-a-jour")
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    func startUpdateChecks() {
        guard !Self.test else { return }
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in self?.dailyUpdate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.dailyUpdate() }
    }
    func dailyUpdate() {
        // Une version trouvée mais pas installée est recherchée à nouveau au prochain lancement, pour revenir dans le menu.
        guard !Self.test, prefs.bool(forKey: "self"), newer == nil, Date().timeIntervalSince1970 - prefs.double(forKey: "lastSelf") > 82800 else { return }
        find { [weak self] r in
            guard let self = self, case .success(let v) = r else { return }
            if let v = v { self.announce(v) } else { self.prefs.set(Date().timeIntervalSince1970, forKey: "lastSelf") }
        }
    }
    @objc func checkUpdate() {
        find { [weak self] r in
            guard let self = self else { return }
            switch r {
            case .success(let v?): self.announced = nil; self.announce(v, asked: true)
            case .success(nil): self.tell("MAJ 3 Clics est à jour", "Version \(Self.version).")
            case .failure(let e): self.tell("Recherche impossible", e.localizedDescription)
            }
        }
    }
    @objc func updateNow() {
        find { [weak self] r in
            switch r {
            case .success(let v): if v != nil { self?.installUpdate() }
            case .failure(let e): Log.write("Nouvelle version : \(e.localizedDescription)")
            }
        }
    }

    private func find(_ then: @escaping (Result<String?, Error>) -> Void) {
        if replacing { return }
        DispatchQueue.global().async {
            let r = Result { try SelfUpdate.newer(than: Self.version) }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.replacing else { return }
                if case .success(let v) = r { self.newer = v; self.push() }
                then(r)
            }
        }
    }
    private func announce(_ v: String, asked: Bool = false) {
        if announced == v { return }
        announced = v
        Log.write("Nouvelle version de MAJ 3 Clics : \(v)")
        let c = UNMutableNotificationContent()
        c.title = "MAJ 3 Clics \(v) est disponible"; c.body = "Clique ici pour l'installer. L'appli se ferme et se rouvre toute seule."
        let n = UNUserNotificationCenter.current()
        n.getNotificationSettings { s in
            if s.authorizationStatus == .authorized { n.add(UNNotificationRequest(identifier: Self.updateNote, content: c, trigger: nil)) }
            // Notifications refusées : la réponse à ta demande doit quand même s'afficher.
            else if asked { DispatchQueue.main.async { if self.tell(c.title, "L'appli se ferme et se rouvre toute seule.", "Installer", "Plus tard") { self.installUpdate() } } }
        }
    }

    @objc func installUpdate() {
        // Déjà installée ou retirée : la notification est restée affichée.
        guard let v = newer, !replacing else { if !replacing { checkUpdate() }; return }
        if engine.busy { tell("Une opération est en cours", "Installe la nouvelle version de MAJ 3 Clics quand elle sera finie."); return }
        replacing = true; push()
        let app = Bundle.main.bundleURL
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try SelfUpdate.install(v, over: app) { _, _ in } }
            DispatchQueue.main.async {
                switch r {
                case .success:
                    Log.write("MAJ 3 Clics \(v) installée, relance")
                    self.relaunch(app)
                case .failure(let e):
                    Log.write("MAJ 3 Clics \(v) : \(e.localizedDescription)")
                    self.replacing = false
                    if e.localizedDescription == SelfUpdate.gone.text { self.newer = nil; self.announced = nil }
                    self.push()
                    self.tell("Mise à jour impossible", e.localizedDescription)
                }
            }
        }
    }
    /// Un petit script attend la fermeture, puis ouvre la nouvelle version.
    private func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; if [ \"$3\" = 1 ]; then /usr/bin/open \"$2\"; else /usr/bin/open \"$2\" --args --discret; fi",
                       "sh", "\(getpid())", app.path, window.isVisible ? "1" : "0"]
        do { try p.run() } catch { replacing = false; push(); tell("La nouvelle version est installée", "Quitte MAJ 3 Clics puis ouvre-la à nouveau."); return }
        quitForReal()
    }

    /// Vrai si le premier bouton est choisi.
    @discardableResult
    func tell(_ title: String, _ text: String, _ buttons: String...) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        buttons.forEach { a.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
}
