// HEFT_TEST=slash: "/auf" + Return, Bild slash.png mit offenem Menü. HEFT_TEST=markierung: Cursor in die Tabelle, Bild seiten.png.
// Immer mit Wegwerf-Tresor starten (HEFT_ROOT), der Test schreibt in die Seite.
import AppKit

enum TestlaufB {
    static func versuche(_ a: App) async -> Bool {
        let modus = ProcessInfo.processInfo.environment["HEFT_TEST"] ?? ""
        guard modus == "slash" || modus == "markierung" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Seite oder Textansicht"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        if modus == "slash" {
            tv.window?.makeFirstResponder(tv)
            // Bild: "/" am Ende der ersten Überschrift, dort ist im Headless-Fenster Platz und Layout vorhanden
            let h = (tv.string as NSString).range(of: "# Alle Blockarten")
            tv.setSelectedRange(NSRange(location: NSMaxRange(h), length: 0))
            tv.insertText("\n\n/", replacementRange: tv.selectedRange())
            pruefe("Menü offen nach \"/\"", Slash.offen && Slash.treffer.count == Slash.eintraege.count)
            await t.warte(0.3)
            t.bild("slash.png")
            Slash.schliesse()
            // Kleines Fenster: das Menü bleibt drin, und die gewählte Zeile ist immer ganz zu sehen
            let gross = a.fenster.frame; a.fenster.setFrame(NSRect(origin: gross.origin, size: NSSize(width: gross.width, height: 520)), display: true); await t.warte(0.3)
            tv.setSelectedRange(NSRange(location: NSMaxRange(h) + 3, length: 0)); Slash.pruefe(tv); await t.warte(0.6)
            func drin() -> Bool {
                guard let m = Slash.menue as? NSGlassEffectView, let r = m.contentView?.subviews.first as? MenueRolle, let d = r.documentView else { return false }
                let y = 5 + 26 + 32 * CGFloat(Slash.wahl)
                guard d.isFlipped else { return false }
                return tv.visibleRect.contains(m.frame) && r.documentVisibleRect.insetBy(dx: 0, dy: -0.5).contains(NSRect(x: 0, y: y, width: 1, height: 32))
            }
            pruefe("kleines Fenster: Menü passt und rollt", drin() && Slash.menue!.frame.height < 5 * 2 + 26 + 32 * CGFloat(Slash.treffer.count))
            _ = Slash.taste(126); await t.warte(0.6); t.bild("slash-klein.png")
            pruefe("↑ springt zum letzten Eintrag, der ist zu sehen", Slash.wahl == Slash.treffer.count - 1 && drin())
            _ = Slash.taste(125); await t.warte(0.6)
            pruefe("↓ zurück zum ersten, der ist zu sehen", Slash.wahl == 0 && drin())
            Slash.schliesse(); a.fenster.setFrame(gross, display: true); await t.warte(0.3)
            tv.undoManager?.undo()
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertText("\n\n/", replacementRange: tv.selectedRange())
            pruefe("Menü am Textende offen (öffnet nach oben, wenn unten kein Platz)", Slash.offen)
            let n = Slash.treffer.count, w0 = Slash.wahl
            pruefe("Tab = nächster Eintrag", Slash.taste(48) && Slash.wahl == (w0 + 1) % n)
            pruefe("Shift-Tab = voriger Eintrag", Slash.taste(48, shift: true) && Slash.wahl == w0)
            for _ in 0..<5 { _ = Slash.taste(125) }
            let vorher = Slash.menue
            tv.insertText("ta", replacementRange: tv.selectedRange())
            pruefe("Neuer Filter wählt wieder den ersten Treffer, dasselbe Menü", Slash.wahl == 0 && Slash.treffer.first?.name == "Tabelle" && Slash.menue === vorher)
            await t.warte(0.6)
            pruefe("Menü schrumpft auf die Treffer (\(Slash.menue!.frame.height))", Slash.menue!.frame.height == Slashmenue.hoehe(Slash.treffer.count))
            pruefe("in Ruhe läuft kein Bildtakt", Slash.fahrt != nil && Slash.fahrt?.takt == nil)
            tv.deleteBackward(nil); tv.deleteBackward(nil)
            tv.insertText("auf", replacementRange: tv.selectedRange())
            pruefe("Filter \"auf\" lässt nur Aufgabe", Slash.treffer.map(\.name) == ["Aufgabe"])
            pruefe("Return wird verbraucht", Slash.taste(36))
            pruefe("Zeile enthält \"- [ ] \"", tv.string.hasSuffix("\n\n- [ ] "))
            pruefe("Menü zu", !Slash.offen)
            tv.insertText("\n/", replacementRange: tv.selectedRange())
            pruefe("Esc schließt", Slash.taste(53) && !Slash.offen)
            tv.insertText("x", replacementRange: tv.selectedRange())
            pruefe("nach Esc kein Wiederöffnen am selben \"/\"", !Slash.offen)
            tv.deleteBackward(nil); tv.deleteBackward(nil); tv.insertText("/", replacementRange: tv.selectedRange())
            pruefe("\"/\" gelöscht und neu getippt öffnet wieder", Slash.offen)
            _ = Slash.taste(53); await t.warte(0.6)
            pruefe("eingerolltes Menü ist weg", !tv.subviews.contains { $0 is NSGlassEffectView })
            tv.insertText("\n/seit", replacementRange: tv.selectedRange())
            pruefe("Seitenumbruch gefunden", Slash.treffer.map(\.name) == ["Seitenumbruch"])
            _ = Slash.taste(36)
            pruefe("Seitenumbruch als eigene Zeile", tv.string.hasSuffix("\n<!-- seitenumbruch -->\n\n"))
            for (en, typ) in [(true, "note"), (false, "hinweis")] {
                UI.s.englisch = en; tv.insertText("/callout", replacementRange: tv.selectedRange()); _ = Slash.taste(36)
                pruefe("Callout auf \(en ? "Englisch" : "Deutsch") schreibt [!\(typ)]", tv.string.hasSuffix("\n> [!\(typ)] "))
                tv.insertText("\n\n", replacementRange: tv.selectedRange())
            }
            tv.insertText("\n/", replacementRange: tv.selectedRange())
            tv.insertText("form", replacementRange: tv.selectedRange())
            pruefe("Formel gefunden", Slash.treffer.map(\.name) == ["Formel"])
            _ = Slash.taste(36)
            pruefe("Formel: $$ mit Cursor in der Mitte", tv.string.hasSuffix("\n$$\n\n$$\n") && tv.selectedRange().location == (tv.string as NSString).length - 4)
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertText("\n/", replacementRange: tv.selectedRange())
            tv.insertText("aufg", replacementRange: tv.selectedRange())
            Slash.klick(0)
            pruefe("Mausklick fügt \"- [ ] \" ein", tv.string.hasSuffix("\n- [ ] ") && !Slash.offen)
            tv.insertText("\n/", replacementRange: tv.selectedRange())
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            pruefe("Cursor weg vom \"/\" schließt", !Slash.offen)
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.insertText("a/b", replacementRange: tv.selectedRange())
            pruefe("\"/\" mitten im Wort öffnet nichts", !Slash.offen)
        } else {
            // Cursor schon vor der Seitenansicht gesetzt: die Markierung muss ihn kennen. Neu geöffnete Seite: ganz oben, Titel unter der Kopfleiste
            if let tv = t.findeText(a.fenster.contentView!), let s = tv.enclosingScrollView {
                for _ in 0..<2 { a.heft.oeffne(a.heft.seite!); await t.warte(0.4) }
                pruefe("Neu geöffnete Seite steht ganz oben (\(s.contentView.bounds.minY))", abs(s.contentView.bounds.minY + s.contentInsets.top) < 1)
                tv.setSelectedRange((tv.string as NSString).range(of: "Birne")); await t.warte(0.1)
                pruefe("Cursor vor dem Öffnen der Seitenansicht bekannt", Markierung.eins.cursor > 0)
            }
            a.heft.modus = .seiten
            _ = await t.bis(15) { !a.heft.vorschau.bilder.isEmpty && !Markierung.eins.bloecke.isEmpty }
            await t.warte(0.5)
            guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht in Seiten"); exit(1) }
            let s = tv.string as NSString
            let r = s.range(of: "| Apfel")
            tv.setSelectedRange(NSRange(location: r.location + 4, length: 0))
            guard let st = findeStapel(a.fenster.contentView!) else { print("FEHLER kein Seitenstapel"); exit(1) }
            _ = await t.bis(3) { Markierung.eins.cursor > 0 }
            print("cursor \(Markierung.eins.cursor) blöcke \(Markierung.eins.bloecke.map { "\($0.von)-\($0.bis)" })")
            let b = Markierung.eins.aktuell
            let teil = b.map { String(decoding: Array(tv.string.utf8)[$0.von..<min($0.bis, tv.string.utf8.count)], as: UTF8.self) } ?? ""
            print("Block: seite \(b?.seite ?? 0) y \(b?.y0 ?? 0)-\(b?.y1 ?? 0), Text: \(teil.prefix(30).replacingOccurrences(of: "\n", with: "⏎"))")
            pruefe("Block ist die Tabelle", teil.contains("| Name") && teil.contains("Birne"))
            pruefe("Seite und Rechteck sinnvoll", (b?.seite ?? 0) >= 1 && (b?.y1 ?? 0) > (b?.y0 ?? 0) && (b?.x1 ?? 0) > (b?.x0 ?? 0))
            pruefe("Stapel hat die Marke auf derselben Seite", st.marke?.seite == b?.seite)
            await t.warte(0.5)
            t.bild("seiten.png")
        }
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }

    static func findeStapel(_ v: NSView) -> Stapel? {
        if let s = v as? Stapel { return s }
        for u in v.subviews { if let s = findeStapel(u) { return s } }
        return nil
    }
}
