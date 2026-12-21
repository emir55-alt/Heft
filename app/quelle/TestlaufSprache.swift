// HEFT_TEST=sprache: auf Englisch umschalten, Bilder en-schreiben/en-seiten/en-slash/en-suche, zurück auf Deutsch (de-schreiben.png).
// Immer mit HEFT_ROOT=$(mktemp -d) starten. Stellt den gespeicherten Sprachwert am Ende wieder her.
import AppKit

enum TestlaufSprache {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "sprache" else { return false }
        let t = Testlauf(a)
        let alt = UserDefaults.standard.string(forKey: "sprache")
        await t.warte(0.8)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        func menueTitel() -> [String] { (NSApp.mainMenu?.items ?? []).compactMap { $0.submenu?.title } }
        guard let k = t.suche(a.heft.baum, "Beispielseite") else { print("FEHLER keine Seite oder Textansicht"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)

        UI.s.setze(englisch: true)
        await t.warte(0.5)
        pruefe("Menü Englisch (File)", menueTitel().contains("File") && !menueTitel().contains("Ablage"))
        pruefe("T() Englisch", T("Neue Seite", "New Page") == "New Page")
        t.bild("en-schreiben.png")
        a.heft.modus = .seiten
        _ = await t.bis(15) { !a.heft.vorschau.bilder.isEmpty }
        await t.warte(1.0)
        t.bild("en-seiten.png")
        a.heft.modus = .schreiben
        await t.warte(0.5)

        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }
        tv.window?.makeFirstResponder(tv)
        let h = (tv.string as NSString).range(of: "# Alle Blockarten")
        tv.setSelectedRange(NSRange(location: NSMaxRange(h), length: 0))
        tv.insertText("\n\n/", replacementRange: tv.selectedRange())
        pruefe("Slash offen", Slash.offen)
        await t.warte(0.3)
        t.bild("en-slash.png")
        tv.insertText("tab", replacementRange: tv.selectedRange())
        pruefe("Slash-Filter englisch (\"tab\" -> Tabelle)", Slash.treffer.map(\.name) == ["Tabelle"] && Slash.anzeige(Slash.treffer[0]) == "Table")
        Slash.schliesse()
        tv.undoManager?.undo(); tv.undoManager?.undo()

        Suche.zeige(a)
        _ = await t.bis(3) { Suche.seiten.count >= 1 }
        Suche.setze("")
        await t.warte(1.0)
        if let o = Suche.overlay { t.bildMitOverlay("en-suche.png", o) } else { pruefe("Suche-Overlay vorhanden", false) }
        Suche.schliesse()
        await t.warte(0.4)

        UI.s.setze(englisch: false)
        await t.warte(0.5)
        pruefe("Menü Deutsch (Ablage)", menueTitel().contains("Ablage") && !menueTitel().contains("File"))
        pruefe("T() Deutsch", T("Neue Seite", "New Page") == "Neue Seite")
        t.bild("de-schreiben.png")
        pruefe("Sprache gemerkt", UserDefaults.standard.string(forKey: "sprache") == "de")

        if let alt { UserDefaults.standard.set(alt, forKey: "sprache") } else { UserDefaults.standard.removeObject(forKey: "sprache") }
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
