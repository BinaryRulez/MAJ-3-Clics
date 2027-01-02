import Foundation
setenv("MAJ3_ESSAI", NSTemporaryDirectory() + "maj3-essai", 1)
var bad = 0, n = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ w: String) { n += 1; if a != b { bad += 1; print("ÉCHEC \(w): \(a) ≠ \(b)") } }
// versions
eq(Version.compare("1.10", "1.9"), 1, "num"); eq(Version.compare("3.0", "3.0.0"), 0, "zéros"); eq(Version.newer("", than: "1"), false, "vide")
eq(Version.newer("142.0.2,99", than: "142.0.1"), true, "virgule"); eq(Version.isPrerelease("3.0b2"), true, "bêta"); eq(Version.isPrerelease("3.0.24"), false, "stable")
eq(Version.visible("18.3.4-53630"), "18.3.4", "tiret"); eq(Version.comparable("491200", "54.1.0"), false, "Asphalt"); eq(Version.comparable("5", "5.1"), true, "court"); eq(Health.uptime(days: 62).level, .warn, "62 jours")
eq(Engine.store.path.contains("maj3-essai"), true, "historique d'essai")
// softwareupdate
let su = """
Software Update Tool

Finding available software
Software Update found the following new or updated software:
* Label: Safari26.2-26.2
	Title: Safari, Version: 26.2, Size: 204800KiB, Recommended: YES, 
* Label: macOS Tahoe 26.2-25C56
	Title: macOS Tahoe 26.2, Version: 26.2, Size: 3921529KiB, Recommended: YES, Action: restart, 
"""
let f = MacOSProvider.parse(su)
eq(f.count, 2, "su"); eq(f[1].restart, true, "restart"); eq(f[0].restart, false, "safari"); eq(f[1].version, "26.2", "v"); eq(f[1].sizeKB, 3921529, "taille"); eq(f[1].label, "macOS Tahoe 26.2-25C56", "label")
eq(MacOSProvider.percent("Downloading: 45.50%"), 45, "pct"); eq(MacOSProvider.percent("rien"), -1, "pct vide")
// brew
let b = try BrewProvider.parse(Data(#"{"formulae":[{"name":"git","installed_versions":["2.1"],"current_version":"2.2","pinned":false},{"name":"x","installed_versions":["1"],"current_version":"2","pinned":true}],"casks":[{"name":"vlc","installed_versions":["3.0.1"],"current_version":"3.0.2"},{"name":"z","installed_versions":"1","current_version":"2"}]}"#.utf8))
eq(b.map { $0.name }, ["git", "vlc", "z"], "brew"); eq(b[2].installed, "1", "brew str")
// store
eq(StoreProvider.parse(Data(#"{"results":[{"trackId":1,"version":"9","kind":"software"},{"trackId":2,"version":"3.1","kind":"mac-software","minimumOsVersion":"12.0"}]}"#.utf8))?.id, 2, "store")
// sparkle
let xml = """
<?xml version="1.0"?><rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>x</title>
<item><title>2.0</title><sparkle:version>200</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString><sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion><enclosure url="https://e.x/2.zip" sparkle:edSignature="QUJD"/><sparkle:deltas><enclosure url="https://e.x/2.delta" sparkle:version="200" sparkle:deltaFrom="150" sparkle:edSignature="WFhY"/></sparkle:deltas></item>
<item><sparkle:channel>beta</sparkle:channel><enclosure url="https://e.x/3.zip" sparkle:version="300"/></item>
<item><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion><enclosure url="https://e.x/4.zip" sparkle:version="400"/></item>
<item><enclosure url="https://e.x/1.zip" sparkle:version="100" sparkle:shortVersionString="1.0"/></item></channel></rss>
"""
let s = SparkleProvider.best(Data(xml.utf8), os: "26.1")
eq(s?.build, "200", "sparkle"); eq(s?.url, "https://e.x/2.zip", "delta ignoré"); eq(s?.sig, "QUJD", "sig"); eq(s?.short, "2.0", "short"); eq(SparkleProvider.best(Data("<html".utf8), os: "26")?.build, nil, "html")
// catalogue
let cj = #"[{"token":"vlc","version":"3.0.24","url":"https://a/i.dmg","sha256":"ii","artifacts":[{"app":["VLC.app"]},{"uninstall":[{"quit":"org.videolan.vlc"}]}],"variations":{"arm64_tahoe":{"url":"https://a/arm.dmg","sha256":"aa"}}},{"token":"vlc@nightly","version":"4","url":"https://a/n.dmg","sha256":"no_check","artifacts":[{"app":["VLC.app"]}]},{"token":"r","version":"5.1,77","url":"https://a/r","sha256":"no_check","artifacts":[{"app":["Real.app",{"target":"R.app"}]}],"depends_on":{"macos":{">=":["14"]}}},{"token":"p","version":"1","url":"u","artifacts":[{"pkg":["x.pkg"]}]}]"#
func app(_ n: String, _ id: String, _ s: String, _ b: String = "1") -> InstalledApp { InstalledApp(path: "/Applications/\(n).app", name: n, bundleID: id, short: s, build: b, feed: nil, edKey: nil, fromStore: false) }
let cs = try Catalog.parse(Data(cj.utf8), SystemInfo(osVersion: "26.1", arm: true)), ix = Catalog.index(cs)
eq(cs.count, 3, "casks"); eq(Catalog.match(app("VLC", "org.videolan.vlc", "3.0.1"), ix)?.url, "https://a/arm.dmg", "variante")
eq(CatalogProvider.update(app("VLC", "o", "3.0.20"), cs[0], os: "26.1"), "3.0.24", "màj"); eq(CatalogProvider.update(app("VLC", "o", "3.0.24"), cs[0], os: "26.1"), nil, "à jour")
eq(CatalogProvider.update(app("R", "r", "4", "77"), cs[2], os: "26.1"), nil, "numéro interne"); eq(CatalogProvider.update(app("R", "r", "4"), cs[2], os: "13.2"), nil, "macOS trop vieux")
eq(cs[2].sha, nil, "no_check"); eq(cs[2].apps, ["Real.app", "R.app"], "cible")
func ck(_ t: String, _ v: String) -> Cask { Cask(token: t, version: v, url: "u", sha: nil, apps: ["P.app"], minOS: "0", haystack: "") }
let pd = ["parallels": ck("parallels", "26.1.0-5"), "parallels@18": ck("parallels@18", "18.3.4-1"), "chrome": ck("chrome", "160.0")]
eq(Catalog.sameEdition(pd["parallels"]!, app("P", "p", "18.3.3"), pd).cask.token, "parallels@18", "édition achetée")
eq(Catalog.sameEdition(pd["parallels"]!, app("P", "p", "17.1"), pd).paid, true, "édition payante"); eq(Catalog.sameEdition(pd["chrome"]!, app("C", "c", "159.0"), pd).paid, false, "version courante")
eq(CatalogProvider.update(app("P", "p", "18.3.4"), ck("parallels@18", "18.3.4-53630"), os: "26.3"), nil, "Parallels à jour")
eq(CatalogProvider.update(app("P", "p", "10.0.0"), ck("capcut", "10.0.0.4893"), os: "26.3"), nil, "CapCut à jour")
eq(CatalogProvider.update(app("P", "p", "10.0.0"), ck("capcut", "10.0.1.4900"), os: "26.3"), "10.0.1.4900", "CapCut plus récent")
eq(CatalogProvider.update(app("P", "p", "1.2.3"), ck("x", "1.2.3.1"), os: "26.3"), "1.2.3.1", "petit correctif gardé")
let sh = try Shell.run("/bin/sh", ["-n", "-c", Services.restart("BTLEServer")]); eq(sh.code, 0, "syntaxe de la relance")
let topOut = "Processes: 5\n%CPU COMMAND\n0.0  BTLEServer\n\nProcesses: 5\n%CPU COMMAND\n96.4 BTLEServer\n12.0 Google Chrome He\n"
let rows = Services.parseTop(topOut); eq(rows.map { $0.0 }, ["BTLEServer", "Google Chrome He"], "top"); eq(Services.load("BTLEServer", rows), 96.4, "charge")
eq(Health.hogs(rows)?.action, "Relancer ce service", "étape 1"); eq(Health.hogs(rows, ["BTLEServer": 1])?.action, "Aller plus loin", "étape 2"); eq(Health.hogs(rows, ["BTLEServer": 99])?.action, "Redémarrer le Mac", "dernière étape")
eq(Health.hogs(rows)?.more.isEmpty, false, "explication"); eq(Health.hogs([("Inconnu", 97)])?.link, "do:tab", "autre"); eq(Health.hogs([("BTLEServer", 3)])?.level, .ok, "calme")
// signature, dmg
eq(Replace.parseTeam("Identifier=x\nTeamIdentifier=EQHXZ8M8AV\n"), "EQHXZ8M8AV", "team"); eq(Replace.parseTeam("TeamIdentifier=not set"), nil, "sans team")
eq(Replace.mountPoint("Licence...\n<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>system-entities</key><array><dict><key>dev-entry</key><string>/dev/disk4</string></dict><dict><key>mount-point</key><string>/tmp/a b</string></dict></array></dict></plist>"), "/tmp/a b", "montage")
// santé
eq(Health.battery([:], ["sppower_battery_cycle_count": 212, "sppower_battery_health": "Good", "sppower_battery_health_maximum_capacity": "91%"]).level, .ok, "batterie")
eq(Health.battery(["AppleRawMaxCapacity": 3500, "DesignCapacity": 5000, "CycleCount": 1100], nil).level, .warn, "batterie usée"); eq(Health.battery([:], nil).level, .unknown, "batterie muette")
eq(Health.storage(free: 8_000_000_000, total: 250_000_000_000).level, .bad, "disque plein"); eq(Health.storage(free: 90_000_000_000, total: 250_000_000_000).level, .ok, "disque ok")
eq(Health.memory(1, swap: "total = 2048.00M  used = 1536.00M  free").detail, "1,5 Go débordent sur le disque", "swap")
eq(Health.hogs([("launchd", 0), ("Google Chrome He", 150.2)])?.value, "Google Chrome He travaille fort", "cpu")
eq(Health.crashes(["Foo-2026-12-28-1.ips", "Foo-2026-12-27-1.ips", "Foo-2026-12-26-1.ips", "JetsamEvent-2026-12-26-1.ips"], 7).level, .warn, "plantages"); eq(Health.crashes([], 7).level, .ok, "aucun")
eq(Health.crashes(["panic-full-2026-12-28-1.panic"], 7).value, "Le Mac entier a planté", "panic")
eq(Health.onOff("FileVault is Off.", "FileVault is On", "FileVault is Off"), false, "fv"); eq(Health.onOff("", "a", "b"), nil, "muet")
eq(Health.backup(configured: false, latest: "", now: Date()).level, .warn, "tm"); eq(Health.backup(configured: true, latest: "", now: Date()).level, .unknown, "tm ?")
// App Store
eq(StoreProvider.item(known: [], unknown: ["A"], recent: true)?.id, nil, "déjà passé"); eq(StoreProvider.item(known: [], unknown: ["A"], recent: false)?.id, "store:tout", "contrôle"); eq(StoreProvider.item(known: ["B"], unknown: [], recent: true)?.available, "B", "connue")
// optimisation
let psOut = " 100000 /Applications/Foo.app/Contents/MacOS/Foo\n 300000 /Applications/Foo.app/Contents/Frameworks/H.app/Contents/MacOS/H\n 900000 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome\n 5 /usr/bin/x\n"
func ha(_ n: String, _ id: String, front: Bool = false, visible: Bool = false, recent: Bool = false) -> HostApp { HostApp(path: "/Applications/\(n).app", name: n, bundleID: id, front: front, visible: visible, recent: recent) }
let mu = Optimize.memory(psOut, [ha("Foo", "x.foo"), ha("Google Chrome", "com.google.Chrome")])
eq(mu.map { $0.mb }, [900, 400], "mémoire par appli"); eq(mu.map { $0.keep }, ["Navigateur", ""], "protégées")
eq(Optimize.memory(psOut, [ha("Foo", "x.foo", visible: true)])[0].keep, "Fenêtre visible", "visible"); eq(Optimize.memory(psOut, [ha("Foo", "x.foo", recent: true)])[0].keep, "Utilisée il y a peu", "récente")
var closed: [String] = []
_ = Optimize.freeMemory(mu, quit: { closed.append($0); return true }, stop: { false }, { _, _ in }); eq(closed, ["/Applications/Foo.app"], "ne ferme que l'inutile")
eq(Optimize.cacheFolders(["com.apple.Safari", "com.foo.bar", "com.open.app", "com.open.app.helper", "Homebrew", "a.b"], open: ["com.open.app"]), ["com.foo.bar"], "caches")
let td = NSTemporaryDirectory() + "maj3-" + UUID().uuidString, tfm = FileManager.default
try tfm.createDirectory(atPath: td, withIntermediateDirectories: true)
for (n, age) in [("vieux.dmg", 40.0), ("neuf.dmg", 2), ("vieux.pdf", 40)] { tfm.createFile(atPath: td + "/" + n, contents: Data(count: 2_000_000)); try tfm.setAttributes([.modificationDate: Date().addingTimeInterval(-age * 86400)], ofItemAtPath: td + "/" + n) }
eq(Optimize.installers([td]).map { ($0.path as NSString).lastPathComponent }, ["vieux.dmg"], "installateurs")
for (n, e) in [("com.x.mort.plist", "/nulle/part"), ("com.x.vivant.plist", "/bin/sh"), ("com.x.relatif.plist", "sh")] { try PropertyListSerialization.data(fromPropertyList: ["ProgramArguments": [e, "-c"]], format: .xml, options: 0).write(to: URL(fileURLWithPath: td + "/" + n)) }
eq(Optimize.orphans(td).map { ($0 as NSString).lastPathComponent }, ["com.x.mort.plist"], "restes")
eq(Optimize.lowPower("Battery Power:\n lowpowermode         1\nAC Power:\n lowpowermode         0"), true, "éco"); eq(Optimize.lowPower("Battery Power:\n lowpowermode         0\nAC Power:\n lowpowermode         1"), false, "éco secteur")
do {
    let e = Engine(); let sem = DispatchSemaphore(value: 0); var q: [String] = []
    e.finished = { _, _, _ in sem.signal() }; e.hostApps = { [ha("Foo", "x.foo")] }; e.quit = { q.append($0); return true }
    e.optimize(only: "memory"); sem.wait(); eq(e.phase, .idle, "retour"); eq(e.optimized.isEmpty, false, "bilan"); eq(e.options.count, 7, "options")
}
// shell
let r = try Shell.run("/bin/sh", ["-c", "printf 'a\\rb\\nc\\n'; exit 3"]); eq(r.code, 3, "code")
var lines: [String] = []; _ = try Shell.run("/bin/sh", ["-c", "printf 'a\\rb\\nc\\n'"]) { lines.append($0) }; eq(lines, ["a", "b", "c"], "lignes")
do { _ = try Shell.run("/bin/sleep", ["9"], timeout: 1); eq(true, false, "délai") } catch { n += 1 }
eq(Shell.quote("a'b"), "'a'\\''b'", "quote")
// nouvelle version de MAJ 3 Clics
let refs = Data("001e# service=git-upload-pack\n0000015f aa HEAD\0multi_ack\n003e bb refs/tags/v9.9.9\n003e cc refs/tags/mac-v1.4.0\n003e dd refs/tags/mac-v1.10.0\n003e dd refs/tags/mac-v1.10.0^{}\n003e ee refs/tags/mac-v1.9.2\n0000".utf8)
let sum = String(repeating: "a", count: 64) + "  MAJ-3-Clics-Mac.zip\n"
eq(SelfUpdate.versions(refs), ["1.10.0", "1.9.2", "1.4.0"], "versions Mac seulement")
eq(try SelfUpdate.newer(than: "1.4.0", tags: { refs }, sums: { _ in Data(sum.utf8) }), "1.10.0", "plus récente"); eq(try SelfUpdate.newer(than: "1.10.0", tags: { refs }, sums: { _ in Data(sum.utf8) }), nil, "déjà à jour")
eq(try SelfUpdate.newer(than: "1.4.0", tags: { refs }, sums: { if $0 == "1.10.0" { throw Web.Status(code: 404) }; return Data(sum.utf8) }), "1.9.2", "version retirée ignorée")
do { _ = try SelfUpdate.newer(than: "1.4.0", tags: { refs }, sums: { _ in throw Web.Status(code: 500) }); eq(true, false, "panne visible") } catch { n += 1 }
eq(SelfUpdate.hash("bb  autre.zip\n" + sum), String(repeating: "a", count: 64), "empreinte"); eq(SelfUpdate.hash("abc  MAJ-3-Clics-Mac.zip"), nil, "empreinte tronquée"); eq(SelfUpdate.file("1.4.0", "x").absoluteString, "https://github.com/BinaryRulez/MAJ-3-Clics/releases/download/mac-v1.4.0/x", "adresse")
do {
    // Remplacement réel, avec de fausses applis dans un dossier à part.
    let box = URL(fileURLWithPath: td).appendingPathComponent("échange"), dest = box.appendingPathComponent("Applications/MAJ 3 Clics.app"), bin = box.appendingPathComponent("corbeille.app")
    func fake(_ at: URL, _ v: String) throws {
        try tfm.createDirectory(at: at.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try tfm.copyItem(atPath: "/usr/bin/true", toPath: at.path + "/Contents/MacOS/x")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "fr.maj3clics.mac", "CFBundleExecutable": "x", "CFBundleShortVersionString": v, "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: at.appendingPathComponent("Contents/Info.plist"))
        eq(try Shell.run("/usr/bin/codesign", ["--force", "--sign", "-", at.path]).code, 0, "signature d'essai")
    }
    let new = box.appendingPathComponent("neuf/MAJ 3 Clics.app"), zip = box.appendingPathComponent("a.zip")
    try fake(dest, "1.3.0"); try fake(new, "1.4.0")
    eq(try Shell.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, zip.path]).code, 0, "archive d'essai")
    let h = try Replace.sha256(zip); eq(h.count, 64, "sha256")
    var k = 0
    func go(_ want: String, _ v: String, _ trash: @escaping (URL) throws -> URL?) -> String {
        k += 1; let t = box.appendingPathComponent("t\(k)")
        do { try tfm.createDirectory(at: t, withIntermediateDirectories: true); try SelfUpdate.replace(dest, with: zip, sha256: want, version: v, in: t, trash: trash); return "" } catch { return error.localizedDescription }
    }
    func version() -> String? { InstalledApp.read(dest.path)?.version }
    let toBin: (URL) throws -> URL? = { try tfm.moveItem(at: $0, to: bin); return bin }
    eq(go("0", "1.4.0", toBin), "Empreinte différente, fichier refusé.", "mauvaise empreinte"); eq(go(h, "1.5.0", toBin), "Le fichier téléchargé n'est pas la version attendue.", "mauvaise version")
    eq(go(h, "1.4.0") { _ in throw Fail("non") }, Replace.permission, "corbeille refusée"); eq(version(), "1.3.0", "ancienne intacte")
    // Une autre appli prend la place au mauvais moment : l'échange échoue, rien n'est perdu.
    eq(go(h, "1.4.0") { let o = try toBin($0); try tfm.createDirectory(at: $0, withIntermediateDirectories: true); return o }, "Remplacement impossible, l'ancienne version est remise.", "échange impossible")
    try tfm.removeItem(at: dest); try tfm.moveItem(at: bin, to: dest)
    eq(go(h, "1.4.0", toBin), "", "échange"); eq(version(), "1.4.0", "nouvelle en place"); eq(InstalledApp.read(bin.path)?.version, "1.3.0", "ancienne gardée")
    eq(try tfm.contentsOfDirectory(atPath: dest.deletingLastPathComponent().path), ["MAJ 3 Clics.app"], "rien ne traîne")
}
do {
    // Les deux façons de comprimer une image disque dont le début ressemble à une archive.
    let box = URL(fileURLWithPath: td).appendingPathComponent("images"), app = box.appendingPathComponent("src/Essai.app/Contents")
    try tfm.createDirectory(at: app, withIntermediateDirectories: true)
    try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "x.essai", "CFBundleShortVersionString": "1.0"], format: .xml, options: 0).write(to: app.appendingPathComponent("Info.plist"))
    try tfm.copyItem(atPath: "/bin/bash", toPath: app.path + "/contenu")
    for f in ["ULMO", "UDBZ"] {
        let img = box.appendingPathComponent(f + ".dmg")
        eq(try Shell.run("/usr/bin/hdiutil", ["create", "-quiet", "-srcfolder", box.path + "/src", "-format", f, img.path], timeout: 120).code, 0, "image d'essai " + f)
        eq(Replace.kind(img), .dmg, "image " + f)
        var m = ""
        let root = try Replace.unpack(img, into: box.appendingPathComponent(f)) { m = $0 }
        eq(Replace.find(root, "x.essai", 3)?.version, "1.0", "appli dans l'image " + f)
        _ = try Shell.run("/usr/bin/hdiutil", ["detach", m, "-force"], timeout: 60)
    }
    let tar = box.appendingPathComponent("a.tar.xz"); _ = try Shell.run("/usr/bin/tar", ["-cJf", tar.path, "-C", box.path + "/src", "."]); eq(Replace.kind(tar), .tar, "archive xz")
    let junk = box.appendingPathComponent("junk"); try Data("<html>".utf8).write(to: junk)
    do { _ = try Replace.unpack(junk, into: box.appendingPathComponent("j")) { _ in }; eq(true, false, "fichier illisible") } catch { eq(error.localizedDescription, Replace.unreadable, "message clair") }
}
// moteur complet, fournisseurs fictifs
final class Fake: Provider {
    let key: String, name: String, f: (UpdateItem) throws -> Outcome; let t: [String]
    init(_ k: String, _ t: [String], _ f: @escaping (UpdateItem) throws -> Outcome) { key = k; name = k; self.t = t; self.f = f }
    func scan(_ c: ScanContext) throws -> [UpdateItem] {
        if key == "ko" { throw Fail("panne") }
        return t.map { let i = UpdateItem(source: key, group: key, title: $0, current: "1", available: "2", key: $0); if $0 == "Ouverte" { i.appPath = "/A/Ouverte.app" }; if $0 == "Majeure" { i.selected = false }; return i }
    }
    func install(_ i: UpdateItem, _ p: @escaping Progress) throws -> Outcome { p("x", 50); return try f(i) }
}
for close in [false, true] {
    let e = Engine(); let sem = DispatchSemaphore(value: 0); var events: [String] = []
    e.makeProviders = { _ in [Fake("store", ["S"]) { _ in Outcome(state: .user, message: "") }, Fake("ko", []) { _ in throw Fail("") },
                              Fake("a", ["Bonne", "Mauvaise", "Ouverte", "Majeure"]) { if $0.title == "Mauvaise" { _ = try Shell.run("/bin/sh", ["-c", "echo raison du programme >&2; exit 3", NSHomeDirectory()]); throw Fail("cassé") }; return Outcome(state: .done, message: "ok") }] }
    e.openApps = { ["/A/Ouverte.app"] }; e.quit = { events.append("quit " + $0); return true }; e.reopen = { events.append("open " + $0) }
    e.finished = { t, _, _ in events.append(t); sem.signal() }
    e.scan(); sem.wait(); eq(e.phase, .ready, "phase"); eq(e.items.count, 5, "éléments"); eq(e.jobs.first { $0.id == "ko" }?.state, .failed, "source en panne visible")
    let usual = e.items.filter { $0.selected }.map { $0.title }
    e.selectAll(false); eq(e.items.filter { $0.selected }.count, 0, "tout désélectionner")
    e.selectAll(true); eq(e.items.filter { $0.selected }.count, 5, "tout sélectionner")
    for i in e.items { e.select(i.id, usual.contains(i.title)) }
    e.install(closeApps: close); sem.wait()
    e.selectAll(true); eq(e.items.first { $0.title == "Majeure" }?.selected, true, "reste à faire"); eq(e.items.first { $0.title == "Bonne" }?.state, .done, "déjà fait")
    let st = Dictionary(uniqueKeysWithValues: e.items.map { ($0.title, $0.state) })
    eq(st, ["S": .user, "Bonne": .done, "Mauvaise": .failed, "Ouverte": close ? .done : .skipped, "Majeure": .waiting], "résultats")
    let r = e.items.first { $0.title == "Mauvaise" }?.report ?? ""
    eq(["cassé", "Mauvaise", "macOS ", "Étape : x", "Code 3 : /bin/sh", "raison du programme"].filter { !r.contains($0) }, [], "détail de l'échec")
    eq(e.items.first { $0.title == "Bonne" }?.report, "", "pas de détail sans échec"); eq(r.contains(NSHomeDirectory()), false, "sans le nom du compte")
    eq(e.jobs.last?.title, "S", "fenêtres Apple en dernier"); eq(events.contains("quit /A/Ouverte.app"), close, "fermeture"); eq(events.contains("open /A/Ouverte.app"), close, "réouverture")
    eq(JSONSerialization.isValidJSONObject(e.snapshot()), true, "json")
}
// En plus, sans bloquer : un vrai téléchargement donné en argument, avec l'identifiant de l'appli attendue.
// « remplacer <adresse> <appli> » : la vraie mise à jour, du téléchargement au remplacement.
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "remplacer", let u = URL(string: CommandLine.arguments[2]), let a = InstalledApp.read(CommandLine.arguments[3]) {
    Log.record()
    let r = Result { try Replace.install(.init(url: u, sha256: nil, edSignature: nil), over: a, stop: { false }) { _, _ in } }
    print(Log.recorded().joined(separator: "\n")); print("REMPLACEMENT \(a.name) \(a.version) : \(r)")
    if case .failure = r { exit(1) }; exit(0)
}
if CommandLine.arguments.count == 3 {
    let f = URL(fileURLWithPath: CommandLine.arguments[1]), d = [UInt8]((try? FileHandle(forReadingFrom: f).readData(ofLength: 6)) ?? Data())
    var m = ""
    let r = Result { try Replace.unpack(f, into: URL(fileURLWithPath: td).appendingPathComponent("vrai")) { m = $0 } }
    print("VRAI FICHIER : début \(d.map { String(format: "%02x", $0) }.joined()), \(Replace.kind(f)), \((try? r.get()).flatMap { Replace.find($0, CommandLine.arguments[2], 3) }.map { $0.name + " " + $0.version } ?? "appli non trouvée : \(r)")")
    if !m.isEmpty { _ = try? Shell.run("/usr/bin/hdiutil", ["detach", m, "-force"], timeout: 60) }
}
print("\(n - bad)/\(n) contrôles réussis"); exit(bad == 0 ? 0 : 1)
