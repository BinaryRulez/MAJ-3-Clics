#if DEMO
import Foundation

/// Mises à jour fictives, pour regarder les écrans sans rien installer : DEMO=1 ./compiler.sh
enum Demo {
    final class Fake: Provider {
        let key: String, name: String, list: [UpdateItem]
        init(_ k: String, _ n: String, _ l: [UpdateItem]) { key = k; name = n; list = l }
        func scan(_ ctx: ScanContext) throws -> [UpdateItem] { Thread.sleep(forTimeInterval: 2); return list }
        func install(_ i: UpdateItem, _ p: @escaping Progress) throws -> Outcome {
            for k in 1...20 { p("Téléchargement", k * 5); Thread.sleep(forTimeInterval: 0.1) }
            return Outcome(state: .done, message: "Version \(i.available) installée")
        }
    }
    static func providers(_ e: Engine) -> [Provider] {
        func item(_ s: String, _ g: String, _ t: String, _ a: String, _ b: String, _ size: String = "", _ note: String = "") -> UpdateItem {
            let i = UpdateItem(source: s, group: g, title: t, current: a, available: b, key: t); i.size = size; i.note = note; return i
        }
        let major = item("sparkle", "Appli", "Éditeur de photos", "8.2", "9.0", "", "Nouvelle version majeure, à toi de choisir"); major.selected = false
        return [Fake("macos", "macOS et Apple", [item("macos", "macOS", "macOS Tahoe 26.5", "26.4", "26.5", "3,7 Go", "Se termine dans Réglages, avec un redémarrage")]),
                Fake("sparkle", "Flux des développeurs", [item("sparkle", "Appli", "Lecteur vidéo avec un nom beaucoup trop long pour tenir sur une seule ligne de la fenêtre, même quand elle est agrandie", "3.0.21", "3.0.24"), major]),
                Fake("brew", "Homebrew", [item("brew", "Homebrew", "git", "2.51.0", "2.52.1")])]
    }
}
#endif
