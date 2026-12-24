// HEFT_TEST=tasten: echte Tastenereignisse über die Ereignisschlange (wie die Tastatur), nicht Methodenaufrufe.
// Prüft Tastenbelegung, Menükürzel und Monitore zusammen. Immer mit Wegwerf-Tresor starten.
import AppKit
import SwiftUI

enum TestlaufTasten {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "tasten" else { return false }
        let t = Testlauf(a), m = a.heft, f = a.fenster!
        await t.warte(0.8)
        guard let k = t.suche(m.baum, "Beispielseite"), let tv = t.findeText(f.contentView!) else { print("FEHLER keine Seite oder Textansicht"); exit(1) }
        m.waehle(k)
        await t.warte(0.5)
        f.makeKey()
        var ok = true
        func pruefe(_ s: String, _ b: Bool, _ ist: @autoclosure () -> String = "") { print((b ? "OK    " : "FEHLER ") + s + (b ? "" : "   ist: " + ist())); if !b { ok = false }; fflush(stdout) }
        func taste(_ code: UInt16, _ z: String, _ mods: NSEvent.ModifierFlags = [], ohne: String? = nil) async {
            for typ in [NSEvent.EventType.keyDown, .keyUp] {
                let e = NSEvent.keyEvent(with: typ, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber,
                                         context: nil, characters: z, charactersIgnoringModifiers: ohne ?? z, isARepeat: false, keyCode: code)!
                NSApp.postEvent(e, atStart: false)
            }
            await t.warte(0.15)
        }
        func pfeil(_ code: UInt16, _ k: Int, _ mods: NSEvent.ModifierFlags = []) async { await taste(code, String(UnicodeScalar(k)!), mods.union([.function, .numericPad])) }
        func tippe(_ s: String) async { for c in s { await taste(0, String(c)) } }
        func ret(_ mods: NSEvent.ModifierFlags = []) async { await taste(36, "\r", mods) }
        func tab(_ zurueck: Bool = false) async { await taste(48, zurueck ? "\u{19}" : "\t", zurueck ? .shift : [], ohne: zurueck ? "\u{19}" : "\t") }
        func setze(_ s: String, _ c: Int? = nil) async {
            f.makeFirstResponder(tv)
            tv.insertText(s, replacementRange: NSRange(location: 0, length: (tv.string as NSString).length))
            tv.setSelectedRange(NSRange(location: c ?? (tv.string as NSString).length, length: 0))
            await t.warte(0.25)
        }
        let s = { tv.string }
        // Ohne aktives Fenster (Testbetrieb) findet AppKit für Menüpunkte ohne festes Ziel keinen Empfänger.
        // Darum hier: Menüpunkt über Kürzel suchen und seine Aktion an den Fokus schicken, wie AppKit es im echten Fenster tut.
        func menue(_ k: String, _ mods: NSEvent.ModifierFlags = .command) -> Bool {
            guard let i = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first(where: { $0.keyEquivalent == k && $0.keyEquivalentModifierMask == mods }), let sel = i.action else { return false }
            return NSApp.sendAction(sel, to: i.target ?? f.firstResponder, from: i)
        }

        // 1. Zitat wie in Notion
        await setze("")
        await tippe("\" Zitat")
        pruefe("\" + Leertaste macht Zitat", s() == "> Zitat", s().debugDescription)
        await ret(.shift); await tippe("b")
        pruefe("⇧Return bleibt im Zitat", s() == "> Zitat\n> b", s().debugDescription)
        await ret(); await tippe("x")
        pruefe("Return am Ende verlässt das Zitat", s() == "> Zitat\n> b\n\nx", s().debugDescription)
        await setze("> a", 2); await taste(51, "\u{7f}")
        pruefe("Backspace hinter > macht Text", s() == "a", s().debugDescription)

        // 2. Listen
        await setze("- a"); await ret()
        pruefe("Return setzt Liste fort", s() == "- a\n- ", s().debugDescription)
        await tab()
        pruefe("Tab rückt ein", s() == "- a\n  - ", s().debugDescription)
        await tab(true)
        pruefe("⇧Tab rückt aus", s() == "- a\n- ", s().debugDescription)
        await ret()
        pruefe("Return in leerem Punkt beendet die Liste", s() == "- a\n", s().debugDescription)
        await setze("- [ ] x"); _ = menue("\r")
        pruefe("⌘Return hakt ab", s() == "- [x] x", s().debugDescription)
        _ = menue("\r")
        pruefe("⌘Return öffnet wieder", s() == "- [ ] x", s().debugDescription)

        // 3. Format
        await setze("wort"); tv.setSelectedRange(NSRange(location: 0, length: 4)); _ = menue("b")
        pruefe("⌘B macht fett", s() == "**wort**", s().debugDescription)

        // 4. /-Menü
        await setze(""); await tippe("/")
        pruefe("/ öffnet das Menü", Slash.offen)
        await tab()
        pruefe("Tab wählt den nächsten Eintrag", Slash.wahl == 1, "\(Slash.wahl)")
        await tab(true)
        pruefe("⇧Tab wählt zurück", Slash.wahl == 0, "\(Slash.wahl)")
        await pfeil(125, NSDownArrowFunctionKey)
        pruefe("↓ wählt den nächsten Eintrag", Slash.wahl == 1, "\(Slash.wahl)")
        await tippe("zit"); await ret()
        pruefe("Return nimmt den Eintrag (Zitat)", s() == "> " && !Slash.offen, s().debugDescription)
        await setze(""); await tippe("/"); await taste(53, "\u{1b}")
        pruefe("Esc schließt das Menü, / bleibt", !Slash.offen && s() == "/", s().debugDescription)

        // 5. Titel und Text
        await setze("eins\nzwei", 7); await pfeil(126, NSUpArrowFunctionKey)
        pruefe("↑ in Zeile 2 bleibt im Text", f.firstResponder === tv && tv.selectedRange().location < 5)
        // ↑ in Zeile 1 und Return im Titel brauchen SwiftUI-Fokus = aktives Fenster; Benachrichtigung prüft HEFT_TEST=pflege.

        // 6. Ansichten
        await taste(19, "2", .command)
        pruefe("⌘2 Seiten", m.modus == .seiten)
        await taste(53, "\u{1b}")
        pruefe("Esc in Seiten bleibt", m.modus == .seiten)
        await taste(20, "3", .command)
        pruefe("⌘3 Graph", m.modus == .graph)
        await taste(53, "\u{1b}")
        pruefe("Esc verlässt den Graph", m.modus == .schreiben)
        await taste(5, "g", .command)
        pruefe("⌘G Graph an", m.modus == .graph)
        await taste(5, "g", .command)
        pruefe("⌘G Graph aus", m.modus == .schreiben)
        for pause in [0.05, 0.15, 0.3] {   // zurück, während der Text noch hinausgleitet
            withAnimation(Bewegung.gleit) { m.modus = .graph }; await t.warte(pause); withAnimation(Bewegung.gleit) { m.modus = .schreiben }; await t.warte(1.2)
            func rollen(_ v: NSView) -> [Rolle] { (v as? Rolle).map { [$0] } ?? v.subviews.flatMap(rollen) }
            let r = rollen(a.fenster.contentView!)
            pruefe("Graph an und nach \(pause) s zurück: Text steht wieder da", r.count == 1 && r[0].contentView.alphaValue == 1 && !r[0].subviews.contains { $0 is Abbild } && r[0].visibleRect.contains(r[0].bounds))
        }
        await taste(18, "1", .command)
        pruefe("⌘1 Schreiben", m.modus == .schreiben)

        // 7. Suche
        await taste(40, "k", .command)
        pruefe("⌘K öffnet die Suche", Suche.offen)
        await tippe("e"); await t.warte(0.6)
        let w0 = Suche.wahl
        await tab()
        pruefe("Tab in der Suche wählt weiter (\(Suche.funde.count) Funde)", Suche.funde.count < 2 || Suche.wahl == w0 + 1, "\(w0) -> \(Suche.wahl)")
        await tab(true)
        pruefe("⇧Tab wählt zurück", Suche.wahl == w0, "\(Suche.wahl)")
        await taste(53, "\u{1b}")
        pruefe("Esc schließt die Suche", !Suche.offen)

        // 8. Seiten blättern
        f.makeFirstResponder(tv)
        let erste = m.seite
        await taste(45, "n", .command); await t.warte(0.6)
        pruefe("⌘N öffnet das Blatt, legt noch nichts an", m.blattTitel == "" && m.seite == erste)
        await tippe("Zweite")
        pruefe("Tippen landet im Titel", m.blattTitel == "Zweite", m.blattTitel ?? "nil")
        let fach = m.ziel
        await pfeil(125, NSDownArrowFunctionKey); await pfeil(126, NSUpArrowFunctionKey)
        pruefe("↓/↑ im Titel wechseln das Fach und zurück", m.ziel == fach && m.blattTitel == "Zweite")
        await ret(); await t.warte(0.6)
        let zweite = m.seite
        pruefe("Return legt die Seite an", zweite != nil && zweite != erste && m.blattTitel == nil)
        await pfeil(126, NSUpArrowFunctionKey, [.command, .option]); await t.warte(0.3)
        let hoch = m.seite
        await pfeil(125, NSDownArrowFunctionKey, [.command, .option]); await t.warte(0.3)
        pruefe("⌥⌘↑ / ⌥⌘↓ blättern", hoch != zweite && m.seite == zweite, "\(hoch?.lastPathComponent ?? "-") / \(m.seite?.lastPathComponent ?? "-")")

        // 9. Tabelle
        if let k = t.suche(m.baum, "Beispielseite") { m.waehle(k) }
        await t.warte(0.4)
        if let tv2 = t.findeText(f.contentView!) {
            f.makeFirstResponder(tv2)
            tv2.insertText("| A | B |\n| --- | --- |\n| 1 | 2 |\n", replacementRange: NSRange(location: 0, length: (tv2.string as NSString).length))
            await t.warte(0.5)
            if let v = tv2.tabellenAnsichten.first {
                let zelle = { (f.firstResponder as? NSTextView)?.delegate as? NSTextField }
                f.makeFirstResponder(v.felder[0][0]); await t.warte(0.1)
                (f.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 1, length: 0))
                await pfeil(124, NSRightArrowFunctionKey)
                pruefe("→ am Zellende springt in die nächste Zelle", zelle() === v.felder[0][1])
                await pfeil(123, NSLeftArrowFunctionKey)
                pruefe("← am Zellanfang springt zurück", zelle() === v.felder[0][0])
                await tab()
                pruefe("Tab springt in die nächste Zelle", zelle() === v.felder[0][1])
                await ret()
                pruefe("Return geht nach unten", zelle() === v.felder[1][1])
            } else { pruefe("Tabelle erkannt", false) }
        }

        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
