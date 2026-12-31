// Der Tresor ist ein normaler Ordner. Hier: anlegen, einlesen, auf Änderungen im Finder hören.
import Foundation
import CoreServices

nonisolated struct Knoten: Identifiable, Hashable, Sendable {
    let url: URL
    let ordner: Bool
    var kinder: [Knoten]
    /// Skript oder andere Textdatei: nur lesen, kein Verweisziel.
    let code: Bool
    let name: String   // code und name einmal beim Einlesen: aus der URL kostet jeder Zugriff, Sortieren und Seitenleiste fragen tausendfach
    var id: String { url.path }
    var seiten: Int { ordner ? kinder.reduce(0) { $0 + $1.seiten } : code ? 0 : 1 }

    init(url: URL, ordner: Bool, kinder: [Knoten] = []) {
        self.url = url; self.ordner = ordner; self.kinder = kinder
        code = !ordner && url.pathExtension.lowercased() != "md"
        name = ordner || code ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
    }
}

nonisolated enum Tresor {
    static var wurzel: URL {
        if let e = ProcessInfo.processInfo.environment["HEFT_ROOT"] { return URL(fileURLWithPath: e) }
        if ProcessInfo.processInfo.environment["HEFT_TEST"] != nil { return testWurzel }
        // Ordner wechseln: defaults write local.heft.app wurzel <pfad>  (zurück: defaults delete local.heft.app wurzel)
        if let w = UserDefaults.standard.string(forKey: "wurzel") { return URL(fileURLWithPath: (w as NSString).expandingTildeInPath) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Heft")
    }
    // Tests schreiben in die Seite: ohne HEFT_ROOT nie ~/Heft, sondern ein frischer Wegwerf-Ordner.
    static let testWurzel = FileManager.default.temporaryDirectory.appendingPathComponent("heft-test-\(UUID().uuidString)")

    /// Tresor wechseln. Tests und Demo laufen über HEFT_ROOT: dort bleibt die Einstellung des Nutzers unberührt.
    static func setze(_ u: URL) {
        let e = ProcessInfo.processInfo.environment
        if e["HEFT_ROOT"] != nil || e["HEFT_TEST"] != nil { setenv("HEFT_ROOT", u.path, 1) } else { UserDefaults.standard.set(u.path, forKey: "wurzel") }
    }

    /// Legt den Tresor an und, nur wenn er leer ist, den Beispielordner: In einen fremden Ordner (Obsidian) gehört nichts von uns.
    static func anlegen() {
        let fm = FileManager.default
        try? fm.createDirectory(at: wurzel, withIntermediateDirectories: true)
        // Ein selbst angelegter Tresor darf leer bleiben; das Beispiel ist nur für den allerersten Start
        let gewaehlt = ProcessInfo.processInfo.environment["HEFT_ROOT"] == nil && UserDefaults.standard.string(forKey: "wurzel") != nil
        guard !gewaehlt, let inhalt = try? fm.contentsOfDirectory(atPath: wurzel.path), inhalt.allSatisfy({ $0 == ".DS_Store" }),
              let res = Bundle.main.resourceURL?.appendingPathComponent("beispiel") else { return }
        try? fm.copyItem(at: res, to: wurzel.appendingPathComponent("Deutsch"))
    }

    static func istOrdner(_ u: URL) -> Bool { var o: ObjCBool = false; return FileManager.default.fileExists(atPath: u.path, isDirectory: &o) && o.boolValue }
    /// Was als Seite aufgeht; alles andere zeigt die Code-Ansicht.
    static func istSeite(_ u: URL) -> Bool { ["md", "markdown"].contains(u.pathExtension.lowercased()) }

    enum Namensfehler { case leer, zeichen, vorhanden }
    /// Titel oder Ordnername: die eine Regel für Blatt, Umbenennen und neuen Ordner. `ausser` = die Datei, die umbenannt wird.
    static func pruefeName(_ n: String, endung: String = "", in ordner: URL, ausser: String? = nil) -> Namensfehler? {
        if n.isEmpty { return .leer }
        if n.contains(where: { "/:[]|".contains($0) }) || n.hasPrefix(".") { return .zeichen }   // [ ] | brechen [[Verweise]]
        let da = (try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []
        return da.contains { $0 != ausser && $0.caseInsensitiveCompare(n + endung) == .orderedSame } ? .vorhanden : nil
    }

    /// Bau- und Paketordner aus Projekten bleiben unsichtbar. Gleiche Liste in kern/src/tresor.rs.
    static let ausgelassen: Set<String> = ["node_modules", "bin", "obj", "dist", "build", "target", "__pycache__", "venv"]
    static let codeEndungen: Set<String> = ["py", "cs", "sql", "js", "ts", "tsx", "jsx", "java", "c", "h", "cpp", "kt", "sh", "html", "css", "json", "txt", "xml", "yml", "yaml", "r"]

    static func lies(_ ordner: URL = wurzel) -> [Knoten] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var out: [Knoten] = []
        for u in urls {
            let n = u.lastPathComponent
            let istOrdner = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if istOrdner {
                if ausgelassen.contains(n) { continue }
                let kinder = lies(u)
                // PDF/ und bilder/ legt Heft selbst an: nur zeigen, wenn Notizen oder Skripte drinliegen
                if (n == "PDF" || n == "bilder") && kinder.isEmpty { continue }
                out.append(Knoten(url: u, ordner: true, kinder: kinder))
            } else if u.pathExtension.lowercased() == "md" || codeEndungen.contains(u.pathExtension.lowercased()) {
                out.append(Knoten(url: u, ordner: false))
            }
        }
        return out.sorted { a, b in a.ordner != b.ordner ? a.ordner : a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }
}

/// FSEvents auf den ganzen Tresor. Der Rückruf kommt gebündelt (0,3 s) auf dem Hauptthread.
final class Beobachter {
    private var strom: FSEventStreamRef?
    private let aenderung: () -> Void

    init(_ pfad: URL, aenderung: @escaping () -> Void) {
        self.aenderung = aenderung
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<Beobachter>.fromOpaque(info).takeUnretainedValue().aenderung()
        }
        strom = FSEventStreamCreate(nil, cb, &ctx, [pfad.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        if let strom { FSEventStreamSetDispatchQueue(strom, .main); FSEventStreamStart(strom) }
    }

    deinit { if let strom { FSEventStreamStop(strom); FSEventStreamInvalidate(strom); FSEventStreamRelease(strom) } }
}
