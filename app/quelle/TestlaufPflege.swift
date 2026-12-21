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

        // Tippen ohne offene Seite legt eine Seite an und sichert dorthin
        if let k = t.suche(m.baum, "Neu") { m.loeschen(k) }
        pruefe("keine Seite offen", m.seite == nil)
        m.textGeaendert("Hallo ohne Seite\n")
        let neu = m.seite
        pruefe("Seite angelegt: \(neu?.lastPathComponent ?? "-")", neu?.lastPathComponent.hasPrefix("Unbenannt") == true)
        m.textGeaendert("Hallo ohne Seite, mehr\n"); m.sichern()
        pruefe("Text gesichert", neu.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "Hallo ohne Seite, mehr\n")

        let tv = Textansicht(frame: NSRect(x: 0, y: 0, width: 400, height: 200)); tv.allowsUndo = true
        tv.string = "ein wort hier"; tv.setSelectedRange(NSRange(location: 4, length: 4))
        tv.fett(nil); pruefe("⌘B setzt **", tv.string == "ein **wort** hier" && tv.selectedRange() == NSRange(location: 6, length: 4))
        tv.fett(nil); pruefe("⌘B nochmal löst", tv.string == "ein wort hier" && tv.selectedRange() == NSRange(location: 4, length: 4))
        tv.kursiv(nil); pruefe("⌘I setzt *", tv.string == "ein *wort* hier")

        pruefe("Absatz 6 -> 6pt", Formatvorlage.absatzWert("6") == "6pt")
        pruefe("Absatz 6,5 pt -> 6.5pt", Formatvorlage.absatzWert("6,5 pt") == "6.5pt")
        pruefe("Absatz Unsinn abgelehnt", Formatvorlage.absatzWert("6p") == nil && Formatvorlage.absatzWert("abc") == nil)
        pruefe("Absatz leer = leerzeile", Formatvorlage.absatzWert("leerzeile") == "leerzeile")
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
