import SwiftUI
import AppKit

/// Une ligne de l'état du moteur, lue par nom.
struct Line: Identifiable {
    let d: [String: Any]
    var id: String { let i = s("id"); return i.isEmpty ? s("path") : i }
    func s(_ k: String) -> String { d[k] as? String ?? "" }
    func i(_ k: String) -> Int { d[k] as? Int ?? 0 }
    func b(_ k: String) -> Bool { d[k] as? Bool ?? false }
}

enum Tab: String, CaseIterable, Identifiable {
    case maj, sante, opti, suivi, reglages
    var id: String { rawValue }
    var title: String { ["maj": "Mises à jour", "sante": "Santé", "opti": "Optimiser", "suivi": "Activité", "reglages": "Réglages"][rawValue]! }
    var symbol: String { ["maj": "arrow.down.circle.fill", "sante": "heart.fill", "opti": "gauge.with.dots.needle.67percent", "suivi": "clock.fill", "reglages": "gearshape.fill"][rawValue]! }
    var color: Color { switch self { case .maj: .blue; case .sante: .pink; case .opti: .orange; case .suivi: .purple; case .reglages: .gray } }
}

func plural(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n > 1 ? "s" : "")" }

/// État affiché. `send` transmet un clic à l'appli.
final class Screen: ObservableObject {
    @Published var s: [String: Any] = [:]
    @Published var live: [String: Any] = [:]
    @Published var tab: Tab? = .maj
    @Published var small = false
    @Published var told: Set<String> = []                // explications dépliées
    @Published var askOpen = false
    @Published var askTrash = false
    var send: (String, [String: Any]) -> Void = { _, _ in }

    func list(_ k: String) -> [Line] { (s[k] as? [[String: Any]] ?? []).map { Line(d: $0) } }
    func text(_ k: String) -> String { s[k] as? String ?? "" }
    func num(_ k: String) -> Int { s[k] as? Int ?? 0 }
    func pref(_ k: String) -> Bool { (s["prefs"] as? [String: Any])?[k] as? Bool ?? false }
    var mac: Line { Line(d: s["mac"] as? [String: Any] ?? [:]) }
    var phase: String { text("phase") }
    var busy: Bool { ["scanning", "installing", "optimizing"].contains(phase) }
    var picked: [Line] { list("items").filter { $0.b("selected") && $0.b("installable") && !["done", "user"].contains($0.s("state")) } }
    /// Les mises à jour qui ont un interrupteur, et celles qui sont laissées de côté.
    var choices: [Line] { list("items").filter { $0.b("installable") && $0.s("state") == "waiting" } }
    var left: [Line] { choices.filter { !$0.b("selected") } }
    var chosen: [Line] { list("options").filter { $0.b("selected") && $0.b("available") } }

    /// Le bouton bouge tout de suite, le moteur confirme juste après.
    func toggle(_ key: String, _ id: String, _ on: Bool, _ cmd: String) {
        var l = s[key] as? [[String: Any]] ?? []
        if let i = l.firstIndex(where: { $0["id"] as? String == id }) { l[i]["selected"] = on; s[key] = l }
        send(cmd, ["id": id, "on": on])
    }
    func toggleAll(_ on: Bool) {
        let ids = Set(choices.map { $0.id })
        s["items"] = (s["items"] as? [[String: Any]] ?? []).map { i in var i = i; if ids.contains(i["id"] as? String ?? "") { i["selected"] = on }; return i }
        send("selectAll", ["on": on])
    }
    func go() {
        if picked.isEmpty { send("scan", [:]) }
        else if picked.contains(where: { $0.b("open") }) { askOpen = true }
        else { send("install", ["close": false]) }
    }
    func optimize() { if chosen.contains(where: { $0.id == "trash" }) { askTrash = true } else { send("optimize", [:]) } }

    enum Tone { case idle, busy, good, warn }
    var head: (title: String, text: String, tone: Tone) {
        let items = list("items"), jobs = list("jobs"), n = picked.count, todo = num("todo")
        func c(_ st: String) -> Int { items.filter { $0.s("state") == st }.count }
        let run = jobs.first { $0.s("state") == "running" }
        let now = run.map { $0.s("title") + ($0.s("detail").isEmpty ? "" : " : " + $0.s("detail")) } ?? "Préparation"
        if busy && (s["stopping"] as? Bool ?? false) { return ("Arrêt en cours", "L'étape en cours se termine proprement.", .busy) }
        switch phase {
        case "scanning": return (jobs.count == 1 ? "Examen du Mac" : "Recherche en cours", jobs.filter { $0.s("state") == "running" }.map { $0.s("title") }.joined(separator: ", "), .busy)
        case "optimizing": return ("Optimisation", now, .busy)
        case "installing": return ("Installation, \(min(num("over") + 1, num("total"))) sur \(num("total"))", now, .busy)
        case "done":
            let ok = c("done"), bad = c("failed"), made = ok > 0 ? plural(ok, "mise") + " à jour faite" + (ok > 1 ? "s" : "") + "." : ""
            if bad > 0 { return ("Terminé, \(bad) en échec", (made + " La raison est dans la liste.").trimmingCharacters(in: .whitespaces), .warn) }
            if c("user") > 0 { return ("Encore un clic", "La fenêtre d'Apple est ouverte : termine là-bas.", .warn) }
            if c("skipped") > 0 { return ("Terminé", (made + " \(c("skipped")) laissée\(c("skipped") > 1 ? "s" : "") de côté.").trimmingCharacters(in: .whitespaces), .warn) }
            if !left.isEmpty { return ("Terminé", (made + " " + plural(left.count, "mise") + " à jour non sélectionnée\(left.count > 1 ? "s" : "").").trimmingCharacters(in: .whitespaces), .good) }
            return ("Ton Mac est à jour", made.isEmpty ? "Rien de plus à installer." : made, .good)
        case "ready":
            let t = todo > 0 ? plural(todo, "point") + " de santé à regarder." : "Santé : rien à signaler."
            if n > 0 { return (n > 1 ? "\(n) mises à jour prêtes" : "1 mise à jour prête", t, .good) }
            if !left.isEmpty { return ("Rien de sélectionné", "Sélectionne les mises à jour que tu veux installer.", .good) }
            if jobs.contains(where: { $0.s("state") == "failed" }) { return ("Vérification incomplète", "Une source n'a pas répondu.", .warn) }
            return ("Ton Mac est à jour", t, todo > 0 ? .warn : .good)
        default: return ("MAJ 3 Clics", "Vérifie macOS, tes applis et la santé du Mac.", .idle)
        }
    }
}

// MARK: Éléments communs

/// Vraies icônes des applis, comme dans le Finder.
struct AppIcon: View {
    let path: String
    var size: CGFloat = 32
    private static var seen: [String: NSImage] = [:]
    static func image(_ p: String) -> NSImage { if let i = seen[p] { return i }; let i = read(p); seen[p] = i; return i }
    private static func read(_ p: String) -> NSImage {
        if !p.isEmpty && FileManager.default.fileExists(atPath: p) { return NSWorkspace.shared.icon(forFile: p) }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
    /// Icône système pour ce qui n'est pas une appli.
    static func path(_ i: Line) -> String {
        if !i.s("path").isEmpty { return i.s("path") }
        switch i.s("group") {
        case "macOS", "Apple": return "/System/Applications/System Settings.app"
        case "App Store": return "/System/Applications/App Store.app"
        default: return "/Applications/\(i.s("title")).app"
        }
    }
    var body: some View { Image(nsImage: Self.image(path)).resizable().frame(width: size, height: size).accessibilityHidden(true) }
}

struct StateIcon: View {
    let state: String
    var body: some View {
        switch state {
        case "running": ProgressView().controlSize(.small)
        case "done", "ok": icon("checkmark.circle.fill", .green, "Fait")
        case "failed", "bad": icon("exclamationmark.circle.fill", .red, "Problème")
        case "user", "reboot", "warn": icon("exclamationmark.triangle.fill", .orange, "À regarder")
        case "info": icon("info.circle.fill", .secondary, "Information")
        case "skipped": icon("minus.circle.fill", .secondary, "Ignoré")
        default: icon("circle", .secondary, "En attente")
        }
    }
    func icon(_ n: String, _ c: Color, _ t: String) -> some View { Image(systemName: n).foregroundStyle(c).imageScale(.large).accessibilityLabel(t) }
}

struct Row<Lead: View, End: View>: View {
    let title: String, text: String
    var tag = "", tagColor = Color.secondary, color = Color.secondary
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let end: () -> End
    var body: some View {
        HStack(spacing: 12) {
            lead()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    if !tag.isEmpty { Text(tag).font(.caption.weight(.medium)).foregroundStyle(tagColor) }
                }
                if !text.isEmpty { Text(text).font(.callout).foregroundStyle(color).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            end()
        }
        .padding(.vertical, 4)
    }
}

/// Copie le détail d'un échec, pour l'étudier ou le donner à quelqu'un. Rien s'il n'y a pas de détail.
struct CopyReport: View {
    let text: String
    @State private var copied = false
    var body: some View {
        if !text.isEmpty {
            Button(copied ? "Copié" : "Copier le détail") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
            }
            .controlSize(.small).fixedSize().help("Copie la raison, la version, l'adresse du fichier et le journal de cette mise à jour")
        }
    }
}

struct Empty: View {
    let symbol: String, title: String, text: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 36, weight: .light)).foregroundStyle(.tertiary).padding(.bottom, 4)
            Text(title).font(.headline)
            if !text.isEmpty { Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
    }
}

// MARK: Fenêtre

/// Icône colorée seulement quand l'appli est au premier plan, blanche sur la sélection en couleur.
struct TabIcon: View {
    let tab: Tab
    @Environment(\.appearsActive) private var active
    @Environment(\.backgroundProminence) private var back
    var body: some View {
        Image(systemName: tab.symbol).symbolRenderingMode(.hierarchical)
            .foregroundStyle(back == .increased ? AnyShapeStyle(.white) : active ? AnyShapeStyle(tab.color) : AnyShapeStyle(.secondary))
    }
}
struct MainView: View {
    @ObservedObject var m: Screen
    static let size = NSSize(width: 940, height: 680), least = NSSize(width: 880, height: 520)
    var body: some View {
        NavigationSplitView {
            List(selection: $m.tab) {
                ForEach(Tab.allCases) { t in
                    Label { Text(t.title) } icon: { TabIcon(tab: t) }
                        .badge(t == .maj ? m.picked.count : t == .sante ? m.num("todo") : 0).tag(t)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 216, max: 260)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.mac.s("model")).font(.callout.weight(.medium)).foregroundStyle(.primary)
                    Text([m.mac.s("chip"), m.mac.s("memory")].filter { !$0.isEmpty }.joined(separator: ", "))
                    Text(m.mac.s("os"))
                }
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 16)
            }
        } detail: {
            Group {
                switch m.tab ?? .maj {
                case .maj: UpdatesView(m: m)
                case .sante: HealthView(m: m)
                case .opti: OptimizeView(m: m)
                case .suivi: ActivityView(m: m)
                case .reglages: SettingsView(m: m)
                }
            }
            .formStyle(.grouped).buttonBorderShape(.capsule)
            .navigationTitle((m.tab ?? .maj).title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if m.busy { Button { m.send("hide", [:]) } label: { Label("Suivi flottant", systemImage: "pip.enter") }.help("Fermer la fenêtre et garder le suivi à l'écran") }
                    else { Button { m.send("scan", [:]) } label: { Label("Rechercher", systemImage: "arrow.clockwise") }.help("Rechercher à nouveau") }
                }
            }
        }
        .alert(openTitle, isPresented: $m.askOpen) {
            Button("Fermer puis rouvrir") { m.send("install", ["close": true]) }.keyboardShortcut(.defaultAction)
            Button("Laisser ouvert") { m.send("install", ["close": false]) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(opened.map { $0.s("title") }.joined(separator: ", ") + ".\nUne appli laissée ouverte n'est pas mise à jour.")
        }
        .alert("Vider la corbeille ?", isPresented: $m.askTrash) {
            Button("Vider et optimiser", role: .destructive) { m.send("optimize", [:]) }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Son contenu sera effacé pour de bon, y compris les anciennes versions des applis.") }
    }
    var opened: [Line] { m.picked.filter { $0.b("open") } }
    var openTitle: String { opened.count > 1 ? "\(opened.count) applis sont ouvertes" : "Une appli est ouverte" }
}

/// Bandeau de verre : il reste en haut, la liste glisse dessous.
struct Banner<Lead: View, End: View>: View {
    let title: String, text: String
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let end: () -> End
    var body: some View {
        HStack(spacing: 16) {
            lead().frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                Text(text).font(.body).foregroundStyle(.secondary).lineLimit(2).contentTransition(.opacity)
            }
            .help(title + "\n" + text)   // un texte coupé reste lisible au survol
            Spacer(minLength: 12)
            end().controlSize(.extraLarge).fixedSize()
        }
        .padding(.leading, 18).padding(.trailing, 22).padding(.vertical, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 6)
        .animation(.smooth, value: title)
    }
}
/// Symbole animé tant que l'avancement est inconnu, puis pourcentage.
struct Working: View {
    let pct: Int
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        if pct < 3 { Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.system(size: 34, weight: .medium)).foregroundStyle(.tint).symbolEffect(.rotate, options: .repeat(.continuous), isActive: !still).accessibilityLabel("En cours") }
        else { Ring(pct: pct, width: 6, unit: true) }
    }
}
struct StopButton: View {
    @ObservedObject var m: Screen
    var body: some View { Button("Arrêter") { m.send("stop", [:]) }.buttonStyle(.glass).disabled(m.s["stopping"] as? Bool ?? false) }
}
struct Header: View {
    @ObservedObject var m: Screen
    var body: some View {
        let h = m.head, n = m.picked.count
        Banner(title: h.title, text: h.text) {
            if m.busy { Working(pct: m.num("pct")) } else { Image(nsImage: NSApp.applicationIconImage).resizable().scaleEffect(1.14).accessibilityHidden(true) }
        } end: {
            if m.busy { StopButton(m: m) }
            else if !m.left.isEmpty {
                // Sur une seule ligne : un bouton de macOS coupe la seconde.
                Button("Mettre à jour les éléments sélectionnés") { m.go() }
                    .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction).disabled(n == 0)
            } else { Button(n > 0 ? "Tout mettre à jour" : "Rechercher") { m.go() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction) }
        }
    }
}
struct UpdatesView: View {
    @ObservedObject var m: Screen
    static let groups = [("macOS", "macOS"), ("App Store", "App Store"), ("Appli", "Applications"), ("Homebrew", "Homebrew")]
    var body: some View {
        let items = m.list("items")
        Form {
            if m.phase == "scanning" {
                Section("En ce moment") {
                    ForEach(m.list("jobs")) { j in
                        Row(title: j.s("title"), text: j.s("detail").isEmpty ? "En attente" : j.s("detail"), color: j.s("state") == "failed" ? .red : .secondary) { StateIcon(state: j.s("state")).frame(width: 24) } end: {}
                    }
                }
            } else {
                if !m.busy && !(m.picked.isEmpty && m.left.isEmpty) { Section { all } }
                ForEach(Self.groups, id: \.0) { g, t in
                    let l = items.filter { ($0.s("group") == "Apple" ? "macOS" : $0.s("group")) == g }
                    if !l.isEmpty { Section(t) { ForEach(l) { item($0) } } }
                }
                if items.isEmpty && m.phase != "idle" { Section { Empty(symbol: "checkmark.circle", title: "Rien à installer", text: "") } }
                let notes = m.s["notes"] as? [String] ?? []
                if !notes.isEmpty { Section("À savoir") { ForEach(notes, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) } } }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { Header(m: m) }
    }
    /// Nouvelle recherche, sauf quand le bouton principal la propose déjà. Puis un seul bouton pour la sélection : il désélectionne tout s'il reste quelque chose de sélectionné, sinon il sélectionne tout.
    var all: some View {
        let t = m.choices.count, n = t - m.left.count
        return HStack {
            if t > 0 { Text("\(n) sur \(t) sélectionnée\(n > 1 ? "s" : "")").foregroundStyle(.secondary) }
            Spacer()
            Button("Rechercher à nouveau") { m.send("scan", [:]) }
            if t > 1 { Button(n > 0 ? "Tout désélectionner" : "Tout sélectionner") { m.toggleAll(n == 0) } }
        }
    }
    func item(_ i: Line) -> some View {
        let st = i.s("state"), active = st != "waiting"
        let v = i.s("current").isEmpty ? i.s("available") : i.s("current") + " → " + i.s("available")
        let text = active && !i.s("message").isEmpty ? i.s("message") : [v, i.s("size"), i.s("note")].filter { !$0.isEmpty }.joined(separator: " · ")
        return Row(title: i.s("title"), text: text, tag: i.b("open") && !active ? "Ouverte" : "", color: st == "failed" ? .red : .secondary) { AppIcon(path: AppIcon.path(i)) } end: {
            if active { CopyReport(text: i.s("report")); StateIcon(state: st) }
            else if i.b("installable") {
                Toggle(i.s("title"), isOn: Binding(get: { i.b("selected") }, set: { m.toggle("items", i.id, $0, "select") })).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(m.busy)
            }
        }
    }
}

struct HealthView: View {
    @ObservedObject var m: Screen
    var body: some View {
        let l = m.list("checks"), todo = l.filter { $0.s("level") == "bad" } + l.filter { $0.s("level") == "warn" }
        Form {
            if !m.live.isEmpty { Section { gauges } }
            if l.isEmpty {
                Section { Empty(symbol: "heart.text.square", title: m.busy ? "Examen en cours" : "Mac pas encore examiné", text: ""); if !m.busy { again("Examiner le Mac") } }
            } else {
                if !todo.isEmpty { Section("À faire") { ForEach(todo) { check($0) } } }
                ForEach(["Matériel", "Système", "Sécurité"], id: \.self) { x in
                    let r = l.filter { c in c.s("section") == x && !todo.contains { $0.id == c.id } }
                    if !r.isEmpty { Section(x) { ForEach(r) { check($0) } } }
                }
                Section { again("Examiner à nouveau") }
            }
        }
    }
    func again(_ t: String) -> some View { HStack { Spacer(); Button(t) { m.send("health", [:]) }.disabled(m.busy); Spacer() } }
    var gauges: some View {
        func v(_ k: String) -> Int { m.live[k] as? Int ?? 0 }
        func c(_ n: Int) -> Color { n > 90 ? .red : n > 75 ? .orange : .green }
        return HStack {
            ring("Processeur", "cpu", v("cpu"), c(v("cpu")))
            ring("Mémoire", "memorychip", v("mem"), c(v("mem")))
            ring("Disque", "internaldrive", v("disk"), c(v("disk")))
            if v("bat") >= 0 { ring("Batterie", m.live["charging"] as? Bool == true ? "battery.100.bolt" : "battery.100", v("bat"), v("bat") < 15 ? .red : v("bat") < 30 ? .orange : .green) }
        }
        .padding(.vertical, 6)
    }
    func ring(_ t: String, _ symbol: String, _ n: Int, _ c: Color) -> some View {
        VStack(spacing: 8) {
            Ring(pct: n, width: 7, color: c, unit: true).frame(width: 64, height: 64)
            Label(t, systemImage: symbol).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
    @ViewBuilder func check(_ c: Line) -> some View {
        let more = c.s("more"), open = m.told.contains(c.id)
        VStack(alignment: .leading, spacing: 10) {
            Row(title: c.s("title"), text: [c.s("value"), c.s("detail")].filter { !$0.isEmpty }.joined(separator: ". ")) { StateIcon(state: c.s("level")).frame(width: 24) } end: {
                if !c.s("action").isEmpty {
                    let b = Button(c.s("action")) { m.send("open", ["id": c.id]) }.disabled(m.busy)
                    if more.isEmpty { b } else { b.buttonStyle(.borderedProminent) }
                }
            }
            if !more.isEmpty {
                Button { withAnimation(.smooth) { if open { m.told.remove(c.id) } else { m.told.insert(c.id) } } } label: {
                    Label("C'est quoi ?", systemImage: open ? "chevron.down" : "chevron.right").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.link).padding(.leading, 36)
                if open { Text(more).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.leading, 36).padding(.bottom, 4) }
            }
        }
    }
}

struct OptimizeView: View {
    @ObservedObject var m: Screen
    static let looks: [String: (String, Color)] = ["memory": ("memorychip", .blue), "caches": ("clock.arrow.circlepath", .orange), "installers": ("shippingbox", .brown), "orphans": ("puzzlepiece.extension", .purple),
                                                   "dns": ("network", .blue), "spotlight": ("magnifyingglass", .gray), "trash": ("trash", .red), "fast": ("hare", .indigo), "eco": ("leaf", .green)]
    var body: some View {
        let o = m.list("options"), n = m.chosen.count, mem = m.list("memory")
        Form {
            if o.isEmpty {
                Section {
                    Empty(symbol: "gauge.with.dots.needle.67percent", title: m.busy ? "Mesure en cours" : "Mac pas encore mesuré", text: "")
                    if !m.busy { HStack { Spacer(); Button("Mesurer ce qui peut être gagné") { m.send("health", [:]) }; Spacer() } }
                }
            } else {
                if !m.text("optimized").isEmpty { Section("Dernier résultat") { ForEach(m.text("optimized").components(separatedBy: "\n"), id: \.self) { Text($0).font(.callout) } } }
                Section("Actions") {
                    ForEach(o) { x in
                        Row(title: x.s("title"), text: x.s("detail") + (x.b("admin") ? ". Demande ton mot de passe Mac" : ""), tag: x.s("gain"), tagColor: .green) { tile(x.id) } end: {
                            if x.b("available") { Toggle(x.s("title"), isOn: Binding(get: { x.b("selected") }, set: { m.toggle("options", x.id, $0, "pick") })).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(m.busy) }
                            else { StateIcon(state: "ok") }
                        }
                    }
                }
                Section("Réglages, effet immédiat") {
                    setting("fast", "Interface plus rapide", "Raccourcit les animations du Dock et des fenêtres. Le Dock redémarre")
                    setting("eco", "Économiser la batterie", "Active le mode économie d'énergie hors secteur. Demande ton mot de passe Mac")
                }
                if !mem.isEmpty {
                    Section("Qui consomme la mémoire") {
                        ForEach(mem) { a in
                            Row(title: a.s("name"), text: Optimize.size(a.i("mb")) + (a.s("keep").isEmpty ? ", pas utilisée" : ", gardée ouverte (" + a.s("keep") + ")")) { AppIcon(path: a.s("path")) } end: {
                                Button("Fermer") { m.send("closeApp", ["path": a.s("path")]) }.disabled(m.busy)
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !o.isEmpty {
                let on = m.phase == "optimizing"
                Banner(title: on ? "Optimisation" : n > 0 ? plural(n, "action") + " choisie" + (n > 1 ? "s" : "") : "Aucune action choisie", text: on ? m.head.text : "Les gains affichés sont mesurés sur ton Mac.") {
                    if m.busy { Working(pct: m.num("pct")) } else { Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 40)).symbolRenderingMode(.hierarchical).foregroundStyle(.orange) }
                } end: {
                    if m.busy { StopButton(m: m) } else { Button("Optimiser") { m.optimize() }.buttonStyle(.glassProminent).disabled(n == 0) }
                }
            }
        }
    }
    func tile(_ id: String) -> some View {
        let l = Self.looks[id] ?? ("gearshape", .gray)
        return Image(systemName: l.0).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).frame(width: 28, height: 28)
            .background(l.1.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).accessibilityHidden(true)
    }
    func setting(_ k: String, _ t: String, _ d: String) -> some View {
        Row(title: t, text: d) { tile(k) } end: {
            Toggle(t, isOn: Binding(get: { m.pref(k) }, set: { m.send("set", ["key": k, "on": $0]) })).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(m.busy)
        }
    }
}

struct ActivityView: View {
    @ObservedObject var m: Screen
    var body: some View {
        let feed = m.s["feed"] as? [[String: Any]] ?? [], hist = m.s["history"] as? [[String: Any]] ?? []
        Form {
            if feed.isEmpty && hist.isEmpty { Section { Empty(symbol: "clock", title: "Aucune opération pour le moment", text: "Chaque mise à jour faite apparaîtra ici.") } }
            if !feed.isEmpty {
                Section(m.busy ? "En direct" : "Dernière opération") {
                    ForEach(Array(feed.reversed().prefix(12).enumerated()), id: \.offset) { _, f in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(f["t"] as? String ?? "").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                            Text(f["s"] as? String ?? "").font(.callout)
                        }
                    }
                }
            }
            if !hist.isEmpty {
                Section("Historique") {
                    ForEach(Array(hist.prefix(60).enumerated()), id: \.offset) { _, d in
                        let x = Line(d: d), at = Date(timeIntervalSince1970: d["at"] as? Double ?? 0)
                        Row(title: x.s("title"), text: x.b("ok") ? [x.s("from"), x.s("to")].filter { !$0.isEmpty }.joined(separator: " → ") : x.s("message"), color: x.b("ok") ? .secondary : .red) {
                            AppIcon(path: x.s("title").hasPrefix("macOS") ? "/System/Applications/System Settings.app" : x.s("title").contains("App Store") ? "/System/Applications/App Store.app" : "/Applications/\(x.s("title")).app")
                        } end: {
                            Text(at.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "fr_FR")))).font(.callout).foregroundStyle(.secondary)
                            CopyReport(text: x.s("report"))
                            StateIcon(state: x.b("ok") ? "done" : "failed")
                        }
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var m: Screen
    var body: some View {
        Form {
            Section {
                pref("login", "Ouvrir à la connexion", "Dans la barre des menus, sans fenêtre")
                pref("daily", "Vérifier chaque jour", "Cherche et prévient, n'installe jamais sans ton clic")
            }
            Section("Autorisations") {
                link("Gestion des apps", "Pour remplacer une appli par sa nouvelle version", "Ouvrir Réglages", "perm")
                link("Accessibilité", "Pour cliquer à ta place dans l'App Store, rien d'autre", "Ouvrir Réglages", "axperm")
            }
            Section("MAJ 3 Clics \(m.text("version"))") {
                pref("self", "Chercher ses nouvelles versions chaque jour", "Prévient, n'installe jamais sans ton clic")
                let v = m.text("newer"), now = m.s["replacing"] as? Bool ?? false
                link(v.isEmpty ? "Nouvelle version" : "Version \(v) disponible", now ? "Installation en cours" : "L'appli se ferme et se rouvre toute seule", v.isEmpty ? "Rechercher" : "Installer", "update").disabled(now || m.busy)
                link("Code source et nouveautés", "Projet libre, licence MIT", "Voir sur GitHub", "github")
            }
            Section("Assistance") { link("Journal", "Le détail de chaque opération", "Afficher", "log") }
        }
    }
    func pref(_ k: String, _ t: String, _ d: String) -> some View {
        Toggle(isOn: Binding(get: { m.pref(k) }, set: { m.send("pref", ["key": k, "on": $0]) })) { Text(t); Text(d) }.toggleStyle(.switch)
    }
    func link(_ t: String, _ d: String, _ b: String, _ cmd: String) -> some View {
        LabeledContent { Button(b) { m.send(cmd, [:]) } } label: { Text(t); Text(d) }
    }
}

// MARK: Suivi flottant

struct FollowView: View {
    @ObservedObject var m: Screen
    static func size(_ small: Bool) -> NSSize { small ? NSSize(width: 330, height: 64) : NSSize(width: 370, height: 330) }
    static func glass(_ m: Screen) -> NSView {
        let v = FirstClick(rootView: FollowView(m: m).environment(\.appearsActive, true).environment(\.controlActiveState, .key)), g = NSGlassEffectView()
        v.sizingOptions = []; g.cornerRadius = 26; g.contentView = v
        return g
    }
    var body: some View {
        let h = m.head, jobs = m.list("jobs"), run = jobs.first { $0.s("state") == "running" }, opt = m.text("optimized")
        let title = m.busy ? (m.phase == "scanning" ? h.title : run?.s("title") ?? h.title) : opt.isEmpty ? h.title : "Optimisation terminée"
        let count = m.phase == "scanning" ? "" : "\(min(m.num("over") + 1, m.num("total"))) sur \(m.num("total")), "
        let line = m.busy ? (run.map { count + $0.s("detail") } ?? h.text) : opt.isEmpty ? h.text : opt.components(separatedBy: "\n")[0]
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                if m.busy { Ring(pct: m.num("pct"), width: 4).frame(width: 36, height: 36) }
                else { StateIcon(state: h.tone == .warn ? "warn" : "done").font(.title).frame(width: 36, height: 36).transition(.scale.combined(with: .opacity)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                }
                .help(title + "\n" + line)
                Spacer(minLength: 4)
                round(m.small ? "chevron.down" : "chevron.up", m.small ? "Agrandir" : "Réduire") { m.send("size", ["small": !m.small]) }
                if !m.busy { round("xmark", "Fermer") { m.send("closeOverlay", [:]) } }
            }
            .padding(.horizontal, 14).frame(height: 64).contentShape(Rectangle()).gesture(WindowDragGesture()).allowsWindowActivationEvents(true)
            if !m.small {
                Divider()
                ScrollViewReader { p in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(jobs) { j in
                                HStack(spacing: 9) {
                                    StateIcon(state: j.s("state")).imageScale(.medium).frame(width: 18)
                                    Text(j.s("title")).lineLimit(1).layoutPriority(1)
                                    Spacer(minLength: 8)
                                    Text(j.s("state") == "running" ? (j.i("pct") >= 0 ? "\(j.i("pct")) %" : time(j.i("secs"))) : j.s("detail")).font(.callout).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                                }
                                .opacity(j.s("state") == "waiting" ? 0.55 : 1).padding(.vertical, 5).contentShape(Rectangle())
                                .help(j.s("detail").isEmpty ? j.s("title") : j.s("title") + "\n" + j.s("detail")).id(j.id)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    .onReceive(m.$s) { _ in if let r = run { p.scrollTo(r.id, anchor: .center) } }
                }
                Divider()
                HStack {
                    Button("Ouvrir") { m.send("show", [:]) }.buttonStyle(.glass)
                    Spacer()
                    if m.busy { StopButton(m: m) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    func time(_ n: Int) -> String { n < 60 ? "\(n) s" : "\(n / 60) min \(String(format: "%02d", n % 60))" }
    func round(_ symbol: String, _ t: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 24, height: 24).background(.quaternary, in: Circle()).contentShape(Circle()) }
            .buttonStyle(.plain).help(t).accessibilityLabel(t)
    }
}
struct Ring: View {
    let pct: Int, width: CGFloat
    var color = Color.accentColor, unit = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            ZStack {
                Circle().stroke(.quaternary, lineWidth: width)
                Circle().trim(from: 0, to: Double(max(2, min(100, pct))) / 100).stroke(color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
                Text(unit ? "\(pct) %" : "\(pct)").font(.system(size: g.size.width * (unit ? 0.24 : 0.32), weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: Double(pct)))
            }
            .padding(width / 2)
        }
        .animation(still ? nil : .smooth, value: pct).accessibilityElement().accessibilityLabel("\(pct) %")
    }
}

/// Réagit au premier clic, même si une autre appli est devant.
final class FirstClick<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }
