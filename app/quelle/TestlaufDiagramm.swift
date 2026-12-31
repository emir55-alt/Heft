// HEFT_TEST=diagramm: Mermaid-Block -> SVG im Cache -> Seite setzt das Diagramm; Syntaxfehler bleibt Code.
import AppKit

enum TestlaufDiagramm {
    static func versuche(_ app: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "diagramm" else { return false }
        var ok = true
        let fm = FileManager.default
        func pruefe(_ n: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + n); fflush(stdout); if !b { ok = false } }
        let gut = "graph TD\n  A[Start] --> B{Ja oder Nein}\n  B -->|Ja| C[Fertig]\n  B -->|Nein| D[Nochmal]\n"
        let schlecht = "graph TD\n  A --> --> ((\n"
        pruefe("Hash wie im Kern", Diagramm.hash("graph TD\n  A-->B") == "a3077463f524fd56")
        pruefe("Block gefunden", Diagramm.bloecke("x\n\n```mermaid\n\(gut)```\n\n```swift\nlet a = 1\n```\n") == [String(gut.dropLast())])
        pruefe("Skript im Bündel", Bundle.main.url(forResource: "mermaid.min", withExtension: "js") != nil)
        try? fm.removeItem(at: Diagramm.ordner)
        let text = "# Diagramm\n\nVorher.\n\n```mermaid\n\(gut)```\n\nNachher.\n\n```mermaid\n\(schlecht)```\n"
        pruefe("fehlt zunächst", Diagramm.fehlend(text).count == 2)
        await Diagramm.sorge(text)
        let svg = (try? String(contentsOf: Diagramm.datei(gut), encoding: .utf8)) ?? ""
        pruefe("SVG liegt im Cache", svg.contains("<svg") && svg.contains("Start") && svg.contains("Fertig"))
        pruefe("kein foreignObject", !svg.contains("foreignObject"))
        pruefe("Syntaxfehler: kein SVG", !fm.fileExists(atPath: Diagramm.datei(schlecht).path))
        pruefe("Syntaxfehler wird nicht neu versucht", Diagramm.fehlend(text).isEmpty)
        // Seite mit Diagramm rendern
        let md = Tresor.wurzel.appendingPathComponent("Diagramm.md")
        try? text.write(to: md, atomically: true, encoding: .utf8)
        let out = fm.temporaryDirectory.appendingPathComponent("heft-diagramm-\(getpid())")
        let r = Kern.rufe(["seiten", md.path, out.path])
        pruefe("Seite setzt ohne Fehler", (r["ok"] as? Bool) == true)
        let png = ((r["dateien"] as? [String]) ?? []).first
        pruefe("Bild der Seite da", png != nil)
        if let p = png, let dir = ProcessInfo.processInfo.environment["HEFT_OUT"] {
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? fm.removeItem(atPath: dir + "/diagramm.png"); try? fm.copyItem(atPath: p, toPath: dir + "/diagramm.png")
        }
        try? fm.removeItem(at: out)
        // Mindmap: Aussehen fest an den Elementen, Mitteltext zentriert; Bild aus einer früheren Fassung wird ersetzt
        let karte = "mindmap\n  root((Mitte))\n    Ast\n    Zweig", alt = Diagramm.datei(karte)
        let mm = await Diagramm.rendere(karte) ?? ""
        pruefe("Mindmap ohne CSS, Farben am Element", mm.contains("Mitte") && !mm.contains("<style") && mm.contains("fill=\"rgb("))
        pruefe("Mindmap: Mitteltext zentriert", mm.range(of: "text-anchor=\"middle\"[^>]*>(<tspan[^>]*>)*Mitte", options: .regularExpression) != nil)
        try? "<svg xmlns=\"http://www.w3.org/2000/svg\"><style>x{}</style></svg>".write(to: alt, atomically: true, encoding: .utf8)
        let neueres = fm.fileExists(atPath: Diagramm.datei(gut).path)
        Diagramm.sichte(neu: true)
        pruefe("altes Bild mit CSS weg, neues bleibt", neueres && !fm.fileExists(atPath: alt.path) && fm.fileExists(atPath: Diagramm.datei(gut).path))
        // Über die App: Seite öffnen -> Vorschau rendert das Diagramm von allein in den Cache
        let neu = "```mermaid\nsequenceDiagram\n  A->>B: Hallo\n```\n"
        try? fm.removeItem(at: Diagramm.ordner)
        try? ("# Zwei\n\n" + neu).write(to: Tresor.wurzel.appendingPathComponent("Zwei.md"), atomically: true, encoding: .utf8)
        app.heft.neuLesen(); app.heft.oeffne(Tresor.wurzel.appendingPathComponent("Zwei.md")); app.heft.modus = .seiten
        for _ in 0..<80 where !fm.fileExists(atPath: Diagramm.datei("sequenceDiagram\n  A->>B: Hallo").path) { try? await Task.sleep(for: .milliseconds(250)) }
        pruefe("Vorschau legt Diagramm selbst an", fm.fileExists(atPath: Diagramm.datei("sequenceDiagram\n  A->>B: Hallo").path))
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
