// HEFT_TEST=verlauf: Git-Verlauf im Wegwerf-Tresor (HEFT_ROOT=$(mktemp -d)): Version sichern (mit git init), Verlauf, Vergleich, Wiederherstellen + Undo, automatisch; verlauf.png.
// Git-Identität nur per -c, die globale Konfiguration bleibt unberührt.
import AppKit

enum TestlaufVerlauf {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "verlauf" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); fflush(stdout); if !b { ok = false } }
        Git.extra = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"]
        Git.autoSekunden = 1
        let w = Tresor.wurzel
        let datei = w.appendingPathComponent("Verlaufsseite.md")
        try? "# Verlauf\nzeile eins\nzeile zwei\n".write(to: datei, atomically: true, encoding: .utf8)
        a.heft.neuLesen()
        a.heft.oeffne(datei)
        await t.warte(0.6)
        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }

        pruefe("Vergleich rein: weg/neu/gleich", Git.vergleich(alt: "a\nb\nc", neu: "a\nx\nc").map(\.art) == [.gleich, .weg, .neu, .gleich])
        pruefe("Verfügbar", Git.verfuegbar)
        a.heft.verlauf = true
        a.heft.verlaufModell.laden(a.heft)
        pruefe("kein Repo: Hinweis statt Absturz", a.heft.verlaufModell.hinweis != nil && !Git.istRepo(w))
        a.heft.verlauf = false

        var gefragt = false
        Git.frage = { _, _ in gefragt = true; return true }
        Git.versionSichern(a.heft)
        pruefe("Rückfrage Repo anlegen, Repo da", gefragt && Git.istRepo(w))
        pruefe("erste Version gesichert", Git.versionen(datei).count == 1 && a.heft.meldung == T("Version gesichert.", "Version saved."))
        Git.versionSichern(a.heft)
        pruefe("ohne Änderung: keine zweite Version", Git.versionen(datei).count == 1 && a.heft.meldung == T("Keine Änderungen zu sichern.", "No changes to save."))

        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("zeile drei\n", replacementRange: tv.selectedRange())
        await t.warte(0.3)
        Git.versionSichern(a.heft)
        let vs = Git.versionen(datei)
        pruefe("zweite Version, Nachricht \"Heft: …\"", vs.count == 2 && vs[0].nachricht.hasPrefix("Heft: "))

        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("ungesichert\n", replacementRange: tv.selectedRange())
        a.heft.verlauf = true
        a.heft.verlaufModell.laden(a.heft)
        let v = a.heft.verlaufModell
        pruefe("Verlauf: 2 Versionen, neueste gewählt", v.versionen.count == 2 && v.wahl == 0)
        pruefe("Vergleich neueste gegen jetzt: nur \"ungesichert\" neu", v.zeilen.filter { $0.art == .neu }.map(\.text) == ["ungesichert"] && !v.zeilen.contains { $0.art == .weg })
        v.waehle(1, a.heft)
        pruefe("alte Version: gewählt, Text ohne \"zeile drei\"", v.alt == "# Verlauf\nzeile eins\nzeile zwei\n")
        pruefe("Vergleich alt gegen jetzt: zwei neue Zeilen", v.zeilen.filter { $0.art == .neu }.map(\.text) == ["zeile drei", "ungesichert"])
        await t.warte(1.0)
        t.bild("verlauf.png")

        a.heft.verlauf = false

        Git.autoTest = true
        let n = Git.versionen(datei).count
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("auto\n", replacementRange: tv.selectedRange())
        await t.warte(3.0)
        pruefe("Automatisch: Commit nach Ruhe", Git.versionen(datei).count == n + 1)
        a.heft.verlauf = true; a.heft.verlaufModell.laden(a.heft); a.heft.verlaufModell.waehle(a.heft.verlaufModell.versionen.count - 1, a.heft)
        Git.autoTest = false
        tv.insertText("nichts\n", replacementRange: tv.selectedRange())
        await t.warte(3.0)
        pruefe("Schalter aus: kein Commit", Git.versionen(datei).count == n + 1)
        let um = tv.undoManager!   // headless läuft kein Ereigniszyklus: Gruppen von Hand
        while um.groupingLevel > 0 { um.endUndoGrouping() }; um.groupsByEvent = false; um.beginUndoGrouping(); um.endUndoGrouping(); um.beginUndoGrouping()
        let vorher = tv.string
        v.herstellen(a.heft)
        pruefe("Wiederherstellen setzt den Text", tv.string == "# Verlauf\nzeile eins\nzeile zwei\n")
        pruefe("Heft-Text stimmt mit dem Editor", a.heft.text == tv.string)
        await t.warte(0.2)
        um.endUndoGrouping(); um.undo(); um.groupsByEvent = true
        pruefe("Undo bringt den Text zurück", tv.string == vorher)
        await t.warte(2.0)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
