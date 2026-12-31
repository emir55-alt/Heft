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

        /// ⌘[ und ⌘] so, wie sie auf dieser Tastatur im Menü stehen (deutsch: ⌘Ö und ⌘Ä).
        func schritt(_ a: Selector) async {
            let k = NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first { $0.action == a }!.keyEquivalent
            await taste(["[": 33, "]": 30, "ö": 41, "ä": 39][k] ?? 0, k, .command); await t.warte(0.3)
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
        await taste(20, "3", .command); await schritt(#selector(App.zurueck))
        pruefe("⌘[ im Graph führt zur Seite zurück", m.modus == .schreiben)
        await taste(20, "3", .command); await taste(20, "3", .command)
        pruefe("⌘3 noch einmal: Graph aus", m.modus == .schreiben)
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

        // 9. Zurück und vor
        if let erste, let zweite, erste != zweite {
            m.oeffne(erste); m.oeffne(zweite); await t.warte(0.3)
            await schritt(#selector(App.zurueck))
            pruefe("⌘[ geht zur vorigen Seite", m.seite == erste && m.vor.last == zweite, m.seite?.lastPathComponent ?? "-")
            await schritt(#selector(App.vor))
            pruefe("⌘] geht wieder vor", m.seite == zweite && m.vor.isEmpty)
            func wische(_ dx: CGFloat, _ dy: CGFloat = 0) { m.wisch.rolle(.began, dx: 0, dy: 0, m); for _ in 0..<12 { m.wisch.rolle(.changed, dx: dx / 12, dy: dy / 12, m) }; m.wisch.rolle(.ended, dx: 0, dy: 0, m) }
            wische(60); pruefe("Kurz gewischt: bleibt", m.seite == zweite && m.wisch.weg == 0)
            wische(80, 200); pruefe("Schräg gerollt: bleibt", m.seite == zweite)
            m.wisch.rolle(.began, dx: 0, dy: 0, m); m.wisch.rolle(.changed, dx: 60, dy: 0, m); await t.warte(0.3); t.bild("wisch-halb.png")
            m.wisch.rolle(.changed, dx: 60, dy: 0, m); await t.warte(0.4); t.bild("wisch-voll.png"); m.wisch.rolle(.cancelled, dx: 0, dy: 0, m)
            m.wisch.rolle(.changed, dx: 120, dy: 0, m); m.wisch.rolle(.ended, dx: 0, dy: 0, m); pruefe("Abgebrochenes Wischen lebt nicht wieder auf", m.seite == zweite && m.wisch.weg == 0)
            wische(140); pruefe("Nach rechts gewischt: zurück", m.seite == erste)
            wische(-140); pruefe("Nach links gewischt: vor", m.seite == zweite)
            await t.warte(0.8)
            if let v = a.fenster.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: r)
                let k = CGFloat(r.pixelsWide) / v.bounds.width, c = r.colorAt(x: r.pixelsWide - Int(62 * k), y: r.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
                pruefe("Der Pfeil ist nach dem Wischen wieder weg", (c?.brightnessComponent ?? 1) < 0.5, "\(c?.brightnessComponent ?? -1)")
            }
            m.oeffne(erste); m.oeffne(zweite)
            let neu = m.umbenennen("Zweite umbenannt"); m.oeffne(erste); m.gehe(-1)
            pruefe("Umbenannt: zurück findet sie unter dem neuen Namen", m.seite?.deletingPathExtension().lastPathComponent == neu && neu == "Zweite umbenannt")
            m.oeffne(erste)
            if let u = m.zurueck.last { try? FileManager.default.removeItem(at: u) }
            m.gehe(-1); pruefe("Gelöschte Seite wird übersprungen", m.seite != nil && FileManager.default.fileExists(atPath: m.seite!.path))
        } else { pruefe("Zwei Seiten für Zurück/Vor", false) }

        // 10. Pfeile in der Leiste
        m.fokusInDieLeiste(); m.fachOffen = nil; await t.warte(0.6)
        let folge = m.fachFolge; m.ziel = folge[0]
        await pfeil(125, NSDownArrowFunctionKey)
        pruefe("↓ in der Übersicht wählt das nächste Fach", folge.count < 2 || m.ziel == folge[1], m.ziel)
        await pfeil(126, NSUpArrowFunctionKey)
        pruefe("↑ wählt zurück", m.ziel == folge[0])
        await pfeil(124, NSRightArrowFunctionKey); await t.warte(0.5)
        pruefe("→ öffnet das Fach", m.fachOffen == folge[0])
        await pfeil(125, NSDownArrowFunctionKey); await t.warte(0.4)
        let s1 = m.seite
        await pfeil(125, NSDownArrowFunctionKey); await t.warte(0.4)
        pruefe("↓ im Fach blättert, der Fokus bleibt in der Leiste", s1.map { m.fach(von: $0) } == folge[0] && !(f.firstResponder is NSText), "\(s1?.lastPathComponent ?? "-") / \(String(describing: f.firstResponder))")
        await ret()
        pruefe("Return geht in den Text", f.firstResponder is Textansicht)
        let vorText = s()
        m.fokusInDieLeiste(); await taste(7, "x")
        pruefe("Tippen aus der Leiste landet im Text", f.firstResponder is Textansicht && s().count == vorText.count + 1)
        m.fokusInDieLeiste(); await pfeil(123, NSLeftArrowFunctionKey)
        pruefe("← führt zu allen Fächern", m.fachOffen == nil)

        // 11. Verlauf und Tresormenü
        f.makeFirstResponder(t.findeText(f.contentView!)); m.verlauf = true
        await taste(53, "\u{1b}")
        pruefe("Esc schließt den Verlauf", !m.verlauf)
        m.tresorAuf(); await t.warte(0.3)
        await pfeil(125, NSDownArrowFunctionKey); await pfeil(125, NSDownArrowFunctionKey)
        pruefe("↓ im Tresormenü wählt die Zeile", m.tresore.wahl == 1, "\(m.tresore.wahl ?? -1)")
        await t.warte(0.4); t.bild("tresor-wahl.png")
        await ret(); await t.warte(0.4)
        pruefe("Return darauf öffnet „Neuer Tresor“", m.tresore.schritt == .neu)
        m.tresorZu(); await t.warte(0.3)

        // 12. Tabelle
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
