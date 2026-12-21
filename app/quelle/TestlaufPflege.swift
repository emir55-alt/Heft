// HEFT_TEST=pflege: Umbenennen zieht Verweise nach, ⌘B/⌘I umschließen und lösen, Absatzabstand wird geprüft.
import AppKit

enum TestlaufPflege {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "pflege" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let t = Testlauf(a), m = a.heft, fm = FileManager.default, w = Tresor.wurzel
        try? fm.createDirectory(at: w.appendingPathComponent("Fach"), withIntermediateDirectories: true)
        try? "Ziel\n".write(to: w.appendingPathComponent("Fach/Alt.md"), atomically: true, encoding: .utf8)
        let quelle = w.appendingPathComponent("Fach/Quelle.md")
        try? "Siehe [[Alt]], [[Fach/Alt|hier]], [[Altbau]] und [[alt]].\n".write(to: quelle, atomically: true, encoding: .utf8)
        m.neuLesen(); await t.warte(0.4)
        if let k = t.suche(m.baum, "Alt") { m.waehle(k) }
        await t.warte(0.5)
        pruefe("Umbenennen", m.umbenennen("Neu") == "Neu")
        let q = (try? String(contentsOf: quelle, encoding: .utf8)) ?? ""
        pruefe("Verweise nachgezogen: \(q.trimmingCharacters(in: .newlines))", q == "Siehe [[Neu]], [[Fach/Neu|hier]], [[Altbau]] und [[Neu]].\n")
        pruefe("Meldung zählt 3", m.meldung?.hasPrefix("3 Verweise") == true)
        let namen = { ((try? FileManager.default.contentsOfDirectory(atPath: w.appendingPathComponent("Fach").path)) ?? []).sorted() }
        pruefe("Nur Schreibweise ändern: \(namen())", m.umbenennen("neu") == "neu" && namen().contains("neu.md"))
        pruefe("Und zurück", m.umbenennen("Neu") == "Neu" && namen().contains("Neu.md"))
        pruefe("Punkt am Anfang abgelehnt", m.umbenennen(".versteckt") == "Neu" && namen().contains("Neu.md"))

        // Tippen ohne offene Seite legt eine Seite an und sichert dorthin
        if let k = t.suche(m.baum, "Neu") { m.loeschen(k) }
        pruefe("keine Seite offen", m.seite == nil)
        m.textGeaendert("Hallo ohne Seite\n")
        let neu = m.seite
        pruefe("Seite angelegt: \(neu?.lastPathComponent ?? "-")", neu?.lastPathComponent.hasPrefix("Unbenannt") == true)
        m.textGeaendert("Hallo ohne Seite, mehr\n"); m.sichern()
        pruefe("Text gesichert", neu.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "Hallo ohne Seite, mehr\n")
        let vorher = m.seite
        m.blaettere(-1); let nach = m.seite; m.blaettere(1)
        await t.warte(0.3)
        Kopfzeile.zumText()
        if let tv = Suche.textansicht(a.fenster.contentView!) { pruefe("Return im Titel = Cursor am Textanfang", a.fenster.firstResponder === tv && tv.selectedRange().location == max(tv.gestaltung.kopfEnde, 0)) } else { pruefe("Textansicht da", false) }
        if let tv = Suche.textansicht(a.fenster.contentView!) {
            var kam = false; let o = NotificationCenter.default.addObserver(forName: Textansicht.zumTitel, object: nil, queue: nil) { _ in kam = true }
            Kopfzeile.zumText(); tv.moveUp(nil); NotificationCenter.default.removeObserver(o)
            pruefe("↑ in der ersten Zeile = zum Titel", kam)
            kam = false; let o2 = NotificationCenter.default.addObserver(forName: Textansicht.zumTitel, object: nil, queue: nil) { _ in kam = true }
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)); tv.moveUp(nil); NotificationCenter.default.removeObserver(o2)
            pruefe("↑ in Zeile 2 bleibt im Text (\(tv.string.debugDescription))", !kam && tv.selectedRange().location < (tv.string as NSString).length)
        }
        a.zeigeGraph(); pruefe("Esc im Graph = zurück zum Schreiben", a.esc(53, []) && m.modus == .schreiben)
        pruefe("Esc beim Schreiben bleibt beim Text", !a.esc(53, []))
        a.zeigeSeiten(); pruefe("Esc in Seiten bleibt beim Text", !a.esc(53, []) && m.modus == .seiten); a.zeigeSchreiben()
        pruefe("⌥⌘↓/↑ blättert zur Nachbarseite und zurück", nach != nil && nach != vorher && m.seite?.lastPathComponent == vorher?.lastPathComponent)

        let tv = Textansicht(frame: NSRect(x: 0, y: 0, width: 400, height: 200)); tv.allowsUndo = true
        tv.string = "ein wort hier"; tv.setSelectedRange(NSRange(location: 4, length: 4))
        tv.fett(nil); pruefe("⌘B setzt **", tv.string == "ein **wort** hier" && tv.selectedRange() == NSRange(location: 6, length: 4))
        tv.fett(nil); pruefe("⌘B nochmal löst", tv.string == "ein wort hier" && tv.selectedRange() == NSRange(location: 4, length: 4))
        tv.kursiv(nil); pruefe("⌘I setzt *", tv.string == "ein *wort* hier")
        let alt = tv.string
        let pb = NSPasteboard(name: .init("heft.test")); pb.clearContents(); pb.setString("https://typst.app", forType: .string)
        tv.string = "siehe Typst hier"; tv.setSelectedRange(NSRange(location: 6, length: 5))
        pruefe("Link über Markierung einfügen", tv.linkUmMarkierung(pb) && tv.string == "siehe [Typst](https://typst.app) hier")
        tv.setSelectedRange(NSRange(location: 0, length: 0)); pruefe("ohne Markierung normal einfügen", !tv.linkUmMarkierung(pb))
        tv.setSelectedRange(NSRange(location: 0, length: 5)); pb.clearContents(); pb.setString("kein link", forType: .string)
        pruefe("Text ist kein Link", !tv.linkUmMarkierung(pb))
        tv.string = "x\n  - [ ] Heft kaufen"; tv.setSelectedRange(NSRange(location: 8, length: 0))
        tv.aufgabeUmschalten(nil); pruefe("⌘Return hakt ab", tv.string == "x\n  - [x] Heft kaufen" && tv.selectedRange().location == 8)
        tv.aufgabeUmschalten(nil); pruefe("⌘Return öffnet wieder", tv.string == "x\n  - [ ] Heft kaufen")
        tv.string = alt; tv.setSelectedRange(NSRange(location: 0, length: 0))

        pruefe("Absatz 6 -> 6pt", Formatvorlage.absatzWert("6") == "6pt")
        pruefe("Absatz 6,5 pt -> 6.5pt", Formatvorlage.absatzWert("6,5 pt") == "6.5pt")
        pruefe("Absatz Unsinn abgelehnt", Formatvorlage.absatzWert("6p") == nil && Formatvorlage.absatzWert("abc") == nil)
        pruefe("Absatz leer = leerzeile", Formatvorlage.absatzWert("leerzeile") == "leerzeile")
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
