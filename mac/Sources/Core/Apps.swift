import Foundation

struct InstalledApp {
    let path: String
    let name: String          // « VLC »
    let bundleID: String
    let short: String         // version visible
    let build: String         // version interne
    let feed: String?         // flux Sparkle
    let edKey: String?
    let fromStore: Bool
    var version: String { short.isEmpty ? build : short }

    static func read(_ path: String) -> InstalledApp? {
        let u = URL(fileURLWithPath: path)
        guard let d = try? Data(contentsOf: u.appendingPathComponent("Contents/Info.plist")),
              let i = (try? PropertyListSerialization.propertyList(from: d, options: [], format: nil)) as? [String: Any],
              let id = i["CFBundleIdentifier"] as? String else { return nil }
        return InstalledApp(path: path, name: u.deletingPathExtension().lastPathComponent, bundleID: id,
                            short: i["CFBundleShortVersionString"] as? String ?? "", build: i["CFBundleVersion"] as? String ?? "",
                            feed: i["SUFeedURL"] as? String, edKey: i["SUPublicEDKey"] as? String,
                            fromStore: FileManager.default.fileExists(atPath: path + "/Contents/_MASReceipt/receipt"))
    }

    /// Applis iPhone et iPad installées sur le Mac : rangées autrement, sans version lisible ici.
    static func phoneApps(_ dir: String = "/Applications") -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted()
            .filter { $0.hasSuffix(".app") && FileManager.default.fileExists(atPath: dir + "/" + $0 + "/Wrapper") }.map { String($0.dropLast(4)) }
    }

    /// Applis des dossiers Applications (et de leurs sous-dossiers directs), hors applis Apple livrées avec macOS.
    static func all() -> [InstalledApp] {
        let fm = FileManager.default
        var out: [InstalledApp] = []
        func visit(_ dir: String, _ depth: Int) {
            for n in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !n.hasPrefix(".") {
                let p = dir + "/" + n
                if n.hasSuffix(".app") { if let a = read(p) { out.append(a) } }
                else if depth > 0 {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue,
                       (try? fm.destinationOfSymbolicLink(atPath: p)) == nil { visit(p, depth - 1) }
                }
            }
        }
        visit("/Applications", 1)
        visit(fm.homeDirectoryForCurrentUser.path + "/Applications", 1)
        return out.filter { $0.bundleID != "fr.maj3clics.mac" }
    }
}
