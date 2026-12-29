import Foundation

/// Nouvelle version de MAJ 3 Clics lui-même, publiée sur GitHub.
/// Le dépôt contient aussi la version Windows (étiquettes « v1.2.3 ») : les versions Mac s'appellent « mac-v1.2.3 ».
enum SelfUpdate {
    static let page = "https://github.com/BinaryRulez/MAJ-3-Clics", bundleID = "fr.maj3clics.mac"
    static let archive = "MAJ-3-Clics-Mac.zip", sums = "SHA256SUMS.txt"
    static let tags = URL(string: page + ".git/info/refs?service=git-upload-pack")!
    static func file(_ version: String, _ name: String) -> URL { URL(string: "\(page)/releases/download/mac-v\(version)/\(name)")! }
    static let gone = Fail("Cette mise à jour n'existe plus.")

    /// Versions Mac publiées, la plus récente d'abord. Lit la liste des étiquettes du dépôt.
    static func versions(_ refs: Data) -> [String] {
        String(decoding: refs, as: UTF8.self).split(separator: "\n").compactMap { l in
            guard let r = l.range(of: #"refs/tags/mac-v\d+\.\d+\.\d+$"#, options: .regularExpression) else { return nil }
            return String(l[r].dropFirst("refs/tags/mac-v".count))
        }.sorted { Version.compare($0, $1) > 0 }
    }

    /// Version plus récente que `current`, ou nil. Une étiquette sans fichiers est une version retirée : on passe à la suivante.
    static func newer(than current: String, tags: () throws -> Data = { try Web.get(tags) }, sums: (String) throws -> Data = { try Web.get(file($0, sums)) }) throws -> String? {
        for v in versions(try tags()) where Version.newer(v, than: current) {
            do { if hash(String(decoding: try sums(v), as: UTF8.self)) != nil { return v } }
            catch let e as Web.Status where e.code == 404 { continue }
        }
        return nil
    }

    /// Empreinte de l'archive dans SHA256SUMS.txt : « <sha256>  MAJ-3-Clics-Mac.zip ».
    static func hash(_ s: String) -> String? {
        for l in s.split(whereSeparator: \.isNewline) {
            let p = l.split(whereSeparator: \.isWhitespace)
            if p.count == 2, p[1].drop(while: { $0 == "*" }) == archive, p[0].count == 64 { return p[0].lowercased() }
        }
        return nil
    }

    /// Télécharge puis remplace l'appli `dest`. Elle continue de tourner : il reste à la relancer.
    static func install(_ version: String, over dest: URL, _ progress: @escaping Progress) throws {
        // macOS lance d'une copie temporaire une appli jamais rangée dans Applications.
        guard !dest.path.contains("/AppTranslocation/") else { throw Fail("Glisse d'abord MAJ 3 Clics dans le dossier Applications, puis ouvre-la de là.") }
        let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("maj3-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: tmp) }
        do {
            guard let want = hash(String(decoding: try Web.get(file(version, sums)), as: UTF8.self)) else { throw gone }
            let zip = try Web.download(file(version, archive), to: tmp, stop: { false }, progress)
            try replace(dest, with: zip, sha256: want, version: version, in: tmp)
        } catch let e as Web.Status where e.code == 404 { throw gone }
    }

    /// Vérifie l'archive, puis échange les deux applis. En cas d'échec, l'ancienne reste ou revient à sa place.
    static func replace(_ dest: URL, with zip: URL, sha256 want: String, version: String, in tmp: URL, trash: (URL) throws -> URL? = Replace.trash) throws {
        let fm = FileManager.default, box = tmp.appendingPathComponent("contenu"), fresh = box.appendingPathComponent("MAJ 3 Clics.app")
        guard try Replace.sha256(zip) == want else { throw Fail("Empreinte différente, fichier refusé.") }
        guard try Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, box.path], timeout: 300).ok,
              let new = InstalledApp.read(fresh.path), new.bundleID == bundleID, new.short == version else { throw Fail("Le fichier téléchargé n'est pas la version attendue.") }
        guard try Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", fresh.path], timeout: 120).ok else { throw Fail("Signature invalide, rien n'a été changé.") }

        let staged = dest.deletingLastPathComponent().appendingPathComponent(".maj3-" + UUID().uuidString + ".app")
        defer { try? fm.removeItem(at: staged) }
        guard try Shell.run("/usr/bin/ditto", [fresh.path, staged.path], timeout: 300).ok else { throw Fail("Pas le droit d'écrire dans ce dossier Applications.") }
        let old: URL?
        do { old = try trash(dest) } catch { Log.write("Corbeille : \(error)"); throw Fail(Replace.permission) }
        do { try fm.moveItem(at: staged, to: dest) }
        catch {
            if let o = old { try? fm.moveItem(at: o, to: dest) }
            throw Fail("Remplacement impossible, l'ancienne version est remise.")
        }
    }
}
