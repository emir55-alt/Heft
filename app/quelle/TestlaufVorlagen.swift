// HEFT_TEST=vorlagen: Vorlagen im /-Menü und in der Palette, Platzhalter, Tagesnotiz. Nur mit Wegwerf-Tresor.
import AppKit

enum TestlaufVorlagen {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "vorlagen" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); fflush(stdout); if !b { ok = false } }
        let m = a.heft, t = Testlauf(a), fm = FileManager.default, w = Tresor.wurzel
        await t.warte(0.8)
        let vo = w.appendingPathComponent("Vorlagen")
        try? fm.createDirectory(at: vo, withIntermediateDirectories: true)
        try? "## {{titel}}\nAm {{datum}} um {{zeit}}\n- [ ] Punkt\n".write(to: vo.appendingPathComponent("Besprechung.md"), atomically: true, encoding: .utf8)
        try? "# {{datum}}\n\n## Heute\n".write(to: vo.appendingPathComponent("Tagesnotiz.md"), atomically: true, encoding: .utf8)
        try? "x".write(to: vo.appendingPathComponent("ignoriert.txt"), atomically: true, encoding: .utf8)
        m.neuLesen()

        pruefe("liste: zwei Vorlagen, .txt ignoriert", Vorlagen.liste().map(\.name) == ["Besprechung", "Tagesnotiz"])
        let d = Date(timeIntervalSince1970: 1_800_000_000)   // fester Zeitpunkt
        let tag = Vorlagen.formatiere(d, "yyyy-MM-dd"), zeit = Vorlagen.formatiere(d, "HH:mm")
        pruefe("Platzhalter", Vorlagen.fuelle("{{titel}}|{{datum}}|{{zeit}}|{{unbekannt}}", titel: "T", datum: d) == "T|\(tag)|\(zeit)|{{unbekannt}}")

        // Slash-Menü
        guard let k = t.suche(m.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Seite"); exit(1) }
        m.waehle(k); await t.warte(0.5)
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("\n\n/", replacementRange: tv.selectedRange())
        pruefe("Menü zeigt Vorlagen zusätzlich zu den Blöcken", Slash.offen && Slash.treffer.count == Slash.eintraege.count + 2)
        tv.insertText("besp", replacementRange: tv.selectedRange())
        pruefe("Filter \"besp\" -> Vorlage: Besprechung", Slash.treffer.map(\.name) == ["Vorlage: Besprechung"])
        _ = Slash.taste(36)
        let heute = Vorlagen.formatiere(Date(), "yyyy-MM-dd")
        pruefe("Einfügen: Titel und Datum ersetzt, keine Platzhalter", tv.string.contains("## Beispielseite\nAm \(heute) um ") && !tv.string.contains("{{"))
        pruefe("Menü zu", !Slash.offen)

        // Palette
        Suche.fenster = a.fenster   // steht sonst erst beim Öffnen fest
        let pal = Palette.befehle(m).map(\.name)
        pruefe("Palette: Vorlage: Besprechung", pal.contains("Vorlage: Besprechung"))
        pruefe("Palette: Tagesnotiz-Menüpunkt", pal.contains(T("Tagesnotiz", "Daily Note")))

        // Tagesnotiz
        let u = Vorlagen.tagesnotiz(m, datum: d)
        let erwartet = w.appendingPathComponent(Vorlagen.tagesOrdner).appendingPathComponent(tag + ".md")
        pruefe("Tagesnotiz: Pfad Ordner/JJJJ-MM-TT.md", u == erwartet && fm.fileExists(atPath: erwartet.path))
        pruefe("Tagesnotiz: aus Vorlage", (try? String(contentsOf: erwartet, encoding: .utf8)) == "# \(tag)\n\n## Heute\n")
        pruefe("Tagesnotiz: Seite offen", m.seite == erwartet)
        try? "# \(tag)\neigener Text\n".write(to: erwartet, atomically: true, encoding: .utf8)
        Vorlagen.tagesnotiz(m, datum: d)
        pruefe("Tagesnotiz: zweiter Aufruf überschreibt nichts", (try? String(contentsOf: erwartet, encoding: .utf8))?.contains("eigener Text") == true)
        try? fm.removeItem(at: vo.appendingPathComponent("Tagesnotiz.md"))
        let d2 = d.addingTimeInterval(86400 * 2), tag2 = Vorlagen.formatiere(d2, "yyyy-MM-dd")
        Vorlagen.tagesnotiz(m, datum: d2)
        pruefe("Tagesnotiz ohne Vorlage: nur Überschrift", (try? String(contentsOf: w.appendingPathComponent(Vorlagen.tagesOrdner).appendingPathComponent(tag2 + ".md"), encoding: .utf8)) == "# \(tag2)\n")

        // Templates/ (englisch)
        try? fm.removeItem(at: vo)
        let te = w.appendingPathComponent("Templates"); try? fm.createDirectory(at: te, withIntermediateDirectories: true)
        try? "Hi".write(to: te.appendingPathComponent("Kurz.md"), atomically: true, encoding: .utf8)
        pruefe("Templates/ wird auch erkannt", Vorlagen.liste().map(\.name) == ["Kurz"])
        try? fm.removeItem(at: te)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
