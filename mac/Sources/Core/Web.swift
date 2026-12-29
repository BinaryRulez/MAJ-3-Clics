import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum Web {
    /// Refus du serveur, avec son code : 404 veut dire « retiré ».
    struct Status: LocalizedError { let code: Int; var errorDescription: String? { "Le serveur répond \(code)." } }
    static let agent = "MAJ-3-Clics/1.0"
    static func request(_ url: URL, timeout: Double) throws -> URLRequest {
        guard url.scheme == "https" else { throw Fail("Adresse non sécurisée refusée.") }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        return r
    }

    static func get(_ url: URL, timeout: Double = 25) throws -> Data {
        let sem = DispatchSemaphore(value: 0)
        var res: Result<Data, Error> = .failure(Fail("Pas de réponse."))
        let t = URLSession.shared.dataTask(with: try request(url, timeout: timeout)) { d, r, e in
            if let e = e { res = .failure(e) }
            else if let c = (r as? HTTPURLResponse)?.statusCode, c != 200 { res = .failure(Status(code: c)) }
            else { res = .success(d ?? Data()) }
            sem.signal()
        }
        t.resume()
        if sem.wait(timeout: .now() + timeout * 3) == .timedOut { t.cancel(); throw Fail("Connexion trop lente.") }
        return try res.get()
    }

    /// Télécharge vers un fichier en suivant l'avancement.
    static func download(_ url: URL, to folder: URL, stop: @escaping () -> Bool, _ progress: @escaping Progress) throws -> URL {
        let d = Downloader(folder: folder, progress: progress)
        let s = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
        defer { s.finishTasksAndInvalidate() }
        let t = s.downloadTask(with: try request(url, timeout: 60))
        t.resume()
        while d.sem.wait(timeout: .now() + 0.5) == .timedOut { if stop() { t.cancel(); throw Fail("Arrêté.") } }
        if let e = d.error { throw e }
        guard let f = d.file else { throw Fail("Téléchargement incomplet.") }
        return f
    }

    final class Downloader: NSObject, URLSessionDownloadDelegate {
        let sem = DispatchSemaphore(value: 0), folder: URL, progress: Progress
        var file: URL?, error: Error?, last = -1
        init(folder: URL, progress: @escaping Progress) { self.folder = folder; self.progress = progress }
        func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo l: URL) {
            if let c = (t.response as? HTTPURLResponse)?.statusCode, c != 200 { error = Status(code: c); return }
            let dest = folder.appendingPathComponent("archive")
            do { try FileManager.default.moveItem(at: l, to: dest); file = dest } catch { self.error = error }
        }
        func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData w: Int64, totalBytesWritten n: Int64, totalBytesExpectedToWrite total: Int64) {
            let pct = total > 0 ? Int(n * 100 / total) : -1
            let mb = Int(n / 1_000_000)
            let mark = total > 0 ? pct : mb
            guard mark != last else { return }
            last = mark
            progress(total > 0 ? "Téléchargement, \(mb) / \(max(1, Int(total / 1_000_000))) Mo" : "Téléchargement, \(mb) Mo", pct)
        }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
            if let e = e, error == nil { error = e }
            sem.signal()
        }
        /// Une redirection vers http est refusée.
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler c: @escaping (URLRequest?) -> Void) {
            c(q.url?.scheme == "https" ? q : nil)
        }
    }
}
