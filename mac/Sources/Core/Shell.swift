import Foundation

struct ShellResult { let code: Int32; let out: String; var ok: Bool { code == 0 } }

enum Shell {
    /// Programme lancé par l'installation en cours, pour pouvoir l'interrompre.
    static let current = Current()
    final class Current {
        private let lock = NSLock(); private var p: Process?
        func set(_ x: Process?) { lock.lock(); p = x; lock.unlock() }
        func stop() { lock.lock(); let x = p; lock.unlock(); if let x = x, x.isRunning { x.terminate() } }
    }

    /// Lance un programme sans passer par un interpréteur : les arguments ne sont jamais interprétés.
    @discardableResult
    static func run(_ exe: String, _ args: [String] = [], timeout: Double = 60, env: [String: String] = [:],
                    mergeErrors: Bool = false, stoppable: Bool = false, line: ((String) -> Void)? = nil) throws -> ShellResult {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var e = ProcessInfo.processInfo.environment
        e["LC_ALL"] = "en_US.UTF-8"; e["LANG"] = "en_US.UTF-8"
        env.forEach { e[$0] = $1 }
        p.environment = e
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        // Pendant une installation, les erreurs d'un programme qui échoue vont dans le journal.
        let errors = !mergeErrors && Log.recording ? Pipe() : nil
        if mergeErrors { p.standardError = out } else if let e = errors { p.standardError = e } else { p.standardError = FileHandle.nullDevice }
        var said = Data()
        let done = DispatchSemaphore(value: 0), eof = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        let lock = NSLock()
        var data = Data(), pending = Data()
        try p.run()
        if stoppable { current.set(p) }
        defer { if stoppable { current.set(nil) } }
        let quiet = DispatchSemaphore(value: 0)
        if let h = errors?.fileHandleForReading {
            DispatchQueue.global().async {
                while true { let d = h.availableData; if d.isEmpty { break }; lock.lock(); if said.count < 20_000 { said.append(d) }; lock.unlock() }
                quiet.signal()
            }
        }
        let h = out.fileHandleForReading
        DispatchQueue.global().async {
            while true {
                let d = h.availableData
                if d.isEmpty { break }
                lock.lock(); data.append(d); lock.unlock()
                guard let line = line else { continue }
                pending.append(d)
                // \r sert aux barres de progression.
                while let i = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                    let s = String(decoding: pending[pending.startIndex..<i], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                    pending.removeSubrange(pending.startIndex...i)
                    if !s.isEmpty { line(s) }
                }
            }
            eof.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if done.wait(timeout: .now() + 5) == .timedOut { kill(p.processIdentifier, SIGKILL) }
            if Log.recording { Log.write("Sans réponse après \(Int(timeout)) s : \(([exe] + args).joined(separator: " "))") }
            throw Fail("Pas de réponse après \(Int(timeout)) secondes.")
        }
        // Un programme enfant peut garder la sortie ouverte : attente bornée.
        _ = eof.wait(timeout: .now() + 2)
        lock.lock(); let text = String(decoding: data, as: UTF8.self); lock.unlock()
        if p.terminationStatus != 0 && Log.recording {
            if errors != nil { _ = quiet.wait(timeout: .now() + 2) }
            lock.lock(); let e = String(decoding: said, as: UTF8.self); lock.unlock()
            Log.write("Code \(p.terminationStatus) : \(([exe] + args).joined(separator: " "))\n" + (text + e).trimmingCharacters(in: .whitespacesAndNewlines).suffix(3000))
        }
        return ShellResult(code: p.terminationStatus, out: text)
    }

    static func text(_ exe: String, _ args: [String] = [], timeout: Double = 20) -> String {
        ((try? run(exe, args, timeout: timeout))?.out ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func plist(_ exe: String, _ args: [String], timeout: Double = 20) -> Any? {
        guard let r = try? run(exe, args, timeout: timeout) else { return nil }
        return try? PropertyListSerialization.propertyList(from: Data(r.out.utf8), options: [], format: nil)
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
