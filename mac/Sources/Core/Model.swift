import Foundation

enum ItemState: String { case waiting, running, done, reboot, user, skipped, failed }

/// Une mise à jour trouvée, d'où qu'elle vienne.
final class UpdateItem {
    let id: String
    let source: String          // clé du fournisseur
    let group: String           // texte affiché : « macOS », « App Store »...
    let title: String
    let current: String
    let available: String
    var note = ""
    var size = ""
    var selected = true
    var installable = true
    var appPath: String?        // appli concernée, pour savoir si elle est ouverte
    var state = ItemState.waiting
    var message = ""
    var report = ""             // détail d'un échec, à copier
    var payload: [String: String] = [:]

    init(source: String, group: String, title: String, current: String, available: String, key: String) {
        self.source = source; self.group = group; self.title = title
        self.current = current; self.available = available
        self.id = source + ":" + key
    }

    func json(open: Bool) -> [String: Any] {
        ["id": id, "group": group, "source": source, "title": title, "current": current, "available": available,
         "note": note, "size": size, "selected": selected, "installable": installable, "open": open,
         "state": state.rawValue, "message": message, "report": report, "path": appPath ?? ""]
    }
}

struct Outcome { var state: ItemState; var message: String }

struct Fail: LocalizedError {
    let text: String
    init(_ t: String) { text = t }
    var errorDescription: String? { text }
}

/// Avancement d'une étape : texte, pourcentage (-1 si inconnu).
typealias Progress = (String, Int) -> Void

protocol Provider {
    var key: String { get }
    var name: String { get }
    func scan(_ ctx: ScanContext) throws -> [UpdateItem]
    func install(_ item: UpdateItem, _ progress: @escaping Progress) throws -> Outcome
}

/// Données partagées entre fournisseurs pendant une recherche.
final class ScanContext {
    let apps: [InstalledApp]
    let system: SystemInfo
    private let lock = NSLock()
    private var _notes: [String] = []
    init(apps: [InstalledApp], system: SystemInfo) { self.apps = apps; self.system = system }
    func note(_ s: String) { lock.lock(); _notes.append(s); lock.unlock(); Log.write(s) }
    var notes: [String] { lock.lock(); defer { lock.unlock() }; return _notes }
}

struct SystemInfo {
    var osVersion: String        // « 26.1 »
    var arm: Bool
    var major: Int { Int(osVersion.split(separator: ".").first ?? "0") ?? 0 }
    static func current() -> SystemInfo {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let arm = true
        #else
        let arm = false
        #endif
        return SystemInfo(osVersion: "\(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : ""), arm: arm)
    }
}

/// Journal lisible, dans ~/Library/Logs/MAJ 3 Clics.
enum Log {
    /// Les essais écrivent ailleurs que dans le vrai journal.
    static let testFolder = ProcessInfo.processInfo.environment["MAJ3_ESSAI"].map { URL(fileURLWithPath: $0) }
    static let folder = testFolder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MAJ 3 Clics")
    static let file = folder.appendingPathComponent("journal.txt")
    private static let q = DispatchQueue(label: "journal")
    private static let stamp: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "dd/MM/yyyy HH:mm:ss"; return f }()
    private static let lock = NSLock()
    private static var kept: [String]?
    /// Garde aussi en mémoire ce qui s'écrit pendant une installation, pour pouvoir expliquer un échec.
    static func record() { lock.lock(); kept = []; lock.unlock() }
    static func recorded() -> [String] { lock.lock(); defer { kept = nil; lock.unlock() }; return kept ?? [] }
    static var recording: Bool { lock.lock(); defer { lock.unlock() }; return kept != nil }
    static func write(_ s: String) {
        let at = Date()
        lock.lock(); if let n = kept?.count, n < 400 { kept?.append(stamp.string(from: at) + "  " + s) }; lock.unlock()
        q.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if let n = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, n > 2_000_000 {
                let old = folder.appendingPathComponent("journal-precedent.txt")
                try? fm.removeItem(at: old); try? fm.moveItem(at: file, to: old)
            }
            let line = Data((stamp.string(from: at) + "  " + s + "\n").utf8)
            if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(line); try? h.close() }
            else { try? line.write(to: file) }
        }
    }
}
