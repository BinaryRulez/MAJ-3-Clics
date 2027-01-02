import Foundation

/// Tout ce que l'écran montre. L'interface ne fait qu'afficher cet état.
final class Engine {
    enum Phase: String { case idle, scanning, ready, installing, done, optimizing }
    struct Job { let id: String; let title: String; var state: ItemState = .waiting; var detail = ""; var pct = -1; var started: Date? }

    private let lock = NSRecursiveLock()
    private let work = DispatchQueue(label: "travail", qos: .userInitiated)
    let system = SystemInfo.current()
    private(set) var phase = Phase.idle
    private(set) var items: [UpdateItem] = []
    private(set) var jobs: [Job] = []
    private(set) var checks: [Check] = []
    private(set) var notes: [String] = []
    private(set) var feed: [[String: String]] = []       // ce qui vient de se passer
    private(set) var history: [[String: Any]] = []
    private(set) var identity = MacIdentity()
    private(set) var lastScan: Date?
    private(set) var options: [Option] = []
    private(set) var memory: [MemoryUse] = []
    private(set) var optimized = ""                      // bilan de la dernière optimisation
    private var tried: [String: Int] = [:]               // étapes déjà faites par service
    var hostApps: () -> [HostApp] = { [] }
    var storeUpdateAll: ([StoreProvider.Target], @escaping Progress, @escaping () -> Bool) throws -> Outcome = { _, _, _ in Outcome(state: .user, message: "Ouvre l'App Store") }
    var emptyTrash: () throws -> Void = {}
    private var stopping = false
    private var providers: [Provider] = []

    var changed: () -> Void = {}
    var openApps: () -> Set<String> = { [] }             // chemins des applis ouvertes
    var quit: (String) -> Bool = { _ in false }          // ferme poliment, vrai si fermée
    var reopen: (String) -> Void = { _ in }
    var keepAwake: (Bool) -> Void = { _ in }
    var finished: (String, String, Bool) -> Void = { _, _, _ in }  // titre, texte, recherche automatique
    var makeProviders: ((Engine) -> [Provider])?

    static let store = Log.testFolder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MAJ 3 Clics")
    private let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    init() {
        if let d = try? Data(contentsOf: Self.store.appendingPathComponent("historique.json")),
           let h = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { history = h }
    }

    var busy: Bool { lock.lock(); defer { lock.unlock() }; return [.scanning, .installing, .optimizing].contains(phase) }
    private var shouldStop: Bool { lock.lock(); defer { lock.unlock() }; return stopping }
    private func mutate(_ f: () -> Void) { lock.lock(); f(); lock.unlock(); changed() }

    private func say(_ s: String) {
        Log.write(s)
        mutate { feed.append(["t": clock.string(from: Date()), "s": s]); if feed.count > 60 { feed.removeFirst(feed.count - 60) } }
    }
    private func job(_ id: String, _ st: ItemState, _ detail: String, _ pct: Int = -1) {
        mutate {
            guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
            if jobs[i].started == nil && st == .running { jobs[i].started = Date() }
            jobs[i].state = st; jobs[i].detail = detail; jobs[i].pct = pct
        }
    }

    private func buildProviders() -> [Provider] {
        if let m = makeProviders { return m(self) }
        let stop: () -> Bool = { [weak self] in self?.shouldStop ?? true }
        let cat = Catalog(system), sparkle = SparkleProvider(stop: stop), others = CatalogProvider(cat, stop: stop)
        others.skip = { (sparkle.checked, BrewProvider.managed()) }
        // Le catalogue passe en dernier : il évite ce que les autres ont déjà vérifié.
        return [MacOSProvider(), StoreProvider { [weak self] t, p in try self?.storeUpdateAll(t, p, stop) ?? Outcome(state: .failed, message: "") }] + (BrewProvider.exe == nil ? [] : [BrewProvider(cat)]) + [sparkle, others]
    }

    // MARK: Recherche

    func scan(auto: Bool = false) {
        lock.lock()
        if busy { lock.unlock(); return }
        phase = .scanning; stopping = false; notes = []; items = []; feed = []
        providers = buildProviders()
        let list = providers
        jobs = list.map { Job(id: $0.key, title: $0.name) } + [Job(id: "sante", title: "Santé du Mac")]
        lock.unlock(); changed()
        work.async { [self] in
            say("Recherche lancée")
            let apps = InstalledApp.all(), ctx = ScanContext(apps: apps, system: system)
            var found = [[UpdateItem]](repeating: [], count: list.count)
            let fl = NSLock(), g = DispatchGroup()
            func one(_ i: Int) {
                let p = list[i]
                if shouldStop { job(p.key, .skipped, "Arrêté"); return }
                job(p.key, .running, "Vérification")
                do {
                    let r = try p.scan(ctx)
                    fl.lock(); found[i] = r; fl.unlock()
                    job(p.key, .done, r.isEmpty ? "Tout est à jour" : "\(r.count) trouvée\(r.count > 1 ? "s" : "")")
                    say("\(p.name) : " + (r.isEmpty ? "rien à installer" : r.map { $0.title }.joined(separator: ", ")))
                } catch {
                    job(p.key, .failed, error.localizedDescription)
                    ctx.note("\(p.name) non vérifié : \(error.localizedDescription)")
                    say("\(p.name) : \(error.localizedDescription)")
                }
            }
            for i in 0..<max(0, list.count - 1) { DispatchQueue.global().async(group: g) { one(i) } }
            DispatchQueue.global().async(group: g) { [self] in health() }
            g.wait()
            if !list.isEmpty { one(list.count - 1) }
            let failed = jobs.contains { $0.state == .failed }, stopped = shouldStop
            mutate {
                items = found.flatMap { $0 }
                notes = ctx.notes
                phase = stopped ? .idle : .ready
                if !stopped { lastScan = Date() }
            }
            let n = items.filter { $0.selected && $0.installable }.count, t = todo
            finished(stopped ? "Recherche arrêtée" : n > 0 ? "\(n) mise\(n > 1 ? "s" : "") à jour prête\(n > 1 ? "s" : "")" : failed ? "Recherche incomplète" : "Tout est à jour",
                     t > 0 ? "Santé : \(t) chose\(t > 1 ? "s" : "") à faire." : "Santé : rien à signaler.", auto)
        }
    }

    var todo: Int { checks.filter { $0.level == .warn || $0.level == .bad }.count }

    private func health() {
        job("sante", .running, "Lecture des informations")
        if identity.os.isEmpty { let m = Health.identity(system); mutate { identity = m } }
        let r = Health.run(system, apps: InstalledApp.all(), tried: tried) { [self] k, n in job("sante", .running, "Contrôle \(k) sur \(n)", k * 100 / n) }
        mutate { checks = r }
        analyze()
        job("sante", .done, todo == 0 ? "Rien à signaler" : "\(todo) à regarder")
    }

    /// Santé seule, visible dans la fenêtre de suivi comme le reste.
    func checkHealth() {
        lock.lock(); if busy { lock.unlock(); return }
        let back = phase
        phase = .scanning; stopping = false; jobs = [Job(id: "sante", title: "Santé du Mac")]
        lock.unlock(); changed()
        work.async { [self] in health(); mutate { phase = back }; finished("Santé vérifiée", todo == 0 ? "Rien à signaler." : "\(todo) à regarder.", false) }
    }

    // MARK: Optimisation

    /// Mesure ce qui peut être gagné. Garde tes choix d'une mesure à l'autre.
    private func analyze() {
        let apps = hostApps(), m = Optimize.memory(Optimize.ps(), apps), o = Optimize.options(apps, memory: m)
        mutate {
            let old = Dictionary(options.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            memory = Array(m.prefix(12))
            options = o.map { n in var n = n; if let p = old[n.id], p.available, n.available { n.selected = p.selected }; return n }
        }
    }
    func pick(_ id: String, _ on: Bool) { mutate { if let i = options.firstIndex(where: { $0.id == id }) { options[i].selected = on } } }

    /// Suite d'actions visible dans le suivi, puis nouvelle mesure et nouveau contrôle de santé.
    private func run(_ steps: [(id: String, title: String, f: (@escaping Progress) throws -> Outcome)], _ title: String) {
        lock.lock(); if busy || steps.isEmpty { lock.unlock(); return }
        let back = phase
        phase = .optimizing; stopping = false; feed = []; optimized = ""
        jobs = steps.map { Job(id: $0.id, title: $0.title) } + [Job(id: "sante", title: "Contrôle du résultat")]
        lock.unlock(); changed()
        work.async { [self] in
            keepAwake(true); defer { keepAwake(false) }
            say(title)
            var bad = 0, text: [String] = []
            for s in steps {
                if shouldStop { job(s.id, .skipped, "Arrêté"); continue }
                job(s.id, .running, "Préparation")
                var o: Outcome
                do { o = try s.f { [self] m, p in job(s.id, .running, m, p) } } catch { o = Outcome(state: .failed, message: error.localizedDescription) }
                if o.state == .failed { bad += 1 }
                job(s.id, o.state, o.message, o.state == .done ? 100 : -1)
                say("\(s.title) : \(o.message)")
                text.append("\(s.title) : \(o.message)")
            }
            health()
            mutate { optimized = text.joined(separator: "\n"); phase = back }
            finished(bad > 0 ? "Terminé, \(bad) en échec" : shouldStop ? "Arrêté" : "Optimisation terminée", text.first ?? "", false)
        }
    }
    /// Lien à ouvrir pour l'étape en cours d'un service, si elle ne se fait pas toute seule.
    func calm(_ name: String) -> String? {
        lock.lock(); let n = tried[name] ?? 0; lock.unlock()
        guard let g = Services.guides[name], !busy else { return nil }
        let i = min(n, g.steps.count - 1), s = g.steps[i]
        if case .link(let l) = s.act { mutate { tried[name] = min(i + 1, g.steps.count - 1) }; return l }
        guard case .admin(let cmd) = s.act else { return nil }
        run([("svc-" + name, s.title, { [self] p in
            p("Mesure avant", -1)
            let before = Services.load(name, Services.top()), old = Services.pids(name)
            p("Attente de ton mot de passe Mac", -1)
            guard try Admin.run(cmd, why: "MAJ 3 Clics : \(s.title). \(s.warning).", timeout: 180, line: { _ in }).ok else { throw Fail("macOS a refusé la commande.") }
            for k in 1...15 { if shouldStop { break }; p("Le service redémarre, mesure dans \(16 - k) s", k * 100 / 16); Thread.sleep(forTimeInterval: 1) }
            p("Mesure après", -1)
            let stuck = !old.isDisjoint(with: Services.pids(name))
            let after = Services.load(name, Services.top(seconds: 5))
            Log.write("\(name) : anciens \(old), encore là : \(stuck), \(Int(before)) % puis \(Int(after)) %")
            if after > 60 || stuck {
                mutate { tried[name] = i + 1 }
                throw Fail((stuck ? "Le service refuse de s'arrêter" : "Pas suffisant") + " : \(Int(before)) % avant, \(Int(after)) % après. Étape suivante dans Santé")
            }
            mutate { tried[name] = 0 }
            return Outcome(state: .done, message: "Réglé : \(Int(before)) % avant, \(Int(after)) % après")
        })], s.title)
        return nil
    }
    func optimize(only: String? = nil) {
        let ids = only.map { [$0] } ?? options.filter { $0.selected && $0.available }.map { $0.id }
        var names = Dictionary(options.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        names["firewall"] = "Activer le pare-feu"
        let label = names
        let stop: () -> Bool = { [weak self] in self?.shouldStop ?? true }
        let adm = ids.filter { Optimize.adminCommands[$0] != nil }
        var granted: Result<Set<String>, Error>?          // une seule demande de mot de passe
        run(ids.map { id in (id, label[id] ?? "Libérer la mémoire", { [self] p in
            switch id {
            case "memory": return Optimize.freeMemory(Optimize.memory(Optimize.ps(), hostApps()), quit: quit, stop: stop, p)
            case "caches": return Optimize.cleanCaches(hostApps(), stop: stop, p)
            case "installers": return Optimize.trashAll(Optimize.installers([Optimize.home + "/Downloads", Optimize.home + "/Desktop"]).map { $0.path }, "installateurs")
            case "orphans": return Optimize.trashAll(Optimize.orphans(Optimize.home + "/Library/LaunchAgents"), "restes")
            case "trash": p("Le Finder vide la corbeille", -1); try emptyTrash(); return Outcome(state: .done, message: "Corbeille vidée")
            default:
                if granted == nil { p("Attente de ton mot de passe Mac", -1); granted = Result { try Optimize.admin(adm, why: "MAJ 3 Clics : " + adm.compactMap { label[$0] }.joined(separator: ", ")) } }
                guard try granted!.get().contains(id) else { throw Fail("macOS a refusé la commande.") }
                return Outcome(state: .done, message: id == "spotlight" ? "Index en reconstruction" : id == "firewall" ? "Activé" : "Fait")
            }
        }) }, "Optimisation lancée")
    }
    /// Ferme une appli choisie à la main dans la liste.
    func close(_ path: String) {
        guard let m = memory.first(where: { $0.path == path }) else { return }
        run([("close", "Fermer " + m.name, { [self] p in
            p("Fermeture", -1)
            return quit(path) ? Outcome(state: .done, message: "environ \(Optimize.size(m.mb)) rendus") : Outcome(state: .failed, message: "Elle attend ta réponse, regarde sa fenêtre")
        })], "Fermeture de " + m.name)
    }
    func setting(_ title: String, _ f: @escaping () throws -> Void) { run([("reglage", title, { p in p("Application du réglage", -1); try f(); return Outcome(state: .done, message: "Fait") })], title) }

    // MARK: Installation

    /// Tout ce qui a encore un interrupteur à l'écran.
    func selectAll(_ on: Bool) { mutate { items.filter { $0.installable && $0.state == .waiting }.forEach { $0.selected = on } } }
    func select(_ id: String, _ on: Bool) { mutate { items.first { $0.id == id }?.selected = on } }
    func stop() { mutate { stopping = true }; Shell.current.stop() }

    func install(closeApps: Bool) {
        lock.lock()
        let picked = items.filter { $0.selected && $0.installable && $0.state != .done && $0.state != .user }
        if busy || picked.isEmpty { lock.unlock(); return }
        // Les étapes qui ouvrent une fenêtre d'Apple passent en dernier.
        let rank = { (i: UpdateItem) in i.payload["restart"] == "1" ? 2 : i.source == "store" ? 1 : 0 }
        let list = picked.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map { $0.element }
        list.forEach { $0.state = .waiting; $0.message = "" }
        phase = .installing; stopping = false; feed = []
        jobs = list.map { Job(id: $0.id, title: $0.title) }
        let provs = Dictionary(providers.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        lock.unlock(); changed()
        work.async { [self] in
            keepAwake(true); defer { keepAwake(false) }
            say("Installation de \(list.count) mise\(list.count > 1 ? "s" : "") à jour")
            for i in list {
                if shouldStop { finish(i, Outcome(state: .skipped, message: "Arrêté avant de commencer")); continue }
                guard let p = provs[i.source] else { continue }
                var closed = false
                if let a = i.appPath, openApps().contains(a) {
                    if !closeApps { finish(i, Outcome(state: .skipped, message: "Appli ouverte, laissée telle quelle")); continue }
                    job(i.id, .running, "Fermeture de l'appli")
                    closed = quit(a)
                    if !closed { finish(i, Outcome(state: .failed, message: "L'appli ne se ferme pas : enregistre ton travail puis relance")); continue }
                }
                say(i.title + " : début")
                mutate { i.state = .running; i.message = "Préparation"; i.report = "" }
                Log.record()
                var step = ""
                job(i.id, .running, "Préparation")
                var out: Outcome
                do {
                    out = try p.install(i) { [self] m, pct in
                        // Une ligne par étape, pas par pour cent.
                        let s = m.components(separatedBy: ",")[0]
                        if s != step { step = s; Log.write("Étape : " + s) }
                        mutate { i.message = pct >= 0 ? "\(m), \(pct) %" : m }
                        job(i.id, .running, m, pct)
                    }
                } catch { out = shouldStop ? Outcome(state: .skipped, message: "Arrêté") : Outcome(state: .failed, message: error.localizedDescription) }
                if closed, let a = i.appPath { reopen(a) }
                let said = Log.recorded()
                if out.state == .failed { mutate { i.report = report(i, out.message, said) } }
                finish(i, out)
            }
            let ok = list.filter { $0.state == .done }.count, ko = list.filter { $0.state == .failed }.count, you = list.filter { $0.state == .user }.count
            mutate { phase = .done }
            save()
            finished(ko > 0 ? "Terminé, \(ko) en échec" : you > 0 ? "Encore un clic de ta part" : shouldStop ? "Arrêté" : "Terminé",
                     "\(ok) sur \(list.count) installée\(ok > 1 ? "s" : "").", false)
        }
    }

    /// Ce qu'il faut pour comprendre un échec sans avoir le Mac sous la main. Le nom du compte n'y figure pas.
    private func report(_ i: UpdateItem, _ why: String, _ said: [String]) -> String {
        let m = identity, v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let about = ["Échec d'une mise à jour dans MAJ 3 Clics \(v) pour Mac",
                     "Élément : \(i.title), \(i.current) vers \(i.available)", "Raison affichée : \(why)",
                     "Source : \(i.group), \(i.id)", "Emplacement : \(i.appPath ?? "aucun")",
                     "Mac : \([m.model, m.chip, m.memory].filter { !$0.isEmpty }.joined(separator: ", ")), macOS \(system.osVersion), puce \(system.arm ? "Apple" : "Intel")"]
        let more = i.payload.sorted { $0.key < $1.key }.filter { !$0.value.isEmpty }.map { "  \($0.key) : \($0.value)" }
        return (about + more + ["", "Journal de cette mise à jour :"] + said).joined(separator: "\n").replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
    private func finish(_ i: UpdateItem, _ o: Outcome) {
        mutate {
            i.state = o.state; i.message = o.message
            if o.state == .done || o.state == .failed {
                history.insert(["at": Date().timeIntervalSince1970, "title": i.title, "from": i.current, "to": i.available, "ok": o.state == .done, "message": o.message, "report": i.report], at: 0)
                if history.count > 200 { history.removeLast(history.count - 200) }
            }
        }
        job(i.id, o.state, o.message, o.state == .done ? 100 : -1)
        say("\(i.title) : \(o.message)")
    }
    private func save() {
        try? FileManager.default.createDirectory(at: Self.store, withIntermediateDirectories: true)
        lock.lock(); let h = history; lock.unlock()
        try? JSONSerialization.data(withJSONObject: h).write(to: Self.store.appendingPathComponent("historique.json"), options: .atomic)
    }

    // MARK: État pour l'écran

    func snapshot() -> [String: Any] {
        let open = openApps()
        lock.lock(); defer { lock.unlock() }
        let over = jobs.filter { ![.waiting, .running].contains($0.state) }.count
        let now = jobs.filter { $0.state == .running }
        let part = now.reduce(0.0) { $0 + Double(max(0, $1.pct)) / 100 }
        return ["phase": phase.rawValue, "stopping": stopping, "mac": identity.json,
                "items": items.map { $0.json(open: $0.appPath.map { open.contains($0) } ?? false) },
                "jobs": jobs.map { ["id": $0.id, "title": $0.title, "state": $0.state.rawValue, "detail": $0.detail, "pct": $0.pct, "secs": $0.state == .running ? Int(Date().timeIntervalSince($0.started ?? Date())) : 0] as [String: Any] },
                "over": over, "total": jobs.count, "pct": jobs.isEmpty ? 0 : Int((Double(over) + part) * 100 / Double(jobs.count)),
                "checks": checks.map { $0.json }, "todo": todo, "notes": notes, "feed": feed.suffix(30).map { $0 }, "history": history,
                "options": options.map { $0.json }, "memory": memory.map { $0.json }, "optimized": optimized,
                "lastScan": lastScan?.timeIntervalSince1970 ?? 0]
    }
}
