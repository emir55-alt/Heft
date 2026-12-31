// HEFT_DEMO=1 HEFT_ROOT=<Wegwerf-Tresor>: spielt die Bewegungen nacheinander ab, ohne Maus und Tastatur, ohne die App zu aktivieren.
// HEFT_TEST=demo läuft dasselbe unsichtbar (Fenster außerhalb des Bildschirms). Nach dem Ende bleibt die App ruhig stehen (CPU-Messung).
import AppKit
import SwiftUI

let demoModus = ProcessInfo.processInfo.environment["HEFT_DEMO"] == "1" || ProcessInfo.processInfo.environment["HEFT_TEST"] == "demo"

enum Demo {
    static func versuche(_ a: App) async -> Bool {
        guard demoModus else { return false }
        guard ProcessInfo.processInfo.environment["HEFT_ROOT"] != nil else { print("DEMO abgebrochen: HEFT_ROOT fehlt (nie im echten Tresor)"); exit(2) }
        let t = Testlauf(a), start = CACurrentMediaTime()
        func log(_ n: String) { print(String(format: "DEMO %@ %.2f", n, CACurrentMediaTime() - start)); fflush(stdout) }
        // HEFT_FENSTER="x,y,b,h" (Bildschirmpunkte, oben links): Fenster selbst auf einen Testbildschirm setzen, auch wenn es auf einem anderen Space aufging.
        if let f = ProcessInfo.processInfo.environment["HEFT_FENSTER"]?.split(separator: ",").compactMap({ Double($0) }), f.count == 4, let haupt = NSScreen.screens.first {
            a.fenster.setFrame(NSRect(x: f[0], y: haupt.frame.height - f[1] - f[3], width: f[2], height: f[3]), display: true)
        }
        await t.warte(Double(ProcessInfo.processInfo.environment["HEFT_DEMO_WARTE"] ?? "") ?? 1.2)
        let m = a.heft
        if ProcessInfo.processInfo.environment["HEFT_DEMO_GRAPH"] == "1" {   // nur die Galaxie: auftauchen, drehen, Hover auf den größten Stern, hineinzoomen
            let g = m.graph
            log("graph"); withAnimation(Bewegung.gleit) { m.modus = .graph }; await t.warte(6)
            if ProcessInfo.processInfo.environment["HEFT_OUT"] != nil { t.bild("galaxie.png") }
            if let i = g.knoten.indices.max(by: { g.knoten[$0].grad < g.knoten[$1].grad }) {
                log("hover"); g.setzeHover(i); await t.warte(4); g.setzeHover(nil); await t.warte(2)
            }
            log("zoom")
            for _ in 0..<40 { g.zoome(1.025, um: CGPoint(x: g.groesse.width / 2, y: g.groesse.height / 2)); await t.warte(0.03) }
            await t.warte(2)
            if ProcessInfo.processInfo.environment["HEFT_OUT"] != nil { t.bild("galaxie-zoom.png") }
            await t.warte(3); log("fertig"); return true
        }
        if let fach = ProcessInfo.processInfo.environment["HEFT_DEMO_LEISTE"] {   // Zustände der Seitenleiste für Aufnahmen; Wert = "Fach/Projektordner"
            let teile = fach.split(separator: "/").map(String.init), f = teile[0], projekt = f + "/" + teile[1]
            func halt(_ n: String) async { await t.warte(1.3); log("BILD \(n)"); await t.warte(1.2) }
            func film(_ n: String, _ tue: () -> Void) async { log("FILM \(n)"); await t.warte(1); tue(); await t.warte(1.6) }
            UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
            let da = Heft.seitenFolge(m.kinder(f) ?? [])
            for k in da.prefix(3).reversed() { m.oeffne(k.url); await t.warte(0.1) }
            if ProcessInfo.processInfo.environment["HEFT_DEMO_BREITEN"] != nil {   // nur die Werkzeugleiste bei Halbbild und darüber
                for b in [756, 900, 1100, 756] {
                    var r = a.fenster.frame; r.size.width = CGFloat(b); a.fenster.setFrame(r, display: true); await halt("breite-\(b)")
                }
                log("fertig"); exit(0)
            }
            m.fachOffen = nil; m.aufgeklappt = []
            await halt("1-uebersicht")
            await film("fachwechsel") { m.oeffneFach(f) }
            await halt("2-fach")
            m.aufgeklappt.insert(projekt); await halt("3-projekt")
            m.aufgeklappt = []; m.fachOffen = nil; await t.warte(1)
            await film("blatt") { m.neueSeite() }
            await halt("4-blatt")
            m.blattTitel = "a/b"; m.blattAnlegen(); await halt("5-meldung")
            m.blattTitel = "Neue Testseite"; m.blattMeldung = nil; m.zielWechseln(1); m.zielWechseln(-1); await t.warte(0.5); m.blattAnlegen()
            await halt("6-angelegt")
            UI.s.setze(hell: true, fenster: a.fenster, animiert: false)
            await halt("7-hell-fach")
            m.neueSeite(); await halt("8-hell-blatt"); m.blattZu(); m.fachOffen = nil; await halt("9-hell-uebersicht")
            UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
            var r = a.fenster.frame; r.origin.y += r.height - 560; r.size = NSSize(width: 760, height: 560); a.fenster.setFrame(r, display: true)
            await halt("10-schmal")
            m.oeffneFach(f); await halt("11-schmal-fach")
            m.neueSeite(); await halt("12-schmal-blatt")
            await t.warte(1); log("fertig"); exit(0)
        }
        if let name = ProcessInfo.processInfo.environment["HEFT_DEMO_README"] {   // Zustände für die README-Bilder, je 3 s; Wert = Name der Seite
            guard let k = t.suche(m.baum, name), let tv = t.findeText(a.fenster.contentView!) else { print("DEMO abgebrochen: keine Seite \(name)"); exit(2) }
            UI.s.setze(hell: true, fenster: a.fenster, animiert: false); m.waehle(k); await t.warte(0.6)
            m.modus = .seiten; _ = await t.bis(15) { !m.vorschau.bilder.isEmpty }; await t.warte(1.5)
            log("seiten"); await t.warte(3)
            UI.s.setze(hell: false, fenster: a.fenster, animiert: false); m.modus = .schreiben; await t.warte(1.5)
            log("suche"); Suche.zeige(a); Suche.setze(ProcessInfo.processInfo.environment["HEFT_DEMO_SUCHE"] ?? name); await t.warte(3); Suche.schliesse(); await t.warte(0.6)
            log("tabelle"); if let tab = tv.tabellenAnsichten.first { tab.zeigeKnoepfe(true); tab.zeigeGriffe((1, 0)) }; await t.warte(3)
            log("slash"); a.fenster.makeFirstResponder(tv)
            let ende = NSRange(location: NSMaxRange((tv.string as NSString).lineRange(for: NSRange(location: 0, length: 0))), length: 0)
            tv.setSelectedRange(ende); tv.insertText("\n/", replacementRange: ende); await t.warte(3)
            Slash.schliesse()
            m.modus = .graph; await t.warte(3)
            log("graph"); await t.warte(3); log("fertig"); return true
        }
        if let name = ProcessInfo.processInfo.environment["HEFT_DEMO_SLASH"] {   // "/"-Menü zum Filmen: auf, Pfeile, filtern, zurück, zu; Wert = Name der Seite. HEFT_DEMO_ENDE=1: am Seitenende, dort geht es nach oben auf
            guard let k = t.suche(m.baum, name), let tv = t.findeText(a.fenster.contentView!) else { print("DEMO abgebrochen: keine Seite \(name)"); exit(2) }
            m.waehle(k); await t.warte(1.5); a.fenster.makeFirstResponder(tv)
            func tippe(_ s: String) { tv.insertText(s, replacementRange: tv.selectedRange()) }
            let s = tv.string as NSString, ende = ProcessInfo.processInfo.environment["HEFT_DEMO_ENDE"] != nil
            tv.setSelectedRange(NSRange(location: ende ? s.length : NSMaxRange(s.lineRange(for: NSRange(location: 0, length: 0))), length: 0)); tippe("\n"); tv.scrollRangeToVisible(tv.selectedRange()); await t.warte(1.5)
            for _ in 0..<2 {
                log("auf"); tippe("/"); await t.warte(1.2)
                log("pfeile"); for _ in 0..<5 { _ = Slash.taste(125); await t.warte(0.14) }; await t.warte(0.6)
                log("filtern"); tippe("t"); await t.warte(0.25); tippe("a"); await t.warte(0.9)
                log("zurueck"); tv.deleteBackward(nil); await t.warte(0.25); tv.deleteBackward(nil); await t.warte(0.9)
                log("zu"); _ = Slash.taste(53); await t.warte(0.8); tv.deleteBackward(nil); await t.warte(0.6)
            }
            log("fertig"); return true
        }
        if let name = ProcessInfo.processInfo.environment["HEFT_DEMO_FILM"] {   // README-Film; Wert = Name der Seite. Dunkel, Englisch und Leiste zu kommen als Startargumente, damit nichts in den Einstellungen landet.
            m.modus = .graph; await t.warte(1); Suche.zeige(a); await t.warte(0.8); Suche.schliesse(); m.modus = .schreiben; await t.warte(0.8)   // einmal vorab öffnen: Ladebalken gibt es nur beim allerersten Mal
            guard let k = t.suche(m.baum, name), let tv = t.findeText(a.fenster.contentView!) else { print("DEMO abgebrochen: keine Seite \(name)"); exit(2) }
            func marke(_ n: String) { print(String(format: "MARKE %@ %.4f", n, CACurrentMediaTime())); fflush(stdout) }   // gleiche Uhr wie die Aufnahme
            func tippe(_ s: String, _ pause: Double = 0.04) async {   // leicht ungleich wie ein Mensch, aber jedes Mal gleich
                for (i, c) in s.enumerated() { marke("taste"); tv.insertText(String(c), replacementRange: tv.selectedRange()); await t.warte(pause * (0.65 + 0.7 * Double((i * 7) % 11) / 10)) }
            }
            m.waehle(k); await t.warte(0.6)
            m.modus = .seiten; _ = await t.bis(15) { !m.vorschau.bilder.isEmpty }
            a.fenster.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)); tv.enclosingScrollView?.hasVerticalScroller = false; await t.warte(2.5)
            marke("tippen"); await tippe("\n\n## Potato experiment\n\nA potato slice in **salt water** goes soft. The water leaves its cells.\n\n"); await t.warte(0.5)
            marke("slash"); await tippe("/ta", 0.22); await t.warte(0.7); marke("enter"); _ = Slash.taste(36); await t.warte(0.7)
            marke("tabelle")
            for (r, z) in [["Slice in", "Before", "After"], ["Salt water", "12 g", "9 g"], ["Tap water", "12 g", "14 g"]].enumerated() {
                if let v = tv.tabellenAnsichten.last, r == v.felder.count { v.zeileEinfuegen(r); await t.warte(0.45) }   // wie Tab in der letzten Zelle
                for (s, w) in z.enumerated() {
                    guard let v = tv.tabellenAnsichten.last, r < v.felder.count, s < v.felder[r].count else { print("DEMO Zelle \(r),\(s) fehlt"); continue }
                    v.fokus(r, s); let f = v.felder[r][s]
                    for n in 1...w.count { marke("taste"); f.stringValue = String(w.prefix(n)); v.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: f)); await t.warte(0.032) }
                }
            }
            tv.tabellenAnsichten.last?.verlasse(unten: true); marke("tabelle-fertig"); await t.warte(2)
            marke("pdf"); m.pdfSichern(); _ = await t.bis(20) { m.pdf == .fertig }; marke("pdf-fertig"); await t.warte(1.1)
            marke("schreiben"); withAnimation(Bewegung.gleit) { m.modus = .schreiben }; await t.warte(0.75)   // die Suche liegt sonst halb über der weißen Seite
            marke("suche"); Suche.zeige(a); await t.warte(0.6)
            for i in 1...6 { marke("taste"); Suche.setze(String("respir".prefix(i))); Suche.feld.currentEditor()?.selectedRange = NSRange(location: i, length: 0); await t.warte(0.11) }
            await t.warte(1); marke("oeffnen"); await Suche.bestaetige(); await t.warte(1.45)
            marke("graph"); withAnimation(Bewegung.gleit) { m.modus = .graph }; await t.warte(2.4)
            let g = m.graph
            func enge(_ i: Int) -> Double {   // kleinster Abstand der Namen, die beim Hover aufleuchten: sonst liegen sie übereinander
                let n = [i] + g.kanten.compactMap { $0.0 == i ? $0.1 : $0.1 == i ? $0.0 : nil }
                return n.flatMap { a in n.compactMap { b in a < b ? hypot((g.knoten[a].x - g.knoten[b].x) / 3, g.knoten[a].y - g.knoten[b].y) : nil } }.min() ?? 0
            }
            if let i = g.knoten.indices.filter({ g.knoten[$0].grad >= 6 }).max(by: { enge($0) < enge($1) }) { marke("hover"); g.setzeHover(i); await t.warte(2.4); g.setzeHover(nil) }
            await t.warte(1); marke("ende"); log("fertig"); return true
        }
        if ProcessInfo.processInfo.environment["HEFT_DEMO_PFLEGE"] == "1" {   // ⌘F-Leiste, ⌘B, Umbenennen mit Verweisen im sichtbaren Fenster, Pausen für Aufnahmen
            let w = Tresor.wurzel, fm = FileManager.default
            try? fm.createDirectory(at: w.appendingPathComponent("Fach"), withIntermediateDirectories: true)
            try? "# Alt\n\nDie Zellatmung liefert Energie. Atmung braucht Sauerstoff.\n".write(to: w.appendingPathComponent("Fach/Alt.md"), atomically: true, encoding: .utf8)
            try? "Siehe [[Alt]] und [[Fach/Alt|hier]].\n\nEin wort zum Fettmachen.\n".write(to: w.appendingPathComponent("Fach/Quelle.md"), atomically: true, encoding: .utf8)
            m.neuLesen(); await t.warte(0.5)
            if let k = t.suche(m.baum, "Alt") { m.waehle(k) }
            await t.warte(1.5)
            guard let tv = t.findeText(a.fenster.contentView!) else { exit(2) }
            log("suchleiste")
            let knopf = NSMenuItem(); knopf.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
            tv.performFindPanelAction(knopf)
            NSPasteboard(name: .find).clearContents(); NSPasteboard(name: .find).setString("atmung", forType: .string)
            await t.warte(0.5)
            let weiter = NSMenuItem(); weiter.tag = Int(NSFindPanelAction.next.rawValue); tv.performFindPanelAction(weiter)
            await t.warte(4)
            log("fett")
            let zu = NSMenuItem(); zu.tag = NSTextFinder.Action.hideFindInterface.rawValue; tv.performFindPanelAction(zu)
            if let k = t.suche(m.baum, "Quelle") { m.waehle(k) }
            await t.warte(1.5)
            let r = (tv.string as NSString).range(of: "wort"); tv.setSelectedRange(r)
            NSApp.sendAction(#selector(Textansicht.fett(_:)), to: tv, from: nil)
            await t.warte(4)
            log("umbenennen")
            if let k = t.suche(m.baum, "Alt") { m.waehle(k) }
            await t.warte(1.2)
            _ = m.umbenennen("Neu")
            await t.warte(1.0)
            if let k = t.suche(m.baum, "Quelle") { m.waehle(k) }
            await t.warte(4)
            log("fertig"); return true
        }
        guard let seite = t.suche(m.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("DEMO abgebrochen: keine Beispielseite"); exit(2) }
        m.waehle(seite); await t.warte(0.8)
        let ordner = m.baum.first { $0.ordner }!

        log("fach-auf"); m.waehle(ordner); await t.warte(1.2)
        log("fach-zu"); m.fachOffen = nil; await t.warte(1.4)
        log("seitenwechsel"); withAnimation(Bewegung.gleit) { m.waehle(seite) }; await t.warte(1.2)
        log("suche-auf"); Suche.zeige(a); await t.warte(0.5)
        Suche.setze("Bei"); await t.warte(1.2)
        log("suche-zu"); Suche.schliesse(); await t.warte(0.9)

        let um = tv.undoManager!
        while um.groupingLevel > 0 { um.endUndoGrouping() }; um.groupsByEvent = false; um.beginUndoGrouping()
        func gruppe() { um.endUndoGrouping(); um.beginUndoGrouping() }
        a.fenster.makeFirstResponder(tv)
        let absatz = (tv.string as NSString).range(of: "sichtbar wird.")   // im sichtbaren Text tippen, wie ein Mensch
        let ende = NSRange(location: absatz.length > 0 ? NSMaxRange(absatz) : (tv.string as NSString).length, length: 0)
        tv.setSelectedRange(ende); tv.insertText("\n\n", replacementRange: ende); gruppe()
        log("slash"); tv.insertText("/Ta", replacementRange: tv.selectedRange()); await t.warte(1.4)
        _ = Slash.taste(36); gruppe(); await t.warte(1.2)   // Return: setzt die Tabelle ein
        log("tabelle-zeile")
        if let tab = tv.tabellenAnsichten.min(by: { $0.frame.minY < $1.frame.minY }) { tab.zeigeKnoepfe(true); await t.warte(0.5); tab.zeileEinfuegen(tab.tab.zeilen.count) }
        gruppe(); await t.warte(1.2)
        if let tab = tv.tabellenAnsichten.min(by: { $0.frame.minY < $1.frame.minY }) {
            tab.zeigeGriffe((1, 0)); await t.warte(0.5)
            log("tabelle-ziehen"); tab.ziehBeginn(.zeile, 1)
            for i in 0...30 { tab.ziehe(um: CGFloat(i) * 1.4); await t.warte(0.016) }
            await t.warte(0.3); tab.ziehEnde(); gruppe(); await t.warte(1.0)
            log("tabelle-weg"); tab.zeileLoeschen(1); gruppe(); await t.warte(1.0)
            log("tabelle-tab"); for i in 0..<3 { tab.fokus(0, i); await t.warte(0.3) }
            tab.verlasse(unten: true)
        }
        a.fenster.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: min(NSMaxRange(absatz), (tv.string as NSString).length), length: 0)); await t.warte(0.4)
        log("return"); tv.insertNewline(nil); gruppe(); await t.warte(0.8)
        log("aufgabe"); for c in "- [ ] Milch" { tv.insertText(String(c), replacementRange: tv.selectedRange()); await t.warte(0.05) }
        gruppe(); await t.warte(0.6)
        if let k = tv.gestaltung.kaestchen.first(where: { NSLocationInRange($0.location, (tv.string as NSString).paragraphRange(for: tv.selectedRange())) }) { log("haken"); tv.umschalten(k); gruppe(); await t.warte(0.9) }

        if let cv = a.fenster.contentView, let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) { cv.cacheDisplay(in: cv.bounds, to: rep); print(String(format: "DEMO diagnose: Roh-Schnappschuss %.0f %% transparent (Glas fehlt)", Wipe.transparenz(rep) * 100)) }
        log("hell"); UI.s.setze(hell: true, fenster: a.fenster, animiert: true); await t.warte(1.6)
        log("dunkel"); UI.s.setze(hell: false, fenster: a.fenster, animiert: true); await t.warte(1.6)
        log("pdf"); m.pdfSichern(); _ = await t.bis(20) { m.pdf == .fertig }; await t.warte(1.8)
        log("seiten-modus"); withAnimation(Bewegung.gleit) { m.modus = .seiten }; _ = await t.bis(15) { !m.vorschau.bilder.isEmpty }; await t.warte(1.5)
        log("graph-modus"); withAnimation(Bewegung.gleit) { m.modus = .graph }; await t.warte(2.5)
        log("zurueck"); withAnimation(Bewegung.gleit) { m.modus = .schreiben }; await t.warte(1.0)
        log("graph-hin-her"); withAnimation(Bewegung.gleit) { m.modus = .graph }; await t.warte(0.12); withAnimation(Bewegung.gleit) { m.modus = .schreiben }; await t.warte(1.2)
        if let d = ProcessInfo.processInfo.environment["HEFT_DOCX"] {
            log("word"); await m.wordVorlage(URL(fileURLWithPath: d)); await t.warte(1.5)
            if let neu = m.seite { try? "# Textinterpretation\n\nBei dem vorliegenden Text handelt es sich um eine Kurzgeschichte. Der Text ist im Blocksatz mit eineinhalbfachem Zeilenabstand gesetzt, so wie in der Word-Vorlage, mit Rand rechts 4,5 cm.\n\nZweiter Absatz nach einer Leerzeile, wie in der Vorlage.".write(to: neu, atomically: true, encoding: .utf8); m.oeffne(neu) }
            await t.warte(1.5)
            log("word-seiten"); withAnimation(Bewegung.gleit) { m.modus = .seiten }; _ = await t.bis(15) { !m.vorschau.bilder.isEmpty }; await t.warte(3)
        }
        log("fertig")
        return true
    }
}
