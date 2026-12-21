// Tests für Fremdänderung, versteckte Zeichen und Eigenschaften (HEFT_TEST=sichern, Wegwerf-Tresor).
import AppKit

extension Testlauf {
    func kopfTests() async -> Bool {
        var ok = true
        func pruefe(_ t: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + t); if !b { ok = false } }
        let fm = FileManager.default
        guard let tv = findeText(app.fenster.contentView!) else { print("FEHLER keine Textansicht"); return false }
        let ordner = Tresor.wurzel.appendingPathComponent("Deutsch")
        func les(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }
        func ende() { tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)) }

        // Versteckte Zeichen: nur Anzeige, Datei bleibt Byte für Byte gleich
        let kopf = "---\ntitel: V\n---\n"
        let body = "# Kopf\n\nText **fett** und *kursiv* ~~weg~~ `code` [Link](https://a.b)\n\n- Punkt\n- [ ] Aufgabe\n\n> Zitat\n\nEnde\n"
        let md = kopf + body
        let v = ordner.appendingPathComponent("Versteckt.md")
        try? md.write(to: v, atomically: true, encoding: .utf8)
        let orig = (try? Data(contentsOf: v)) ?? Data()
        m.oeffne(v); await warte(0.5)
        pruefe("geladener Text identisch mit der Datei", tv.string == md)
        ende(); await warte(0.2)
        let ns = md as NSString, ts = tv.textStorage!
        func gross(_ i: Int) -> CGFloat { (ts.attribute(.font, at: i, effectiveRange: nil) as? NSFont)?.pointSize ?? 99 }
        pruefe("Kopf versteckt", gross(0) < 1)
        pruefe("'#' versteckt", gross(ns.range(of: "# Kopf").location) < 1)
        pruefe("'**' versteckt", gross(ns.range(of: "**fett").location) < 1)
        pruefe("Link-Klammer versteckt", gross(ns.range(of: "[Link").location) < 1 && gross(ns.range(of: "](https").location) < 1)
        pruefe("Listenzeichen versteckt, Punkt gezeichnet", gross(ns.range(of: "- Punkt").location) < 1 && !tv.gestaltung.punkte.isEmpty)
        pruefe("Kästchen bleibt anklickbar", tv.gestaltung.kaestchen.count == 1)
        tv.setSelectedRange(NSRange(location: ns.range(of: "fett").location, length: 0)); await warte(0.2)
        pruefe("'**' sichtbar auf der Cursorzeile", gross(ns.range(of: "**fett").location) > 5)
        pruefe("'#' bleibt auf anderer Zeile versteckt", gross(ns.range(of: "# Kopf").location) < 1)
        ende()
        tv.insertText("x", replacementRange: tv.selectedRange()); tv.deleteBackward(nil)
        pruefe("ungesichert nach Tippen und Löschen", m.ungesichert)
        m.sichern()
        pruefe("Datei nach Laden, Tippen und Sichern byte-identisch", (try? Data(contentsOf: v)) == orig)

        // Eigenschaften: Abgabe landet im Kopf, fehlender Kopf wird angelegt
        let tag = DateComponents(calendar: .current, year: 2026, month: 1, day: 9).date!
        m.setzeAbgabe(tag); m.sichern()
        pruefe("Abgabe steht im Kopf", les(v) == "---\ntitel: V\nabgabe: 2026-01-09\n---\n" + body && m.abgabe == "2026-01-09")
        let o = ordner.appendingPathComponent("Ohne.md")
        try? "Nur Text\n".write(to: o, atomically: true, encoding: .utf8)
        m.oeffne(o); m.setzeAbgabe(tag); m.sichern()
        pruefe("Fehlender Kopf wird angelegt", les(o) == "---\nabgabe: 2026-01-09\n---\nNur Text\n")
        // Abgabe setzen und per Undo zurücknehmen, dann entfernen
        let vorher = les(v); m.oeffne(v); await warte(0.4)
        let tag2 = DateComponents(calendar: .current, year: 2026, month: 2, day: 3).date!
        m.setzeAbgabe(tag2); await warte(0.2)
        pruefe("Abgabe ändern läuft über den Textspeicher", tv.string.contains("abgabe: 2026-02-03"))
        tv.undoManager?.undo(); await warte(0.3)   // ohne Handnachhilfe: Modell zieht über den Textspeicher nach
        pruefe("Undo nimmt das Datum zurück", tv.string == vorher && m.abgabe == "2026-01-09")
        m.entferneAbgabe(); await warte(0.2)
        pruefe("Abgabe entfernen löscht die Zeile", !tv.string.contains("abgabe:") && m.abgabe == nil)
        m.sichern()
        let andere = ordner.appendingPathComponent("Vorhanden.md")
        try? "x\n".write(to: andere, atomically: true, encoding: .utf8)
        m.oeffne(o); await warte(0.3)
        pruefe("Umbenennen auf vorhandenen Namen: keine Änderung", m.umbenennen("Vorhanden") == "Ohne" && fm.fileExists(atPath: o.path) && les(andere) == "x\n")
        pruefe("Umbenennen mit „/“ abgelehnt", m.umbenennen("a/b") == "Ohne" && fm.fileExists(atPath: o.path))
        m.umbenennen("Umbenannt")
        pruefe("Titel benennt die Datei um", fm.fileExists(atPath: ordner.appendingPathComponent("Umbenannt.md").path) && !fm.fileExists(atPath: o.path))

        // Änderung von außen ohne eigene Änderungen: still neu laden
        let f = ordner.appendingPathComponent("Fremd.md")
        try? "Eins\n".write(to: f, atomically: true, encoding: .utf8)
        m.oeffne(f); await warte(0.6)
        try? "Eins\nFremd\n".write(to: f, atomically: true, encoding: .utf8)
        pruefe("Fremdänderung ohne eigene Änderungen: neu geladen", await bis(6) { tv.string.contains("Fremd") })
        let konflikt = ordner.appendingPathComponent("Fremd (Heft-Konflikt).md")
        pruefe("dabei keine Konfliktdatei", !fm.fileExists(atPath: konflikt.path))

        // Änderung von außen mit eigenen Änderungen: Konflikt, nichts geht verloren
        ende(); tv.insertText("MEIN\n", replacementRange: tv.selectedRange())
        try? "Eins\nFremd2\n".write(to: f, atomically: true, encoding: .utf8)
        m.sichern()
        pruefe("Konfliktdatei hat die eigene Fassung", les(konflikt).contains("MEIN"))
        pruefe("Datei hat die Fremdfassung", les(f) == "Eins\nFremd2\n")
        pruefe("Editor zeigt die Fremdfassung", await bis(3) { tv.string == "Eins\nFremd2\n" })
        pruefe("Hinweis wird gezeigt", m.meldung?.contains("Konflikt") == true)

        // Gelöscht oder umbenannt: nicht stillschweigend neu anlegen
        let w = ordner.appendingPathComponent("Weg.md")
        try? "Weg\n".write(to: w, atomically: true, encoding: .utf8)
        m.oeffne(w); await warte(0.6)
        try? fm.removeItem(at: w)
        pruefe("Löschen erkannt", await bis(6) { m.verwaist })
        ende(); tv.insertText("neu", replacementRange: tv.selectedRange())
        await warte(1.6)
        pruefe("gelöschte Datei wird nicht neu angelegt", !fm.fileExists(atPath: w.path))
        pruefe("eigene Fassung liegt als Konfliktdatei daneben", les(ordner.appendingPathComponent("Weg (Heft-Konflikt).md")).contains("neu"))
        return ok
    }
}
