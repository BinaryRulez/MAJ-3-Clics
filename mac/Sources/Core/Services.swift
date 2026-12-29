import Foundation

/// Un service de macOS qui peut s'emballer : ce que c'est, pourquoi, et les étapes de plus en plus fortes pour le calmer.
struct ServiceGuide {
    enum Act { case admin(String), link(String) }
    struct Step { let button: String, title: String, warning: String, act: Act }
    let what: String, why: String, steps: [Step]
}

enum Services {
    static let bluetoothPane = "x-apple.systempreferences:com.apple.BluetoothSettings"
    static let guides: [String: ServiceGuide] = [
        "BTLEServer": ServiceGuide(
            what: "BTLEServer est un service d'Apple. Il gère le Bluetooth basse énergie : écouteurs, souris, montre, capteurs. Au repos, il ne consomme presque rien.",
            why: "Il s'emballe quand un accessoire se déconnecte sans arrêt, ou après une vérification de mise à jour d'écouteurs comme des AirPods. Ça use la batterie et chauffe, mais ce n'est pas un virus.",
            steps: bluetooth("BTLEServer")),
        "bluetoothd": ServiceGuide(
            what: "bluetoothd est le service Bluetooth principal d'Apple.",
            why: "Il s'emballe surtout quand un accessoire est en limite de portée ou presque déchargé.",
            steps: bluetooth("bluetoothd")),
        "photoanalysisd": photos("photoanalysisd"), "mediaanalysisd": photos("mediaanalysisd")]

    /// Demande l'arrêt, puis force seulement les anciens processus qui l'ont ignoré. macOS rouvre le service au besoin.
    static func restart(_ n: String) -> String {
        "P=$(/usr/bin/pgrep -x \(n)); /usr/bin/killall \(n); /bin/sleep 3; for p in $P; do /bin/kill -0 $p 2>/dev/null && /bin/kill -9 $p; done; true"
    }
    static func pids(_ n: String) -> Set<String> { Set(Shell.text("/usr/bin/pgrep", ["-x", n]).split(separator: "\n").map(String.init)) }
    private static func bluetooth(_ n: String) -> [ServiceGuide.Step] {
        [.init(button: "Relancer ce service", title: "Relancer " + n, warning: "S'il ignore la demande, son arrêt est forcé. Le Bluetooth peut se couper quelques secondes", act: .admin(restart(n))),
         .init(button: "Aller plus loin", title: "Relancer tout le Bluetooth", warning: "Souris, clavier et écouteurs Bluetooth se coupent environ 10 secondes", act: .admin("/usr/bin/killall -9 BTLEServer bluetoothd 2>/dev/null; /bin/sleep 1; true")),
         .init(button: "Trouver l'accessoire", title: "Trouver l'accessoire responsable", warning: "Déconnecte tes accessoires un par un et recharge-les. Le coupable est celui dont le départ calme le service", act: .link(bluetoothPane)),
         .init(button: "Redémarrer le Mac", title: "Redémarrer le Mac", warning: "Remet tout le Bluetooth à zéro", act: .link("restart"))]
    }
    private static func photos(_ n: String) -> ServiceGuide {
        ServiceGuide(what: "\(n) est un service d'Apple. Il analyse tes photos et vidéos pour la recherche et les souvenirs.", why: "C'est normal après un import. Il s'arrête seul, plus vite sur secteur.",
                     steps: [.init(button: "Relancer ce service", title: "Relancer " + n, warning: "Il reprendra plus tard", act: .admin(restart(n))),
                             .init(button: "Redémarrer le Mac", title: "Redémarrer le Mac", warning: "Dernier recours", act: .link("restart"))])
    }

    /// `top -l 2 -stats cpu,command` : seule la deuxième mesure est instantanée. Rend [(nom, % d'un cœur)].
    static func parseTop(_ s: String) -> [(String, Double)] {
        guard let r = s.range(of: "%CPU", options: .backwards) else { return [] }
        return s[r.upperBound...].split(separator: "\n").dropFirst().compactMap { l in
            let p = l.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard p.count == 2, let v = Double(p[0]) else { return nil }
            return (p[1].trimmingCharacters(in: .whitespaces), v)
        }
    }
    static func top(seconds: Int = 3) -> [(String, Double)] {
        parseTop(Shell.text("/usr/bin/top", ["-l", "2", "-s", String(seconds), "-o", "cpu", "-n", "25", "-stats", "cpu,command"], timeout: 40))
    }
    /// `top` coupe les noms longs.
    static func load(_ name: String, _ rows: [(String, Double)]) -> Double { rows.filter { !$0.0.isEmpty && (name == $0.0 || ($0.0.count >= 15 && name.hasPrefix($0.0))) }.reduce(0) { $0 + $1.1 } }
}
