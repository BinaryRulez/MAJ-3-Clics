import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Commandes administrateur : macOS affiche sa propre fenêtre de mot de passe, l'appli ne le voit jamais.
enum Admin {
    static func run(_ command: String, why: String, timeout: Double, line: @escaping (String) -> Void) throws -> ShellResult {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("maj3-" + UUID().uuidString + ".log")
        FileManager.default.createFile(atPath: log.path, contents: Data(), attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: log) }
        let sh = "( " + command + " ) >> " + Shell.quote(log.path) + " 2>&1"
        let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let script = "do shell script \"\(esc(sh))\" with prompt \"\(esc(why))\" with administrator privileges"
        // osascript ne rend sa sortie qu'à la fin : on suit le journal pendant ce temps.
        var seen = 0, live = true
        let lock = NSLock()
        DispatchQueue.global().async {
            while true {
                lock.lock(); let go = live; lock.unlock()
                if !go { return }
                if let d = try? Data(contentsOf: log), d.count > seen {
                    String(decoding: d[seen...], as: UTF8.self).split(whereSeparator: { "\r\n".contains($0) }).forEach { line(String($0)) }
                    seen = d.count
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        defer { lock.lock(); live = false; lock.unlock() }
        let r = try Shell.run("/usr/bin/osascript", ["-e", script], timeout: timeout, mergeErrors: true)
        if r.out.contains("-128") { throw Fail("Mot de passe annulé.") }
        return ShellResult(code: r.code, out: ((try? String(contentsOf: log, encoding: .utf8)) ?? "") + r.out)
    }
}

// MARK: macOS

final class MacOSProvider: Provider {
    let key = "macos", name = "macOS et Apple"
    struct Found: Equatable { var label = "", title = "", version = "", sizeKB = 0, restart = false }

    static func parse(_ s: String) -> [Found] {
        var out: [Found] = []
        for raw in s.split(separator: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if let r = l.range(of: "* Label: ") { out.append(Found(label: String(l[r.upperBound...]).trimmingCharacters(in: .whitespaces))) }
            else if l.hasPrefix("Title: "), !out.isEmpty {
                func field(_ k: String) -> String {
                    guard let a = l.range(of: k + ": ") else { return "" }
                    let rest = l[a.upperBound...]
                    return String(rest[..<(rest.range(of: ", ")?.lowerBound ?? rest.endIndex)]).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                }
                let i = out.count - 1
                out[i].title = field("Title"); out[i].version = field("Version")
                out[i].sizeKB = Int(field("Size").filter { $0.isNumber }) ?? 0
                out[i].restart = field("Action") == "restart"
            }
        }
        return out
    }

    func scan(_ ctx: ScanContext) throws -> [UpdateItem] {
        let r = try Shell.run("/usr/sbin/softwareupdate", ["--list"], timeout: 240, mergeErrors: true)
        let found = Self.parse(r.out)
        if found.isEmpty && !r.out.contains("No new software available") { throw Fail("Apple n'a pas donné de réponse claire.") }
        return found.map { f in
            let isOS = f.title.hasPrefix("macOS")
            let major = isOS && (Int(f.version.split(separator: ".").first ?? "") ?? 0) > ctx.system.major
            let i = UpdateItem(source: key, group: isOS ? "macOS" : "Apple", title: f.title, current: isOS ? ctx.system.osVersion : "", available: f.version, key: f.label)
            if f.sizeKB > 0 { i.size = f.sizeKB > 1_000_000 ? String(format: "%.1f Go", Double(f.sizeKB) / 1_048_576).replacingOccurrences(of: ".", with: ",") : "\(max(1, f.sizeKB / 1024)) Mo" }
            i.payload = ["label": f.label, "restart": f.restart ? "1" : ""]
            if major { i.selected = false; i.note = "Nouvelle version majeure, à toi de choisir" }
            else if f.restart { i.note = "Se termine dans Réglages, avec un redémarrage" }
            return i
        }
    }

    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome {
        // Sur puce Apple, macOS exige ton mot de passe dans sa propre fenêtre pour une mise à jour avec redémarrage.
        if item.payload["restart"] == "1" {
            _ = try Shell.run("/usr/bin/open", [Links.softwareUpdate])
            return Outcome(state: .user, message: "Dans Réglages, choisis « \(item.title) » et rien d'autre")
        }
        progress("Attente de ton mot de passe Mac", -1)
        let label = item.payload["label"] ?? ""
        let r = try Admin.run("/usr/sbin/softwareupdate --install " + Shell.quote(label), why: "MAJ 3 Clics installe : " + item.title, timeout: 5400) { l in
            let pct = Self.percent(l)
            progress(l.hasPrefix("Download") ? "Téléchargement" : l.hasPrefix("Install") ? "Installation" : "Travail en cours", pct)
        }
        // On vérifie que la mise à jour n'est plus proposée.
        progress("Vérification", -1)
        let left = try Shell.run("/usr/sbin/softwareupdate", ["--list", "--no-scan"], timeout: 120, mergeErrors: true)
        if !r.ok || Self.parse(left.out).contains(where: { $0.label == label }) { throw Fail("Apple n'a pas terminé l'installation.") }
        return Outcome(state: .done, message: "À jour")
    }

    static func percent(_ l: String) -> Int {
        guard let r = l.range(of: #"\d{1,3}(\.\d+)?%"#, options: .regularExpression) else { return -1 }
        return min(100, Int(Double(l[r].dropLast()) ?? 0))
    }
}

// MARK: Homebrew

final class BrewProvider: Provider {
    let key = "brew", name = "Homebrew"
    static let exe: String? = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    static var env: [String: String] {
        var e = ["HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_COLOR": "1", "NONINTERACTIVE": "1",
                 "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        if let a = Bundle.main.path(forResource: "askpass", ofType: "sh") { e["SUDO_ASKPASS"] = a }
        return e
    }
    let catalog: Catalog
    init(_ c: Catalog) { catalog = c }

    struct Old { let name: String, installed: String, latest: String, cask: Bool }
    static func parse(_ d: Data) throws -> [Old] {
        guard let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Fail("Réponse de Homebrew illisible.") }
        func list(_ k: String, _ cask: Bool) -> [Old] {
            (o[k] as? [[String: Any]] ?? []).compactMap {
                guard let n = $0["name"] as? String, let v = $0["current_version"] as? String, $0["pinned"] as? Bool != true else { return nil }
                let i = ($0["installed_versions"] as? [String])?.last ?? $0["installed_versions"] as? String ?? ""
                return Old(name: n, installed: i, latest: v, cask: cask)
            }
        }
        return list("formulae", false) + list("casks", true)
    }

    /// Applis suivies par Homebrew : les autres sources les laissent tranquilles.
    static func managed() -> Set<String> {
        guard let e = exe, let r = try? Shell.run(e, ["list", "--cask", "-1"], timeout: 60, env: env) else { return [] }
        return Set(r.out.split(separator: "\n").map(String.init))
    }

    func scan(_ ctx: ScanContext) throws -> [UpdateItem] {
        guard let e = Self.exe else { return [] }
        let up = try Shell.run(e, ["update", "--quiet"], timeout: 240, env: Self.env, mergeErrors: true)
        if !up.ok { ctx.note("Homebrew n'a pas pu rafraîchir son catalogue.") }
        let r = try Shell.run(e, ["outdated", "--json=v2", "--greedy"], timeout: 120, env: Self.env)
        let casks = catalog.byToken()
        return try Self.parse(Data(r.out.utf8)).compactMap { o in
            var app: InstalledApp?
            if o.cask, let c = casks[o.name] {
                app = ctx.apps.first { a in c.apps.contains(a.name + ".app") }
                // L'appli s'est déjà mise à jour seule : Homebrew l'ignore.
                if let a = app, !Version.newer(Version.visible(o.latest), than: a.version) { return nil }
            }
            let i = UpdateItem(source: key, group: "Homebrew", title: app?.name ?? o.name, current: app?.version ?? o.installed, available: o.latest, key: o.name)
            i.appPath = app?.path
            i.payload = ["cask": o.cask ? "1" : "", "name": o.name]
            return i
        }
    }

    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome {
        guard let e = Self.exe, let n = item.payload["name"] else { throw Fail("Homebrew introuvable.") }
        let cask = item.payload["cask"] == "1"
        progress("Homebrew prépare la mise à jour", -1)
        var last = ""
        let r = try Shell.run(e, ["upgrade"] + (cask ? ["--cask", "--greedy"] : ["--formula"]) + [n], timeout: 3600, env: Self.env, mergeErrors: true, stoppable: true) { l in
            Log.write("brew : " + l)
            if l.hasPrefix("Error") { last = l }
            let c = l.replacingOccurrences(of: "==> ", with: "")
            progress(c.hasPrefix("Download") || c.hasPrefix("Fetch") ? "Téléchargement" : c.hasPrefix("Pouring") || c.hasPrefix("Installing") || c.hasPrefix("Moving") ? "Installation" : c.hasPrefix("Purging") || c.hasPrefix("Running") ? "Finitions" : "Homebrew travaille", MacOSProvider.percent(l))
        }
        progress("Vérification", -1)
        let o = try Shell.run(e, ["outdated", "--json=v2", "--greedy"], timeout: 120, env: Self.env)
        let still = try Self.parse(Data(o.out.utf8)).contains { $0.name == n && $0.cask == cask }
        if !r.ok || still { throw Fail(last.isEmpty ? "Homebrew n'a pas terminé, détails dans le journal." : last) }
        return Outcome(state: .done, message: "À jour")
    }
}

// MARK: App Store

final class StoreProvider: Provider {
    let key = "store", name = "App Store"
    /// Applis à surveiller : chemin et version attendue.
    typealias Target = (path: String, version: String)
    /// Ouvre l'App Store, clique sur « Tout mettre à jour » et attend la fin. Fourni par la partie Mac.
    let updateAll: ([Target], @escaping Progress) throws -> Outcome
    init(_ f: @escaping ([Target], @escaping Progress) throws -> Outcome) { updateAll = f }
    private var targets: [Target] = []

    struct Entry { let id: Int, version: String, minOS: String, mac: Bool }
    static func parse(_ d: Data) -> Entry? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let list = o["results"] as? [[String: Any]] else { return nil }
        let e = list.compactMap { r -> Entry? in
            guard let id = r["trackId"] as? Int, let v = r["version"] as? String else { return nil }
            return Entry(id: id, version: v, minOS: r["minimumOsVersion"] as? String ?? "0", mac: r["kind"] as? String == "mac-software")
        }
        return e.first { $0.mac } ?? e.first
    }
    static let passFile = Engine.store.appendingPathComponent("appstore.txt")
    static func passedRecently(_ now: Date = Date()) -> Bool {
        guard let s = try? String(contentsOf: passFile, encoding: .utf8), let t = Double(s) else { return false }
        return now.timeIntervalSince1970 - t < 3 * 86400
    }

    func scan(_ ctx: ScanContext) throws -> [UpdateItem] {
        let apps = ctx.apps.filter { $0.fromStore }
        var known: [(String, String, String)] = [], unknown = InstalledApp.phoneApps(), failed = 0
        let country = (Locale.current.regionCode ?? "FR").lowercased(), lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { n in
            let a = apps[n]
            var c = URLComponents(string: "https://itunes.apple.com/lookup")!
            c.queryItems = [.init(name: "bundleId", value: a.bundleID), .init(name: "country", value: country), .init(name: "entity", value: "macSoftware")]
            guard let d = try? Web.get(c.url!) else { lock.lock(); failed += 1; unknown.append(a.name); lock.unlock(); return }
            lock.lock(); defer { lock.unlock() }
            // Une fiche iPhone ne dit rien de la version Mac.
            guard let e = Self.parse(d), e.mac, Version.comparable(e.version, a.short) else { unknown.append(a.name); return }
            guard Version.newer(e.version, than: a.short) else { return }
            guard Version.compare(e.minOS, ctx.system.osVersion) <= 0 else { ctx.note("\(a.name) \(e.version) attend macOS \(e.minOS) : elle viendra après la mise à jour du Mac."); return }
            known.append((a.name, a.path, e.version))
        }
        if failed == apps.count && !apps.isEmpty { throw Fail("L'App Store ne répond pas.") }
        targets = known.map { ($0.1, $0.2) }
        guard let i = Self.item(known: known.map { $0.0 }.sorted(), unknown: unknown.sorted(), recent: Self.passedRecently()) else { return [] }
        return [i]
    }
    /// L'App Store met tout à jour d'un bloc : une seule ligne. Sans certitude, on y repasse tous les trois jours.
    static func item(known: [String], unknown: [String], recent: Bool) -> UpdateItem? {
        if known.isEmpty && (unknown.isEmpty || recent) { return nil }
        let i = UpdateItem(source: "store", group: "App Store", title: "Applis de l'App Store", current: "", available: known.isEmpty ? "Passage de contrôle" : known.joined(separator: ", "), key: "tout")
        if !unknown.isEmpty { i.note = (known.isEmpty ? "" : "et ") + "\(unknown.count) à contrôler sur place" }
        return i
    }

    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome {
        let o = try updateAll(targets, progress)
        if o.state == .done {
            try? FileManager.default.createDirectory(at: Engine.store, withIntermediateDirectories: true)
            try? String(Date().timeIntervalSince1970).write(to: Self.passFile, atomically: true, encoding: .utf8)
        }
        return o
    }
}

// MARK: Sparkle (flux du développeur)

final class SparkleProvider: Provider {
    let key = "sparkle", name = "Flux des développeurs"
    let stop: () -> Bool
    init(stop: @escaping () -> Bool) { self.stop = stop }
    private let lock = NSLock()
    private var _checked = Set<String>()
    /// Applis dont le flux a répondu : le catalogue n'a plus à les vérifier.
    var checked: Set<String> { lock.lock(); defer { lock.unlock() }; return _checked }

    struct Release { var build = "", short = "", url = "", sig: String?, minOS = "0", channel = "", os = "", type = "" }

    final class Feed: NSObject, XMLParserDelegate {
        var list: [Release] = [], cur: Release?, text = "", inDeltas = false
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            text = ""
            if e == "item" { cur = Release() }
            // Les correctifs partiels (deltas) ne sont pas des applis complètes.
            if e == "sparkle:deltas" { inDeltas = true }
            if e == "enclosure", cur != nil, !inDeltas {
                cur!.url = a["url"] ?? ""; cur!.sig = a["sparkle:edSignature"]; cur!.os = a["sparkle:os"] ?? ""; cur!.type = a["sparkle:installationType"] ?? ""
                if let v = a["sparkle:version"] { cur!.build = v }
                if let v = a["sparkle:shortVersionString"] { cur!.short = v }
            }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e == "sparkle:deltas" { inDeltas = false; return }
            guard cur != nil else { return }
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch e {
            case "sparkle:version": cur!.build = t
            case "sparkle:shortVersionString": cur!.short = t
            case "sparkle:minimumSystemVersion": cur!.minOS = t
            case "sparkle:channel": cur!.channel = t
            case "item": list.append(cur!); cur = nil
            default: break
            }
        }
    }
    /// Nil si le flux est inutilisable.
    static func best(_ d: Data, os: String) -> Release? {
        let f = Feed(), p = XMLParser(data: d)
        p.delegate = f
        guard p.parse() else { return nil }
        return f.list.filter { !$0.build.isEmpty && !$0.url.isEmpty && $0.channel.isEmpty && ($0.os.isEmpty || $0.os == "macos") && Version.compare($0.minOS, os) <= 0 }
            .max { Version.compare($0.build, $1.build) < 0 }
    }

    func scan(_ ctx: ScanContext) throws -> [UpdateItem] {
        let apps = ctx.apps.filter { !$0.fromStore && $0.feed != nil }
        var items: [UpdateItem] = []
        DispatchQueue.concurrentPerform(iterations: apps.count) { n in
            let a = apps[n]
            guard let u = URL(string: a.feed!.replacingOccurrences(of: "http://", with: "https://")),
                  let d = try? Web.get(u, timeout: 15), let r = Self.best(d, os: ctx.system.osVersion) else { return }
            lock.lock(); defer { lock.unlock() }
            _checked.insert(a.path)
            guard Version.newer(r.build, than: a.build), let dl = URL(string: r.url, relativeTo: u)?.absoluteString else { return }
            let i = UpdateItem(source: key, group: "Appli", title: a.name, current: a.version, available: r.short.isEmpty ? r.build : r.short, key: a.bundleID)
            i.appPath = a.path
            i.payload = ["url": dl, "sig": r.sig ?? ""]
            if r.type == "package" || r.type == "interactive-package" { i.installable = false; i.selected = false; i.note = "Ouvre l'appli pour la mettre à jour" }
            items.append(i)
        }
        return items
    }

    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome {
        guard let p = item.appPath, let a = InstalledApp.read(p), let u = URL(string: item.payload["url"] ?? "") else { throw Fail("Appli introuvable.") }
        let sig = item.payload["sig"] ?? ""
        let v = try Replace.install(.init(url: u, sha256: nil, edSignature: sig.isEmpty ? nil : sig), over: a, stop: stop, progress)
        return Outcome(state: .done, message: "Version \(v) installée")
    }
}

// MARK: Catalogue public (casks de Homebrew), utile même sans Homebrew

struct Cask {
    let token: String, version: String, url: String, sha: String?, apps: [String], minOS: String, haystack: String
}

final class Catalog {
    private let lock = NSLock(), system: SystemInfo
    private var loaded: Result<[Cask], Error>?
    init(_ s: SystemInfo) { system = s }

    static let names: [Int: String] = [11: "big_sur", 12: "monterey", 13: "ventura", 14: "sonoma", 15: "sequoia", 26: "tahoe"]

    func load() throws -> [Cask] {
        lock.lock(); defer { lock.unlock() }
        if let l = loaded { return try l.get() }
        let r = Result { try Self.parse(try Web.get(URL(string: "https://formulae.brew.sh/api/cask.json")!, timeout: 90), system) }
        loaded = r
        return try r.get()
    }
    func byToken() -> [String: Cask] { Dictionary((try? load() ?? [])?.map { ($0.token, $0) } ?? [], uniquingKeysWith: { a, _ in a }) }

    static func parse(_ d: Data, _ sys: SystemInfo) throws -> [Cask] {
        guard let all = try JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { throw Fail("Catalogue illisible.") }
        // Les variantes remplacent les valeurs de base pour une puce ou une version de macOS.
        let tag = names[sys.major].map { (sys.arm ? "arm64_" : "") + $0 }
        return all.compactMap { base in
            var c = base
            if let t = tag, let v = (base["variations"] as? [String: Any])?[t] as? [String: Any] { v.forEach { c[$0] = $1 } }
            guard let token = c["token"] as? String, c["disabled"] as? Bool != true,
                  let ver = c["version"] as? String, let url = c["url"] as? String, let art = c["artifacts"] as? [[String: Any]] else { return nil }
            var apps: [String] = []
            for a in art { for x in a["app"] as? [Any] ?? [] {
                if let s = x as? String { apps.append((s as NSString).lastPathComponent) }
                else if let m = x as? [String: Any], let t = m["target"] as? String { apps.append((t as NSString).lastPathComponent) }
            } }
            if apps.isEmpty { return nil }
            let sha = c["sha256"] as? String
            let mac = (c["depends_on"] as? [String: Any])?["macos"] as? [String: Any]
            let min = (mac?[">="] as? [String])?.first ?? "0"
            let hay = (try? JSONSerialization.data(withJSONObject: art, options: [.withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? ""
            return Cask(token: token, version: ver, url: url, sha: sha == "no_check" ? nil : sha, apps: apps, minOS: min, haystack: hay)
        }
    }

    /// Le cask d'une appli, seulement s'il n'y a pas de doute.
    static func match(_ a: InstalledApp, _ index: [String: [Cask]]) -> Cask? {
        let c = (index[a.name.lowercased() + ".app"] ?? []).filter { !$0.token.contains("@") }
        let sure = c.filter { $0.haystack.contains(a.bundleID) }
        if sure.count == 1 { return sure[0] }
        return sure.isEmpty && c.count == 1 ? c[0] : nil
    }
    /// Applis vendues par version (Parallels...) : on reste sur la version achetée. `paid` = seule une version majeure plus récente existe.
    static func sameEdition(_ c: Cask, _ a: InstalledApp, _ byToken: [String: Cask]) -> (cask: Cask, paid: Bool) {
        guard let have = Version.parts(a.version).first, let new = Version.parts(c.version).first, new > have else { return (c, false) }
        if let own = byToken["\(c.token)@\(have)"] { return (own, false) }
        let editions = byToken.keys.contains { $0.hasPrefix(c.token + "@") && Int($0.dropFirst(c.token.count + 1)) != nil }
        return (c, editions || c.token == "parallels")
    }
    static func index(_ l: [Cask]) -> [String: [Cask]] {
        var d: [String: [Cask]] = [:]
        for c in l { for n in Set(c.apps) { d[n.lowercased(), default: []].append(c) } }
        return d
    }
}

final class CatalogProvider: Provider {
    let key = "catalogue", name = "Autres applis"
    let catalog: Catalog, stop: () -> Bool
    /// Applis déjà traitées par une source plus précise.
    var skip: () -> (paths: Set<String>, tokens: Set<String>) = { ([], []) }
    init(_ c: Catalog, stop: @escaping () -> Bool) { catalog = c; self.stop = stop }

    static func update(_ a: InstalledApp, _ c: Cask, os: String) -> String? {
        let parts = c.version.split(separator: ",").map(String.init)
        let v = Version.visible(c.version)
        guard !Version.isPrerelease(a.short), c.version != "latest",
              Version.compare(c.minOS, os) <= 0 else { return nil }
        // Certaines applis n'affichent que leur numéro interne.
        if !Version.comparable(v, a.version) || parts.contains(a.short) || parts.contains(a.build) { return nil }
        // « 10.0.0.4893 » pour une appli qui affiche « 10.0.0 » : la fin est un numéro de fabrication, pas une nouveauté.
        let x = Version.parts(a.version), y = Version.parts(v)
        if x.count >= 3, y.count > x.count, Array(y.prefix(x.count)) == x, y[x.count] >= 1000 { return nil }
        return Version.newer(v, than: a.version) ? v : nil
    }

    func scan(_ ctx: ScanContext) throws -> [UpdateItem] {
        let index = Catalog.index(try catalog.load()), tokens = catalog.byToken(), s = skip()
        var unknown: [String] = []
        let items: [UpdateItem] = ctx.apps.filter { !$0.fromStore && !s.paths.contains($0.path) && !$0.bundleID.hasPrefix("com.apple.") }.compactMap { a in
            guard let m = Catalog.match(a, index) else { unknown.append(a.name); return nil }
            let (c, paid) = Catalog.sameEdition(m, a, tokens)
            if s.tokens.contains(c.token) { return nil }
            guard let v = Self.update(a, c, os: ctx.system.osVersion) else { return nil }
            let i = UpdateItem(source: key, group: "Appli", title: a.name, current: a.version, available: v, key: a.bundleID)
            i.appPath = a.path
            i.payload = ["url": c.url, "sha": c.sha ?? ""]
            // Parallels pose aussi ses propres services : une simple copie ne suffit pas.
            if m.token == "parallels" { i.installable = false; i.selected = false; i.note = "Ouvre Parallels pour la mettre à jour" }
            else if paid { i.selected = false; i.note = "Nouvelle version majeure, peut demander une licence payante" }
            return i
        }
        if !unknown.isEmpty { ctx.note("Non suivies, à vérifier toi-même : " + unknown.joined(separator: ", ")) }
        return items
    }

    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome {
        guard let p = item.appPath, let a = InstalledApp.read(p), let u = URL(string: item.payload["url"] ?? "") else { throw Fail("Appli introuvable.") }
        let sha = item.payload["sha"] ?? ""
        let v = try Replace.install(.init(url: u, sha256: sha.isEmpty ? nil : sha, edSignature: nil), over: a, stop: stop, progress)
        return Outcome(state: .done, message: "Version \(v) installée")
    }
}

enum Links {
    static let softwareUpdate = "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"
    static let appManagement = "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles"
}
