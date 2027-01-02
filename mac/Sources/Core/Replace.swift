import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Remplace une appli par sa nouvelle version, seulement si elle vient du même développeur.
enum Replace {
    struct Request { let url: URL; let sha256: String?; let edSignature: String? }

    static func team(_ path: String) -> String? {
        let r = try? Shell.run("/usr/bin/codesign", ["-dv", "--verbose=2", path], timeout: 60, mergeErrors: true)
        return parseTeam(r?.out ?? "")
    }
    static func parseTeam(_ s: String) -> String? {
        for l in s.split(separator: "\n") where l.hasPrefix("TeamIdentifier=") {
            let t = l.dropFirst("TeamIdentifier=".count)
            return t == "not set" || t.isEmpty ? nil : String(t)
        }
        return nil
    }

    static func install(_ req: Request, over app: InstalledApp, stop: @escaping () -> Bool, _ progress: @escaping Progress) throws -> String {
        let fm = FileManager.default
        guard let oldTeam = team(app.path) else { throw Fail("Appli sans signature vérifiable : mets-la à jour depuis son site.") }
        let tmp = fm.temporaryDirectory.appendingPathComponent("maj3-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: tmp) }

        progress("Téléchargement", 0)
        let file = try Web.download(req.url, to: tmp, stop: stop) { m, p in progress(m, p < 0 ? -1 : p * 70 / 100) }
        let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int ?? 0
        let first = (try? FileHandle(forReadingFrom: file)).map { h in h.readData(ofLength: 8).map { String(format: "%02x", $0) }.joined() } ?? ""
        Log.write("Fichier reçu : \(req.url.absoluteString), \(size) octets, début \(first), type \(kind(file))")
        progress("Vérification du fichier", 72)
        try check(file, req, app)

        progress("Ouverture du fichier", 76)
        let box = tmp.appendingPathComponent("contenu")
        var mount: String?
        defer { if let m = mount { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", m, "-force"], timeout: 60) } }
        let root = try unpack(file, into: box) { mount = $0 }
        guard let found = find(root, app.bundleID, 3) else { throw Fail("L'appli attendue n'est pas dans le téléchargement.") }

        // Les contrôles portent sur la copie qui sera installée, pas sur l'image disque.
        progress("Préparation de la copie", 79)
        let copy = tmp.appendingPathComponent("copie/" + URL(fileURLWithPath: found.path).lastPathComponent)
        if mount == nil { try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true); try fm.moveItem(atPath: found.path, toPath: copy.path) }
        else { guard try Shell.run("/usr/bin/ditto", [found.path, copy.path], timeout: 600).ok else { throw Fail("Copie impossible, rien n'a été changé. Vérifie la place libre sur ton Mac.") } }
        let cleaned = clean(copy)
        if !cleaned.isEmpty { Log.write("Attributs du Finder retirés de \(cleaned.count) fichiers : " + cleaned.prefix(5).joined(separator: ", ")) }
        guard let fresh = InstalledApp.read(copy.path) else { throw Fail("L'appli attendue n'est pas dans le téléchargement.") }

        progress("Contrôle de la signature", 82)
        guard try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", fresh.path], timeout: 300).ok else { throw Fail("Signature invalide, rien n'a été changé.") }
        guard team(fresh.path) == oldTeam else { throw Fail("Développeur différent, rien n'a été changé.") }
        guard try Shell.run("/usr/sbin/spctl", ["--assess", "--type", "execute", fresh.path], timeout: 300).ok else { throw Fail("macOS refuse cette version, rien n'a été changé.") }
        let c = Version.compare(fresh.version, app.version)
        guard c > 0 || (c == 0 && Version.compare(fresh.build, app.build) > 0) else { throw Fail("Le téléchargement n'est pas plus récent.") }
        if stop() { throw Fail("Arrêté.") }

        progress("Installation", 90)
        let dest = URL(fileURLWithPath: app.path)
        let staged = dest.deletingLastPathComponent().appendingPathComponent(".maj3-" + UUID().uuidString + ".app")
        defer { try? fm.removeItem(at: staged) }
        do { try fm.moveItem(at: copy, to: staged) }
        catch { Log.write("Copie dans Applications : \(error)"); throw Fail("Pas le droit d'écrire dans ce dossier Applications.") }
        // L'ancienne version va dans la corbeille : retour arrière possible.
        let old: URL?
        do { old = try trash(dest) } catch { Log.write("Corbeille : \(error)"); throw Fail(permission) }
        do { try fm.moveItem(at: staged, to: dest) }
        catch {
            if let o = old { try? fm.moveItem(at: o, to: dest) }
            throw Fail("Remplacement impossible, l'ancienne version est remise.")
        }
        guard let now = InstalledApp.read(dest.path), Version.compare(now.version, fresh.version) == 0 else { throw Fail("La version installée ne correspond pas.") }
        return now.version
    }
    /// Ouvre le téléchargement et rend le dossier où chercher l'appli. `mounted` reçoit l'image disque à éjecter ensuite.
    static func unpack(_ file: URL, into box: URL, mounted: (String) -> Void) throws -> String {
        func run(_ tool: String, _ args: [String], errors: Bool = true) throws -> String {
            let r = try Shell.run(tool, args, timeout: 600, mergeErrors: errors)
            if !r.ok { throw Fail(unreadable) }
            return r.out
        }
        let k = kind(file)
        if k == .pkg { throw Fail("Cette appli s'installe avec un programme à part : ouvre-la pour la mettre à jour.") }
        if k == .zip { _ = try run("/usr/bin/ditto", ["-x", "-k", file.path, box.path]); return box.path }
        try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
        if k == .tar { _ = try run("/usr/bin/tar", ["-xf", file.path, "-C", box.path]); return box.path }
        guard let m = mountPoint(try run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-readonly", "-noautoopen", "-mountrandom", box.path, "-plist"], errors: false)) else { throw Fail(unreadable) }
        mounted(m)
        return m
    }
    /// Retire ce que le Finder pose sur les fichiers (couleur, icône) : la signature ne le couvre pas et `codesign --strict` le refuse.
    /// Google Chrome est livré ainsi. Le contenu signé n'est pas touché, et le contrôle strict passe ensuite. Rend les fichiers nettoyés.
    static func clean(_ app: URL) -> [String] {
        #if os(macOS)
        let root = app.path
        var done: [String] = []
        for rel in [""] + (FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? []) {
            let p = rel.isEmpty ? root : root + "/" + rel
            let n = listxattr(p, nil, 0, XATTR_NOFOLLOW)
            guard n > 0 else { continue }
            var b = [CChar](repeating: 0, count: n)
            guard listxattr(p, &b, n, XATTR_NOFOLLOW) > 0 else { continue }
            let names = b.split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
            for a in ["com.apple.FinderInfo", "com.apple.ResourceFork"] where names.contains(a) {
                var ok = removexattr(p, a, XATTR_NOFOLLOW) == 0
                var st = stat()
                // Un fichier en lecture seule garde ses attributs : il est ouvert le temps de l'opération.
                if !ok, lstat(p, &st) == 0, st.st_mode & S_IFMT != S_IFLNK {
                    chmod(p, (st.st_mode & 0o7777) | 0o200); ok = removexattr(p, a, XATTR_NOFOLLOW) == 0; chmod(p, st.st_mode & 0o7777)
                }
                if ok { if done.last != rel { done.append(rel) } } else { Log.write("Attribut \(a) non retiré : \(rel)") }
            }
        }
        return done
        #else
        return []
        #endif
    }
    static let unreadable = "Le fichier téléchargé ne s'ouvre pas, rien n'a été changé. Réessaie. Si ça recommence, ouvre l'appli : elle peut souvent se mettre à jour elle-même."
    static let permission = "Autorise MAJ 3 Clics dans Réglages, Gestion des apps, puis relance."

    static func sha256(_ file: URL) throws -> String {
        #if canImport(CryptoKit)
        var h = SHA256(); let f = try FileHandle(forReadingFrom: file); defer { try? f.close() }
        while true { let d = f.readData(ofLength: 1 << 20); if d.isEmpty { break }; h.update(data: d) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        throw Fail("macOS seulement")
        #endif
    }
    /// Met à la corbeille et rend le nouvel emplacement, pour pouvoir revenir en arrière.
    static func trash(_ u: URL) throws -> URL? {
        #if os(macOS)
        var o: NSURL?
        try FileManager.default.trashItem(at: u, resultingItemURL: &o)
        return o as URL?
        #else
        throw Fail("macOS seulement")
        #endif
    }

    static func check(_ file: URL, _ req: Request, _ app: InstalledApp) throws {
        #if canImport(CryptoKit)
        if let want = req.sha256 {
            guard try sha256(file) == want.lowercased() else { throw Fail("Empreinte différente, fichier refusé.") }
        }
        if let k = app.edKey, req.sha256 == nil {
            guard let sig = req.edSignature.flatMap({ Data(base64Encoded: $0) }), let kd = Data(base64Encoded: k),
                  let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: kd),
                  pub.isValidSignature(sig, for: try Data(contentsOf: file, options: .mappedIfSafe)) else { throw Fail("Signature du flux invalide, fichier refusé.") }
        }
        #endif
    }

    enum Kind { case zip, tar, pkg, dmg }
    static func kind(_ f: URL) -> Kind {
        guard let h = try? FileHandle(forReadingFrom: f) else { return .dmg }
        defer { try? h.close() }
        let b = [UInt8](h.readData(ofLength: 300))
        // Une image disque se reconnaît à sa fin, « koly » : son début peut ressembler à une archive bzip2 ou xz, comme celle de Google Chrome.
        if let n = try? h.seekToEnd(), n >= 512, (try? h.seek(toOffset: n - 512)) != nil, h.readData(ofLength: 4) == Data("koly".utf8) { return .dmg }
        if b.starts(with: [0x50, 0x4B]) { return .zip }
        if b.starts(with: Array("xar!".utf8)) { return .pkg }
        if b.starts(with: [0x1F, 0x8B]) || b.starts(with: [0xFD, 0x37, 0x7A]) || b.starts(with: Array("BZh".utf8)) { return .tar }
        return .dmg
    }

    static func mountPoint(_ plist: String) -> String? {
        // Une licence peut précéder le plist.
        guard let s = plist.range(of: "<?xml"), let o = try? PropertyListSerialization.propertyList(from: Data(plist[s.lowerBound...].utf8), options: [], format: nil),
              let e = (o as? [String: Any])?["system-entities"] as? [[String: Any]] else { return nil }
        return e.compactMap { $0["mount-point"] as? String }.first
    }

    static func find(_ dir: String, _ id: String, _ depth: Int) -> InstalledApp? {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }
        for n in names where n.hasSuffix(".app") { if let a = InstalledApp.read(dir + "/" + n), a.bundleID == id { return a } }
        guard depth > 0 else { return nil }
        for n in names where !n.hasSuffix(".app") && (try? fm.destinationOfSymbolicLink(atPath: dir + "/" + n)) == nil {
            if let a = find(dir + "/" + n, id, depth - 1) { return a }
        }
        return nil
    }
}
