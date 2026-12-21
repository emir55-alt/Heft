// HEFT_TEST=bloecke: Syntax, Callout/Ausklappen, Trennlinie, Blockverschieben, Rückverweise, Slash, PDF. Bild bloecke.png.
import AppKit

enum TestlaufBloecke {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "bloecke" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let t = Testlauf(a), m = a.heft, fm = FileManager.default, w = Tresor.wurzel
        let seite = "# Blöcke\n\nErster Absatz.\n\n> [!hinweis] Merke\n> Inhalt hier.\n\n> [!info]- Zu\n> Versteckt hier.\n\n---\n\n```python\ndef f(x):\n    # kommentar\n    return \"s\" + 42\n```\n\nLetzter Absatz.\n"
        try? seite.write(to: w.appendingPathComponent("Blocks.md"), atomically: true, encoding: .utf8)
        try? "# Ziel\n\nText.\n".write(to: w.appendingPathComponent("Ziel.md"), atomically: true, encoding: .utf8)
        try? "# Quelle\n\nSiehe [[Ziel]].\n".write(to: w.appendingPathComponent("Quelle.md"), atomically: true, encoding: .utf8)
        m.neuLesen(); await t.warte(0.6)
        guard let k = t.suche(m.baum, "Blocks") else { print("FEHLER keine Seite"); exit(1) }
        m.waehle(k); await t.warte(0.6)
        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }
        tv.window?.makeFirstResponder(tv)
        let s = tv.string as NSString, ts = tv.textStorage!
        func font(_ wort: String) -> NSFont? { ts.attribute(.font, at: s.range(of: wort).location, effectiveRange: nil) as? NSFont }
        func farbe(_ wort: String) -> NSColor? { ts.attribute(.foregroundColor, at: s.range(of: wort).location, effectiveRange: nil) as? NSColor }
        tv.setSelectedRange(NSRange(location: 0, length: 0)); await t.warte(0.2)
        pruefe("Schlüsselwort fett", font("def")?.fontDescriptor.symbolicTraits.contains(.bold) == true)
        pruefe("Kommentar gedämpft", farbe("kommentar") == Farbe.nt(0.4))
        pruefe("String gedämpft", farbe("\"s\"") == Farbe.nt(0.6))
        pruefe("Zahl normal", font("42")?.fontDescriptor.symbolicTraits.contains(.bold) == false)
        pruefe("zwei Callouts erkannt, einer ausklappbar", tv.gestaltung.hinweise.count == 2 && tv.gestaltung.hinweise[1].toggle && !tv.gestaltung.hinweise[1].offen && tv.gestaltung.hinweise[0].typ == "hinweis")
        pruefe("Trennlinie erkannt", tv.gestaltung.linien.count == 1)
        pruefe("zugeklappter Inhalt versteckt", (font("Versteckt")?.pointSize ?? 99) < 1 || ((ts.attribute(.paragraphStyle, at: s.range(of: "Versteckt").location, effectiveRange: nil) as? NSParagraphStyle)?.maximumLineHeight ?? 99) < 1)

        // Ausklappen
        tv.klappe(tv.gestaltung.hinweise[1]); await t.warte(1.6)
        pruefe("Datei: [!info]+", tv.string.contains("[!info]+ Zu"))
        let p = ts.attribute(.paragraphStyle, at: (tv.string as NSString).range(of: "Versteckt").location, effectiveRange: nil) as? NSParagraphStyle
        pruefe("aufgeklappt sichtbar", (font("Versteckt")?.pointSize ?? 0) > 1 && (p?.maximumLineHeight ?? 0) != 0.01)
        tv.klappe(tv.gestaltung.hinweise[1]); await t.warte(1.6)
        pruefe("Datei: wieder [!info]-", tv.string.contains("[!info]- Zu"))
        let p2 = ts.attribute(.paragraphStyle, at: (tv.string as NSString).range(of: "Versteckt").location, effectiveRange: nil) as? NSParagraphStyle
        pruefe("zugeklappt wieder versteckt", (p2?.maximumLineHeight ?? 99) < 1)

        // Blöcke verschieben
        let vor = tv.string
        let bl = tv.bloecke()
        pruefe("Blöcke zerlegt (Titel, Absatz, 2 Callouts, Linie, Code, Absatz)", bl.count >= 7)
        let letzte = (tv.string as NSString).range(of: "Letzter Absatz.")
        tv.setSelectedRange(NSRange(location: letzte.location + 3, length: 0))
        tv.moveParagraphBackwardAndModifySelection(nil); await t.warte(0.3)
        let ordnung = tv.string.range(of: "Letzter Absatz.")!.lowerBound < tv.string.range(of: "```python")!.lowerBound
        pruefe("Option+Shift+Hoch: Absatz vor Code-Block", ordnung && tv.string != vor)
        tv.undoManager?.undo(); await t.warte(0.3)
        pruefe("Undo stellt her", tv.string == vor)
        let erster = (tv.string as NSString).range(of: "Erster Absatz.")
        tv.setSelectedRange(NSRange(location: erster.location + 2, length: 0))
        tv.moveParagraphForwardAndModifySelection(nil); await t.warte(0.3)
        pruefe("Option+Shift+Runter: Absatz hinter Callout", tv.string.range(of: "Erster Absatz.")!.lowerBound > tv.string.range(of: "Inhalt hier.")!.lowerBound)
        tv.undoManager?.undo(); await t.warte(0.3)
        pruefe("Undo stellt wieder her", tv.string == vor)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).range(of: "def f").location, length: 0))
        tv.moveParagraphBackwardAndModifySelection(nil); await t.warte(0.3)
        pruefe("Code-Block wandert als Ganzes", tv.string != vor && tv.string.range(of: "```python\ndef f(x):\n    # kommentar\n    return \"s\" + 42\n```") != nil)
        tv.undoManager?.undo(); await t.warte(0.3)
        pruefe("Undo Code-Block", tv.string == vor)

        // Slash
        let n = Slash.eintraege.map(\.name)
        pruefe("Slash-Einträge", ["Code-Block", "Hinweis", "Ausklapp-Block", "Trennlinie"].allSatisfy(n.contains))
        pruefe("Slash-Suche englisch", Slash.eintraege.contains { $0.name == "Trennlinie" && $0.suche.contains("divider") })

        // PDF
        let pdf = t.out.appendingPathComponent("bloecke.pdf")
        let r = Kern.rufe(["pdf", w.appendingPathComponent("Blocks.md").path, pdf.path])
        pruefe("Kern rendert PDF", (r["ok"] as? Bool) == true && fm.fileExists(atPath: pdf.path))
        try? fm.removeItem(at: pdf)

        tv.setSelectedRange(NSRange(location: 0, length: 0)); await t.warte(1.2); t.bild("bloecke.png")

        // Rückverweise
        if let z = t.suche(m.baum, "Ziel") { m.waehle(z) }
        await t.warte(1.0)
        let tz = t.findeText(a.fenster.contentView!)
        let ein = tz?.bz.rueck?.eintraege.map(\.name) ?? []
        pruefe("Wird verlinkt von: Quelle", ein == ["Quelle"] && tz?.bz.rueck?.isHidden == false)
        if let k2 = t.suche(m.baum, "Blocks") { m.waehle(k2) }
        await t.warte(0.8)
        pruefe("Seite ohne Verweise: Liste leer", t.findeText(a.fenster.contentView!)?.bz.rueck?.isHidden == true)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
