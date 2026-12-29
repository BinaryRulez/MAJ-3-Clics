import Foundation

enum Level: String { case ok, info, warn, bad, unknown }

/// Un point de santé. `todo` décrit l'action utile quand il y en a une.
struct Check {
    let id: String, section: String, title: String
    var level: Level, value: String, detail = ""
    var action = "", link = "", more = ""       // `more` : explication, à la demande
    var json: [String: Any] { ["id": id, "section": section, "title": title, "level": level.rawValue, "value": value, "detail": detail, "action": action, "link": link, "more": more] }
}

struct MacIdentity {
    var model = "Mac", chip = "", memory = "", os = ""
    var json: [String: Any] { ["model": model, "chip": chip, "memory": memory, "os": os] }
}

enum Health {
    static let sections = ["Matériel", "Système", "Sécurité"]
    static func pane(_ s: String) -> String { "x-apple.systempreferences:" + s }

    static func identity(_ sys: SystemInfo) -> MacIdentity {
        var m = MacIdentity()
        if let d = try? JSONSerialization.jsonObject(with: Data(Shell.text("/usr/sbin/system_profiler", ["SPHardwareDataType", "-json"], timeout: 40).utf8)) as? [String: Any],
           let h = (d["SPHardwareDataType"] as? [[String: Any]])?.first {
            m.model = h["machine_name"] as? String ?? "Mac"
            m.chip = h["chip_type"] as? String ?? h["cpu_type"] as? String ?? ""
            m.memory = (h["physical_memory"] as? String ?? "").replacingOccurrences(of: "GB", with: "Go")
        }
        m.os = "macOS " + sys.osVersion
        return m
    }

    /// Lance tous les contrôles en parallèle. Un contrôle muet donne « inconnu », jamais « bon ».
    static func run(_ sys: SystemInfo, apps: [InstalledApp], tried: [String: Int] = [:], stepped: @escaping (Int, Int) -> Void = { _, _ in }) -> [Check] {
        let jobs: [() -> [Check]] = [battery, disk, memory, thermal, { cpuHogs(tried) }, uptime, { crashes(7) }, background, backup,
                                     { [fileVault()] }, { [firewall()] }, { [gatekeeper()] }, { [sip()] }, autoSecurity, { rosetta(apps, sys) }]
        var res = [[Check]](repeating: [], count: jobs.count), n = 0
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let c = jobs[i]()
            lock.lock(); res[i] = c; n += 1; let k = n; lock.unlock()
            stepped(k, jobs.count)
        }
        return res.flatMap { $0 }
    }

    // MARK: Matériel

    static func battery() -> [Check] {
        guard let list = Shell.plist("/usr/sbin/ioreg", ["-a", "-r", "-c", "AppleSmartBattery"]) as? [[String: Any]], let b = list.first else { return [] }
        let sp = (try? JSONSerialization.jsonObject(with: Data(Shell.text("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"], timeout: 40).utf8))) as? [String: Any]
        let info = (sp?["SPPowerDataType"] as? [[String: Any]])?.compactMap { $0["sppower_battery_health_info"] as? [String: Any] }.first
        return [battery(b, info)]
    }
    static func battery(_ b: [String: Any], _ info: [String: Any]?) -> Check {
        let cycles = info?["sppower_battery_cycle_count"] as? Int ?? b["CycleCount"] as? Int
        var cap = Int((info?["sppower_battery_health_maximum_capacity"] as? String ?? "").filter { $0.isNumber })
        if cap == nil, let raw = b["AppleRawMaxCapacity"] as? Int, let d = b["DesignCapacity"] as? Int, d > 0 { cap = min(100, raw * 100 / d) }
        let state = info?["sppower_battery_health"] as? String
        var c = Check(id: "battery", section: "Matériel", title: "Batterie", level: .unknown, value: "Non lisible")
        guard let p = cap else { return c }
        c.value = "\(p) % de sa capacité d'origine"
        c.level = p >= 80 ? .ok : .warn
        if let n = cycles { c.detail = "\(n) cycles de charge" + (n >= 1000 ? ", au-delà des 1000 prévus par Apple" : " sur 1000 prévus par Apple"); if n >= 1000 { c.level = .warn } }
        if let s = state, s != "Good", s != "Normal" { c.level = .warn; c.detail += ". macOS conseille un entretien" }
        if c.level == .warn { c.action = "Voir la batterie"; c.link = pane("com.apple.Battery-Settings.extension") }
        return c
    }

    static func disk() -> [Check] {
        var out: [Check] = []
        #if os(macOS)
        let v = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        if let f = v?.volumeAvailableCapacityForImportantUsage, let t = v?.volumeTotalCapacity, t > 0 { out.append(storage(free: Int(f), total: t)) }
        #endif
        if let d = Shell.plist("/usr/sbin/diskutil", ["info", "-plist", "/"]) as? [String: Any], let s = d["SMARTStatus"] as? String { out.append(smart(s)) }
        return out
    }
    static func storage(free: Int, total: Int) -> Check {
        let g = free / 1_000_000_000, p = free * 100 / total
        let l: Level = g < 10 || p < 5 ? .bad : g < 25 || p < 10 ? .warn : .ok
        return Check(id: "storage", section: "Matériel", title: "Espace libre", level: l, value: "\(g) Go libres",
                     detail: "Disque de \(total / 1_000_000_000) Go" + (l == .ok ? "" : ". macOS a besoin de place pour ses mises à jour"),
                     action: l == .ok ? "" : "Faire de la place", link: l == .ok ? "" : "do:tab")
    }
    static func smart(_ s: String) -> Check {
        switch s {
        case "Verified": return Check(id: "smart", section: "Matériel", title: "Disque interne", level: .ok, value: "En bon état", detail: "Auto-diagnostic du disque")
        case "Failing": return Check(id: "smart", section: "Matériel", title: "Disque interne", level: .bad, value: "En train de lâcher", detail: "Sauvegarde tes fichiers maintenant", action: "Sauvegarder", link: pane("com.apple.Time-Machine-Settings.extension"))
        default: return Check(id: "smart", section: "Matériel", title: "Disque interne", level: .unknown, value: "État non communiqué")
        }
    }

    static func memory() -> [Check] {
        guard let l = Int(Shell.text("/usr/sbin/sysctl", ["-n", "kern.memorystatus_vm_pressure_level"])) else { return [] }
        return [memory(l, swap: Shell.text("/usr/sbin/sysctl", ["-n", "vm.swapusage"]))]
    }
    static func memory(_ l: Int, swap: String) -> Check {
        var used = 0.0
        if let r = swap.range(of: #"used = [\d.,]+"#, options: .regularExpression) { used = Double(swap[r].dropFirst(7).replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let lv: Level = l >= 4 ? .bad : l >= 2 ? .warn : .ok
        return Check(id: "memory", section: "Matériel", title: "Mémoire vive", level: lv, value: lv == .ok ? "À l'aise" : lv == .warn ? "Un peu juste" : "Saturée",
                     detail: used < 100 ? "Aucun débordement notable sur le disque" : String(format: "%.1f Go débordent sur le disque", used / 1024).replacingOccurrences(of: ".", with: ","),
                     action: lv == .ok ? "" : "Libérer la mémoire", link: lv == .ok ? "" : "do:memory")
    }

    static func thermal() -> [Check] {
        #if os(macOS)
        let (l, v): (Level, String)
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: (l, v) = (.ok, "Normale")
        case .fair: (l, v) = (.ok, "Un peu chaud")
        case .serious: (l, v) = (.warn, "Chaud, le Mac ralentit")
        case .critical: (l, v) = (.bad, "Très chaud")
        @unknown default: (l, v) = (.unknown, "Inconnue")
        }
        return [Check(id: "thermal", section: "Matériel", title: "Température", level: l, value: v, detail: l == .ok ? "Aucun ralentissement signalé par macOS" : "Pose-le sur une surface dure et ferme les applis gourmandes",
                      action: l == .ok ? "" : "Fermer ce qui ne sert pas", link: l == .ok ? "" : "do:memory")]
        #else
        return []
        #endif
    }

    /// `tried` : étapes déjà essayées pour chaque service.
    static func cpuHogs(_ tried: [String: Int]) -> [Check] { hogs(Services.top(), tried).map { [$0] } ?? [] }
    static func hogs(_ rows: [(String, Double)], _ tried: [String: Int] = [:]) -> Check? {
        let quiet = ["top", "ps", "kernel_task", "MAJ 3 Clics", "softwareupdated", "system_profiler", "WindowServer", "launchd"]
        guard let t = rows.filter({ !quiet.contains($0.0) }).max(by: { $0.1 < $1.1 }) else { return nil }
        // 100 % = un cœur entier.
        guard t.1 > 60 else { return Check(id: "hogs", section: "Matériel", title: "Processeur", level: .ok, value: "Rien d'anormal", detail: "Le plus actif : \(t.0), \(Int(t.1)) % d'un cœur") }
        var c = Check(id: "hogs", section: "Matériel", title: "Processeur", level: .info, value: "\(t.0) travaille fort", detail: "\(Int(t.1)) % d'un cœur en ce moment", action: "Voir qui consomme", link: "do:tab")
        if let g = Services.guides[t.0] {
            let n = min(tried[t.0] ?? 0, g.steps.count - 1), s = g.steps[n]
            c.level = .warn
            c.more = g.what + "\n\n" + g.why
            if n > 0 { c.detail = "Toujours \(Int(t.1)) % d'un cœur après « \(g.steps[n - 1].title) »" }
            c.detail += ". Étape \(n + 1) sur \(g.steps.count) : \(s.warning)"
            c.action = s.button; c.link = "do:svc-" + t.0
        }
        return c
    }

    // MARK: Système

    static func uptime() -> [Check] {
        #if os(macOS)
        // kern.boottime compte aussi les périodes de veille.
        let s = Shell.text("/usr/sbin/sysctl", ["-n", "kern.boottime"])
        guard let r = s.range(of: #"sec = \d+"#, options: .regularExpression), let t = Double(s[r].dropFirst(6)) else { return [] }
        return [uptime(days: Int(Date().timeIntervalSince1970 - t) / 86400)]
        #else
        return []
        #endif
    }
    static func uptime(days d: Int) -> Check {
        let w = d >= 14
        return Check(id: "uptime", section: "Système", title: "Dernier redémarrage", level: d >= 30 ? .warn : w ? .info : .ok, value: d == 0 ? "Aujourd'hui" : d == 1 ? "Hier" : "Il y a \(d) jours",
                     detail: w ? "Un redémarrage libère la mémoire et termine les mises à jour" : "", action: w ? "Redémarrer" : "", link: w ? "restart" : "")
    }

    static func crashes(_ days: Int) -> [Check] {
        let fm = FileManager.default, limit = Date().addingTimeInterval(-Double(days) * 86400)
        let dirs = [fm.homeDirectoryForCurrentUser.path + "/Library/Logs/DiagnosticReports", "/Library/Logs/DiagnosticReports"]
        var names: [String] = [], read = false
        for d in dirs {
            guard let l = try? fm.contentsOfDirectory(atPath: d) else { continue }
            read = true
            for n in l { if let m = (try? fm.attributesOfItem(atPath: d + "/" + n))?[.modificationDate] as? Date, m > limit { names.append(n) } }
        }
        return read ? [crashes(names, days)] : []
    }
    static func crashes(_ files: [String], _ days: Int) -> Check {
        let panics = files.filter { $0.hasSuffix(".panic") || $0.lowercased().hasPrefix("panic") }.count
        var n: [String: Int] = [:]
        for f in files where f.hasSuffix(".ips") && !f.lowercased().hasPrefix("panic") {
            // « Google Chrome-2026-12-28-101500.ips »
            guard let r = f.range(of: #"-\d{4}-\d{2}-\d{2}"#, options: .regularExpression) else { continue }
            let a = String(f[..<r.lowerBound])
            if a.contains("JetsamEvent") || a.contains("SiriSearchFeedback") || a.contains("cpu_resource") || a.contains("diskwrites") || a.contains("wakeups") { continue }
            n[a, default: 0] += 1
        }
        let total = n.values.reduce(0, +), top = n.max { ($0.value, $1.key) < ($1.value, $0.key) }
        var c = Check(id: "crashes", section: "Système", title: "Plantages", level: .ok, value: "Aucun en \(days) jours")
        if total > 0, let t = top {
            c.level = t.value >= 3 ? .warn : .info
            c.value = total == 1 ? "1 en \(days) jours" : "\(total) en \(days) jours"
            c.detail = t.value >= 3 ? "Surtout \(t.key) (\(t.value) fois) : mets-la à jour ou réinstalle-la" : "Le plus souvent : \(t.key)"
        }
        if panics > 0 { c.level = .warn; c.value = "Le Mac entier a planté"; c.detail = "\(panics) fois en \(days) jours. Mets tout à jour, puis surveille si ça revient" }
        if c.level != .ok { c.action = "Voir les rapports"; c.link = "app:Console" }
        return c
    }

    static func background() -> [Check] {
        let fm = FileManager.default
        let dirs = [fm.homeDirectoryForCurrentUser.path + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        let l = dirs.flatMap { (try? fm.contentsOfDirectory(atPath: $0)) ?? [] }.filter { $0.hasSuffix(".plist") && !$0.hasPrefix("com.apple.") }
        let many = l.count > 12
        return [Check(id: "background", section: "Système", title: "Programmes en arrière-plan", level: many ? .info : .ok, value: l.isEmpty ? "Aucun ajouté" : "\(l.count) ajouté\(l.count > 1 ? "s" : "") par des applis",
                      detail: many ? "Coupe ceux que tu ne reconnais pas" : "", action: l.isEmpty ? "" : "Voir la liste", link: l.isEmpty ? "" : pane("com.apple.LoginItems-Settings.extension"))]
    }

    static func backup() -> [Check] {
        guard let r = try? Shell.run("/usr/bin/tmutil", ["destinationinfo", "-X"], timeout: 30) else { return [] }
        let d = (try? PropertyListSerialization.propertyList(from: Data(r.out.utf8), options: [], format: nil)) as? [String: Any]
        let n = (d?["Destinations"] as? [Any])?.count ?? 0
        return [backup(configured: n > 0, latest: n > 0 ? Shell.text("/usr/bin/tmutil", ["latestbackup"], timeout: 30) : "", now: Date())]
    }
    static func backup(configured: Bool, latest: String, now: Date) -> Check {
        var c = Check(id: "backup", section: "Système", title: "Sauvegarde", level: .warn, value: "Aucune configurée", detail: "Si le Mac casse ou disparaît, tes fichiers partent avec. Branche un disque externe",
                      action: "Configurer Time Machine", link: pane("com.apple.Time-Machine-Settings.extension"))
        guard configured else { return c }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"
        guard let r = latest.range(of: #"\d{4}-\d{2}-\d{2}-\d{6}"#, options: .regularExpression), let t = f.date(from: String(latest[r])) else {
            c.level = .unknown; c.value = "Configurée, date non lisible"; c.detail = "macOS ne la donne pas à l'appli, ou le disque est débranché"; c.action = "Vérifier"; return c
        }
        let days = Int(now.timeIntervalSince(t)) / 86400
        c.value = days <= 0 ? "Faite aujourd'hui" : days == 1 ? "Faite hier" : "Faite il y a \(days) jours"
        if days <= 10 { c.level = .ok; c.detail = "Time Machine"; c.action = ""; c.link = "" } else { c.detail = "Branche ton disque de sauvegarde"; c.action = "Ouvrir Time Machine" }
        return c
    }

    // MARK: Sécurité

    static func flag(_ id: String, _ title: String, on: Bool?, bad: Level, yes: String, no: String, why: String, action: String, link: String) -> Check {
        guard let on = on else { return Check(id: id, section: "Sécurité", title: title, level: .unknown, value: "Non lisible") }
        return on ? Check(id: id, section: "Sécurité", title: title, level: .ok, value: yes) : Check(id: id, section: "Sécurité", title: title, level: bad, value: no, detail: why, action: action, link: link)
    }
    static func onOff(_ s: String, _ on: String, _ off: String) -> Bool? { s.contains(on) ? true : s.contains(off) ? false : nil }

    static func fileVault() -> Check {
        flag("filevault", "Chiffrement du disque", on: onOff(Shell.text("/usr/bin/fdesetup", ["status"]), "FileVault is On", "FileVault is Off"), bad: .warn, yes: "Activé (FileVault)", no: "Désactivé",
             why: "Quelqu'un qui vole le Mac pourrait lire tes fichiers", action: "Activer FileVault", link: pane("com.apple.settings.PrivacySecurity.extension?FileVault"))
    }
    static func firewall() -> Check {
        let s = Shell.text("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])
        return flag("firewall", "Pare-feu", on: onOff(s, "enabled", "disabled"), bad: .info, yes: "Activé", no: "Désactivé", why: "Utile surtout sur les Wi-Fi publics",
                    action: "Activer", link: "do:firewall")
    }
    static func gatekeeper() -> Check {
        let r = try? Shell.run("/usr/sbin/spctl", ["--status"], timeout: 20, mergeErrors: true)
        return flag("gatekeeper", "Contrôle des applis", on: onOff(r?.out ?? "", "assessments enabled", "assessments disabled"), bad: .bad, yes: "Activé (Gatekeeper)", no: "Désactivé",
                    why: "Une appli piégée peut s'ouvrir sans avertissement", action: "Ouvrir les réglages", link: pane("com.apple.settings.PrivacySecurity.extension?Security"))
    }
    static func sip() -> Check {
        flag("sip", "Protection du système", on: onOff(Shell.text("/usr/bin/csrutil", ["status"]), "status: enabled", "status: disabled"), bad: .bad, yes: "Activée (SIP)", no: "Désactivée",
             why: "Un programme peut modifier macOS. Elle se réactive au démarrage de secours", action: "Voir la méthode Apple", link: "https://developer.apple.com/documentation/security/disabling-and-enabling-system-integrity-protection")
    }
    static func autoSecurity() -> [Check] {
        // Absent = réglage d'usine, donc activé.
        func on(_ k: String) -> Bool { Shell.text("/usr/bin/defaults", ["read", "/Library/Preferences/com.apple.SoftwareUpdate", k]) != "0" }
        return [flag("autosec", "Correctifs automatiques", on: on("AutomaticCheckEnabled") && on("CriticalUpdateInstall") && on("ConfigDataInstall"), bad: .warn, yes: "Activés", no: "En partie coupés",
                     why: "Les correctifs urgents d'Apple ne s'installent plus seuls", action: "Activer", link: Links.softwareUpdate)]
    }

    static func rosetta(_ apps: [InstalledApp], _ sys: SystemInfo) -> [Check] {
        #if os(macOS)
        guard sys.arm else { return [] }
        let old = apps.filter { a in
            guard let x = Bundle(path: a.path)?.executableArchitectures?.map({ $0.intValue }), !x.isEmpty else { return false }
            return !x.contains(NSBundleExecutableArchitectureARM64)
        }.map { $0.name }
        if old.isEmpty { return [Check(id: "rosetta", section: "Système", title: "Applis adaptées à ta puce", level: .ok, value: "Toutes")] }
        return [Check(id: "rosetta", section: "Système", title: "Applis adaptées à ta puce", level: .info, value: "\(old.count) prévue\(old.count > 1 ? "s" : "") pour les anciens Mac Intel",
                      detail: "Plus lentes : " + old.prefix(4).joined(separator: ", ") + (old.count > 4 ? "..." : ""))]
        #else
        return []
        #endif
    }
}
