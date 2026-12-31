// HEFT_TEST=palette: Befehlspalette (⌘⇧P) filtern, wählen, ausführen, schließen; palette.png. Immer mit HEFT_ROOT=$(mktemp -d).
import AppKit

enum TestlaufPalette {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "palette" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite") else { print("FEHLER keine Seite"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        let nameVon = { Suche.funde.map(\.name) }

        a.befehle()
        pruefe("Palette offen", Suche.offen && Suche.palette)
        Suche.setze("")
        pruefe("leer: Menüpunkte und Blöcke", nameVon().contains("Graph") && nameVon().count >= 20 && Palette.befehle(a.heft).contains { $0.name == "Block: Tabelle" })
        pruefe("Palette steht nicht selbst drin", !Palette.befehle(a.heft).contains { $0.name.hasPrefix("Befehle") })
        Suche.setze("grph")
        pruefe("Buchstaben in Reihenfolge: Graph zuerst", nameVon().first == "Graph")
        pruefe("Kürzel rechts: ⌘3", Suche.funde.first?.pfad == "⌘3")
        Suche.setze("Uberschrift")
        pruefe("ohne Umlaut/Case: Block Überschrift", nameVon().first?.hasPrefix("Block: Überschrift") == true)
        Suche.setze("ns")
        pruefe("Anfangsbuchstaben: Neue Seite", nameVon().first?.hasSuffix("Seite") == true)
        Suche.setze("xqzxqz")
        pruefe("kein Treffer: leer", nameVon().isEmpty)
        Suche.setze("s")
        Suche.bewege(1)
        pruefe("Tab/Pfeil wählt weiter", Suche.wahl == 1)
        Suche.setze("gra")
        await t.warte(0.5)
        t.bildMitOverlay("palette.png", Suche.overlay!)
        await Suche.bestaetige()
        await t.warte(0.3)
        pruefe("Return führt Graph aus", a.heft.modus == .graph)
        pruefe("Palette zu", !Suche.offen)
        a.befehle(); Suche.setze("Tabelle")
        pruefe("im Graph keine Blöcke, die nichts tun", !nameVon().contains { $0.hasPrefix("Block: ") })
        Suche.schliesse()
        a.zeigeSchreiben()
        await t.warte(0.5)

        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }
        a.fenster.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        a.befehle(); Suche.setze("Block: Tabelle")
        await Suche.bestaetige()
        pruefe("Slash-Block fügt am Cursor ein", tv.string.contains("|  |  |  |\n| --- |"))
        a.befehle()
        pruefe("zweiter Aufruf: offen", Suche.offen)
        Suche.schliesse()
        pruefe("Esc/Schließen", !Suche.offen && !Suche.palette)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
