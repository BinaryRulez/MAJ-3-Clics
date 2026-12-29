import Foundation

/// Une appli ouverte, vue par macOS.
struct HostApp { var path: String, name: String, bundleID: String, front: Bool, visible: Bool, recent: Bool }

struct MemoryUse {
    var name: String, path: String, mb: Int, keep: String     // `keep` : raison de la laisser ouverte
    var json: [String: Any] { ["name": name, "path": path, "mb": mb, "keep": keep] }
}

/// Une action proposée. `gain` vient toujours d'une mesure ; sans rien à gagner, elle n'est pas proposée.
struct Option {
    let id: String, title: String, detail: String
    var gain = "", available = true, selected = true, admin = false
    var json: [String: Any] { ["id": id, "title": title, "detail": detail, "gain": gain, "available": available, "selected": selected, "admin": admin] }
}

enum Optimize {
    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }
    static func size(_ mb: Int) -> String { mb >= 1000 ? String(format: "%.1f Go", Double(mb) / 1000).replacingOccurrences(of: ".", with: ",") : "\(mb) Mo" }

    // MARK: Mémoire

    /// Jamais fermées d'office : ton travail, un appel, de la musique, une connexion ou une machine virtuelle peuvent en dépendre.
    static let protected: [(String, String)] = [
        ("com.anthropic.", "Claude"), ("com.google.Chrome", "Navigateur"), ("com.brave.", "Navigateur"), ("com.apple.Safari", "Navigateur"), ("org.mozilla.", "Navigateur"),
        ("com.microsoft.edgemac", "Navigateur"), ("com.openai.atlas", "Navigateur"), ("com.operasoftware", "Navigateur"), ("company.thebrowser", "Navigateur"),
        ("com.parallels.", "Machine virtuelle"), ("com.vmware.", "Machine virtuelle"), ("com.apple.Terminal", "Terminal"), ("com.googlecode.iterm2", "Terminal"),
        ("com.hnc.Discord", "Appel possible"), ("us.zoom.", "Appel possible"), ("com.microsoft.teams", "Appel possible"), ("com.apple.FaceTime", "Appel possible"), ("net.whatsapp.", "Appel possible"),
        ("com.spotify.", "Musique possible"), ("com.apple.Music", "Musique possible"), ("com.deezer.", "Musique possible"), ("com.nordvpn.", "VPN"),
        ("com.microsoft.OneDrive", "Synchronisation"), ("com.apple.finder", "Finder"), ("com.apple.AppStore", "App Store"), ("com.apple.systempreferences", "Réglages")]

    /// `ps -axo rss=,comm=` regroupé par appli, sous-programmes compris.
    static func usage(_ ps: String) -> [String: Int] {
        var kb: [String: Int] = [:]
        for l in ps.split(separator: "\n") {
            let p = l.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard p.count == 2, let n = Int(p[0]), let r = p[1].range(of: ".app/") else { continue }
            kb[String(p[1][..<r.lowerBound]).trimmingCharacters(in: .whitespaces) + ".app", default: 0] += n
        }
        return kb.mapValues { $0 / 1000 }
    }
    static func memory(_ ps: String, _ apps: [HostApp]) -> [MemoryUse] {
        let u = usage(ps)
        return apps.map { a in
            let why = a.front ? "Tu t'en sers" : protected.first { a.bundleID.hasPrefix($0.0) }?.1 ?? (a.visible ? "Fenêtre visible" : a.recent ? "Utilisée il y a peu" : "")
            return MemoryUse(name: a.name, path: a.path, mb: u[a.path] ?? 0, keep: why)
        }.filter { $0.mb > 0 }.sorted { $0.mb > $1.mb }
    }
    static func ps() -> String { Shell.text("/bin/ps", ["-axo", "rss=,comm="]) }

    // MARK: Fichiers

    /// Caches d'applis fermées. macOS et les applis les recréent au besoin.
    static func cacheFolders(_ names: [String], open: Set<String>) -> [String] {
        names.filter { n in
            // Seulement les dossiers nommés d'après une appli (« com.editeur.appli »), jamais ceux d'Apple.
            n.split(separator: ".").count >= 3 && !n.hasPrefix(".") && !n.lowercased().hasPrefix("com.apple.") && n != "fr.maj3clics.mac"
                && !open.contains { n == $0 || n.hasPrefix($0 + ".") }
        }
    }
    static func caches(_ apps: [HostApp]) -> [String] {
        let d = home + "/Library/Caches", fm = FileManager.default
        return cacheFolders((try? fm.contentsOfDirectory(atPath: d)) ?? [], open: Set(apps.map { $0.bundleID })).map { d + "/" + $0 }
            .filter { (try? fm.destinationOfSymbolicLink(atPath: $0)) == nil }
    }
    static func folderMB(_ paths: [String]) -> Int {
        if paths.isEmpty { return 0 }
        let r = Shell.text("/usr/bin/du", ["-sk"] + paths, timeout: 60)
        return r.split(separator: "\n").reduce(0) { $0 + (Int($1.split(whereSeparator: { $0 == "\t" || $0 == " " }).first ?? "") ?? 0) } / 1000
    }

    /// Installateurs (.dmg, .pkg) de plus de 30 jours, dans Téléchargements et sur le Bureau.
    static func installers(_ dirs: [String], now: Date = Date()) -> [(path: String, mb: Int)] {
        let fm = FileManager.default
        return dirs.flatMap { d in
            ((try? fm.contentsOfDirectory(atPath: d)) ?? []).compactMap { n -> (String, Int)? in
                guard ["dmg", "pkg", "mpkg"].contains((n as NSString).pathExtension.lowercased()), let a = try? fm.attributesOfItem(atPath: d + "/" + n),
                      a[.type] as? FileAttributeType == .typeRegular, let m = a[.modificationDate] as? Date, now.timeIntervalSince(m) > 30 * 86400 else { return nil }
                return (d + "/" + n, (a[.size] as? Int ?? 0) / 1_000_000)
            }
        }.map { (path: $0.0, mb: $0.1) }
    }

    /// Lancements automatiques dont le programme n'existe plus.
    static func orphans(_ dir: String) -> [String] {
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".plist") && !$0.hasPrefix("com.apple.") }.map { dir + "/" + $0 }.filter { p in
            guard let d = fm.contents(atPath: p), let o = (try? PropertyListSerialization.propertyList(from: d, options: [], format: nil)) as? [String: Any],
                  let exe = o["Program"] as? String ?? (o["ProgramArguments"] as? [String])?.first, exe.hasPrefix("/") else { return false }
            return !exe.hasPrefix("/Volumes/") && !fm.fileExists(atPath: exe)
        }
    }

    /// `pmset -g custom` : économie d'énergie sur batterie.
    static func lowPower(_ s: String) -> Bool {
        var battery = false
        for l in s.split(separator: "\n") {
            if l.hasSuffix(":") { battery = l.hasPrefix("Battery") }
            else if battery, l.contains("lowpowermode") { return l.trimmingCharacters(in: .whitespaces).hasSuffix("1") }
        }
        return false
    }

    static func trash(_ p: String) throws {
        #if os(macOS)
        try FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
        #endif
    }

    // MARK: Liste proposée

    static func options(_ apps: [HostApp], memory: [MemoryUse]) -> [Option] {
        let close = memory.filter { $0.keep.isEmpty }, mb = close.reduce(0) { $0 + $1.mb }
        let cache = folderMB(caches(apps)), inst = installers([home + "/Downloads", home + "/Desktop"]), orph = orphans(home + "/Library/LaunchAgents")
        return [
            Option(id: "memory", title: "Libérer la mémoire", detail: close.isEmpty ? "Aucune appli inutilisée à fermer" : "Ferme sans forcer : " + close.prefix(4).map { $0.name }.joined(separator: ", ") + (close.count > 4 ? " et \(close.count - 4) autres" : ""),
                   gain: close.isEmpty ? "" : "environ " + size(mb), available: !close.isEmpty, selected: !close.isEmpty),
            Option(id: "caches", title: "Vider les caches des applis fermées", detail: "Fichiers temporaires, recréés au besoin", gain: cache >= 50 ? size(cache) : "", available: cache >= 50, selected: cache >= 50),
            Option(id: "installers", title: "Jeter les vieux installateurs", detail: inst.isEmpty ? "Aucun .dmg ou .pkg de plus de 30 jours" : "\(inst.count) fichier\(inst.count > 1 ? "s" : "") .dmg ou .pkg de plus de 30 jours, vers la corbeille. La place revient quand tu la vides",
                   gain: inst.isEmpty ? "" : size(inst.reduce(0) { $0 + $1.mb }), available: !inst.isEmpty, selected: false),
            Option(id: "orphans", title: "Nettoyer les restes d'applis supprimées", detail: orph.isEmpty ? "Aucun lancement automatique cassé" : "Lancements automatiques sans programme, vers la corbeille", gain: orph.isEmpty ? "" : "\(orph.count) trouvé\(orph.count > 1 ? "s" : "")", available: !orph.isEmpty, selected: !orph.isEmpty),
            Option(id: "dns", title: "Rafraîchir la connexion", detail: "Vide la mémoire des adresses de sites. Utile si des pages ne s'ouvrent plus", selected: false, admin: true),
            Option(id: "spotlight", title: "Réparer la recherche Spotlight", detail: "Refait l'index. Le Mac peut ralentir pendant une heure ou deux", selected: false, admin: true),
            Option(id: "trash", title: "Vider la corbeille", detail: "Définitif. Les anciennes versions des applis y sont aussi", selected: false)
        ]
    }

    // MARK: Actions

    static func freeMemory(_ list: [MemoryUse], quit: (String) -> Bool, stop: () -> Bool, _ progress: Progress) -> Outcome {
        let close = list.filter { $0.keep.isEmpty }
        if close.isEmpty { return Outcome(state: .done, message: "Rien à fermer : tout ce qui est ouvert te sert") }
        var mb = 0, ok: [String] = [], left: [String] = []
        for (i, a) in close.enumerated() {
            if stop() { break }
            progress("Fermeture de " + a.name, i * 100 / close.count)
            if quit(a.path) { mb += a.mb; ok.append(a.name) } else { left.append(a.name) }
        }
        var m = ok.isEmpty ? "Aucune appli fermée" : "\(ok.joined(separator: ", ")) : environ \(size(mb)) rendus"
        if !left.isEmpty { m += ". Restée ouverte, travail à enregistrer : " + left.joined(separator: ", ") }
        return Outcome(state: ok.isEmpty && !left.isEmpty ? .failed : .done, message: m)
    }

    static func cleanCaches(_ apps: [HostApp], stop: () -> Bool, _ progress: Progress) -> Outcome {
        let l = caches(apps), before = folderMB(l)
        for (i, p) in l.enumerated() {
            if stop() { break }
            progress("Nettoyage", i * 100 / max(1, l.count))
            for n in (try? FileManager.default.contentsOfDirectory(atPath: p)) ?? [] { try? FileManager.default.removeItem(atPath: p + "/" + n) }
        }
        return Outcome(state: .done, message: size(max(0, before - folderMB(l))) + " libérés")
    }

    static func trashAll(_ l: [String], _ what: String) -> Outcome {
        let ok = l.filter { (try? trash($0)) != nil }.count
        return Outcome(state: ok == l.count ? .done : .failed, message: "\(ok) \(what) sur \(l.count) à la corbeille")
    }

    static let adminCommands = [
        "dns": "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder",
        "spotlight": "/usr/bin/mdutil -E /",
        "firewall": "/usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on",
        "eco1": "/usr/bin/pmset -b lowpowermode 1", "eco0": "/usr/bin/pmset -b lowpowermode 0"]
    /// Une seule demande de mot de passe pour toutes les commandes choisies. Rend celles qui ont réussi.
    static func admin(_ ids: [String], why: String) throws -> Set<String> {
        let c = ids.compactMap { id in adminCommands[id].map { "if \($0); then echo OK-\(id); fi" } }.joined(separator: "; ")
        let r = try Admin.run(c, why: why, timeout: 180) { _ in }
        return Set(ids.filter { r.out.contains("OK-\($0)") })
    }
}
