// HEFT_TEST=website: Ablage > Als Website exportieren… mit Wegwerf-Ziel (Ordnerwahl ersetzt). Nur mit Wegwerf-Tresor.
import AppKit

enum TestlaufWebsite {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "website" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); fflush(stdout); if !b { ok = false } }
        let m = a.heft, t = Testlauf(a), fm = FileManager.default, w = Tresor.wurzel
        await t.warte(0.8)
        try? fm.createDirectory(at: w.appendingPathComponent("Web"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: w.appendingPathComponent("Vorlagen"), withIntermediateDirectories: true)
        try? "# Netz\n\nZu [[Beispielseite]] und $x^2$.\n\n```mermaid\ngraph TD\n  A-->B\n```\n".write(to: w.appendingPathComponent("Web/Netz.md"), atomically: true, encoding: .utf8)
        try? "# Win\r\n\r\n```mermaid\r\ngraph TD\r\n  C-->D\r\n```\r\n\r\n[Anhang](../fehlt/zu.txt)\r\n".write(to: w.appendingPathComponent("Web/Win.md"), atomically: true, encoding: .utf8)
        try? "# Nur Vorlage\n".write(to: w.appendingPathComponent("Vorlagen/V.md"), atomically: true, encoding: .utf8)
        m.neuLesen(); await t.warte(0.5)
        let ziel = fm.temporaryDirectory.appendingPathComponent("heft-web-\(getpid())")
        defer { try? fm.removeItem(at: ziel) }
        Website.waehle = { ziel }
        await Website.exportiere(m)
        func lies(_ p: String) -> String { (try? String(contentsOf: ziel.appendingPathComponent(p), encoding: .utf8)) ?? "" }
        pruefe("Meldung", m.meldung?.contains("exportiert") == true || m.meldung?.contains("exported") == true)
        let n = lies("Web/Netz.html")
        pruefe("Seite mit relativem Link zur anderen Seite", n.contains("href=\"../Deutsch/Beispielseite.html\"") && n.contains("href=\"../stil.css\""))
        pruefe("Mermaid als SVG eingebettet", n.contains("<figure class=\"diagramm\"><svg"))
        pruefe("Mermaid auch bei Windows-Zeilenenden", lies("Web/Win.html").contains("<figure class=\"diagramm\"><svg"))
        let gross = "graph TD\n" + (0..<1800).map { "  Knoten\($0)[Beschriftung Nummer \($0)] --> K\($0)" }.joined(separator: "\n")
        let grossesBild = await Diagramm.rendere(gross)
        pruefe("Zu großes Diagramm: kein Fehlerbild", gross.count > 50000 && grossesBild == nil)
        pruefe("Formel als Text", n.contains("<code class=\"math\">x^2</code>"))
        let i = lies("index.html")
        pruefe("index.html listet Seiten, nicht die Vorlage", i.contains("Web/Netz.html") && i.contains("Deutsch/Beispielseite.html") && !i.contains("Nur Vorlage"))
        pruefe("keine Skripte, keine fremden Adressen", !n.contains("<script") && !i.contains("http"))
        pruefe("stil.css da", fm.fileExists(atPath: ziel.appendingPathComponent("stil.css").path))
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
