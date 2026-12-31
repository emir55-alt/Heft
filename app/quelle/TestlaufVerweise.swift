// HEFT_TEST=verweise: Hervorhebung, "[["-Menü, Klick-Auflösung, Anlegen. HEFT_TEST=graph: Layout, Ruhe, Bilder graph.png / graph-hell.png.
// Immer mit HEFT_ROOT=$(mktemp -d) starten.
import AppKit
import SwiftUI

enum TestlaufVerweise {
    static func versuche(_ a: App) async -> Bool {
        let modus = ProcessInfo.processInfo.environment["HEFT_TEST"]
        guard modus == "verweise" || modus == "graph" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let fm = FileManager.default, w = Tresor.wurzel
        func schreibe(_ p: String, _ c: String) {
            let u = w.appendingPathComponent(p)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? c.write(to: u, atomically: true, encoding: .utf8)
        }
        if modus == "graph" { await graph(a, t, schreibe, pruefe); print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1) }

        schreibe("A/Eins.md", "# Eins\n\nSiehe [[Zwei]], [[Nix]] und [[B/Drei|die Dritte]] und `[[Code]]`.\n\nZweite Zeile\n")
        schreibe("A/Zwei.md", "# Zwei\n")
        schreibe("B/Drei.md", "# Drei\n")
        schreibe("B/Zwei.md", "# Zwei in B\n")
        a.heft.neuLesen()
        guard let k = t.suche(a.heft.baum, "Eins") else { print("FEHLER keine Seite"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }
        tv.window?.makeFirstResponder(tv)
        let s = tv.string as NSString
        tv.setSelectedRange(NSRange(location: s.length - 3, length: 0))   // Cursor in der letzten Zeile
        await t.warte(0.3)
        let ts = tv.textStorage!
        func attr(_ wort: String) -> [NSAttributedString.Key: Any] { ts.attributes(at: s.range(of: wort).location, effectiveRange: nil) }
        let zwei = attr("Zwei]]"), nix = attr("Nix"), drei = attr("die Dritte")
        pruefe("aufgelöst: Verweis-Attribut + Unterstrich", (zwei[Verweise.schluessel] as? String) == "Zwei" && zwei[.underlineStyle] != nil)
        pruefe("[[Zwei]] löst im eigenen Ordner auf (A/Zwei)", Verweise.loese("Zwei") == "A/Zwei" && Verweise.loese("b/zwei") == "B/Zwei")
        pruefe("unaufgelöst: gedämpft + gestrichelt", (nix[.foregroundColor] as? NSColor) == Farbe.leise && ((nix[.underlineStyle] as? Int) ?? 0) & NSUnderlineStyle.patternDash.rawValue != 0)
        pruefe("[[Ordner/Seite|Text]]: Anzeigetext verlinkt auf Ordner/Seite", (drei[Verweise.schluessel] as? String) == "B/Drei" && Verweise.loese("B/Drei") == "B/Drei")
        pruefe("Klammern außerhalb der aktiven Zeile versteckt", ((attr("[[Zwei")[.font] as? NSFont)?.pointSize ?? 99) < 1)
        pruefe("Code-Spanne ohne Verweis", attr("Code]]")[Verweise.schluessel] == nil)
        t.bild("verweise.png")

        // Klick auf aufgelösten Verweis öffnet die Seite
        func mitte(_ wort: String) -> NSPoint { let r = tv.rect(s.range(of: wort))!; return NSPoint(x: r.midX, y: r.midY) }
        pruefe("Klick Zwei öffnet A/Zwei", tv.verweisKlick(mitte("Zwei]]"), cmd: false))
        await t.warte(0.3)
        pruefe("Seite A/Zwei offen", a.heft.seite?.lastPathComponent == "Zwei.md" && a.heft.seite?.deletingLastPathComponent().lastPathComponent == "A")
        a.heft.waehle(k); await t.warte(0.5)
        // Klick auf unaufgelösten legt Seite im Ordner an
        guard let tv2 = t.findeText(a.fenster.contentView!) else { exit(1) }
        let s2 = tv2.string as NSString
        tv2.setSelectedRange(NSRange(location: s2.length - 3, length: 0)); await t.warte(0.3)
        let p = { () -> NSPoint in let r = tv2.rect(s2.range(of: "Nix"))!; return NSPoint(x: r.midX, y: r.midY) }()
        pruefe("Klick Nix", tv2.verweisKlick(p, cmd: false))
        await t.warte(0.4)
        pruefe("A/Nix.md angelegt und offen", fm.fileExists(atPath: w.appendingPathComponent("A/Nix.md").path) && a.heft.seite?.lastPathComponent == "Nix.md")
        a.heft.waehle(k); await t.warte(0.5)

        // "[["-Menü
        guard let tv3 = t.findeText(a.fenster.contentView!) else { exit(1) }
        tv3.window?.makeFirstResponder(tv3)
        tv3.setSelectedRange(NSRange(location: (tv3.string as NSString).length, length: 0))
        tv3.insertText("\nSchau [[", replacementRange: tv3.selectedRange())
        await t.warte(0.3)
        pruefe("Menü offen mit allen Seiten", Slash.offen && Slash.verweis && Slash.treffer.count >= 5)
        tv3.insertText("dr", replacementRange: tv3.selectedRange())
        await t.warte(0.2)
        pruefe("Filter \"dr\" -> Drei", Slash.treffer.map(\.name) == ["B/Drei"] || Slash.treffer.map(\.name) == ["Drei"])
        if let g = Slash.menue { t.bildMitOverlay("verweise-menue.png", g) }
        pruefe("Return setzt [[Name]]", Slash.taste(36) && tv3.string.hasSuffix("Schau [[Drei]]"))
        pruefe("Menü zu", !Slash.offen)
        tv3.insertText(" und [[zw", replacementRange: tv3.selectedRange()); await t.warte(0.2)
        pruefe("zw -> beide Zwei mit Ordner (mehrdeutig)", Set(Slash.treffer.map(\.name)) == ["A/Zwei", "B/Zwei"])
        Slash.klick(1); await t.warte(0.2)
        pruefe("Klick im Menü setzt B/Zwei", tv3.string.hasSuffix("[[B/Zwei]]"))
        tv3.insertText(" und /", replacementRange: tv3.selectedRange()); await t.warte(0.2)
        pruefe("\"/\" nach Verweis öffnet weiter das Blockmenü", Slash.offen && !Slash.verweis)
        Slash.schliesse()
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }

    static func graph(_ a: App, _ t: Testlauf, _ schreibe: (String, String) -> Void, _ pruefe: (String, Bool) -> Void) async {
        // Viele Verweise je Seite: die Federn dürfen sich nicht aufschaukeln, sonst fliegen alle Seiten aus dem Bild
        for (name, zahl, ziele) in [("Übersichtsseite mit 40 Verweisen", 41, { (i: Int) in i == 0 ? Array(1...40) : [] }),
                                    ("200 Seiten mit je 10 Verweisen", 200, { i in (1...10).map { (i * 7 + $0 * 13) % 200 }.filter { $0 != i } })] as [(String, Int, (Int) -> [Int])] {
            let g = GraphModell()
            g.setze(["knoten": (0..<zahl).map { ["id": "\($0)", "titel": "\($0)", "ordner": "F\($0 % 4)", "grad": 1] as [String: Any] },
                     "kanten": (0..<zahl).flatMap { i in ziele(i).map { ["von": "\(i)", "nach": "\($0)"] } }])
            var weit = 0.0
            for _ in 0..<300 { g.schritt(); weit = max(weit, g.knoten.map { hypot($0.x, $0.y) }.max() ?? 0) }
            pruefe("\(name): Layout bleibt beisammen (\(Int(min(weit, 1e9))) von \(Int(g.armRadius * 4)))", weit < g.armRadius * 4)
        }
        // Belichtung: üblicher Tresor unverändert, stark verbundener wird gedimmt und nur Herausragendes groß
        func radien(_ grade: [Int]) -> [Double] { let g = GraphModell(); g.setze(["knoten": grade.enumerated().map { ["id": "\($0)", "grad": $1] as [String: Any] }]); return g.knoten.map(g.radius) }
        pruefe("Belichtung: normal voll, Zehnfaches auf ein Zehntel", GraphModell.belichtung(3, 5.5) == 1 && GraphModell.belichtung(0, 5.5) == 1 && abs(GraphModell.belichtung(55, 5.5) - 0.1) < 1e-9)
        pruefe("Sterngröße: Grad 4 im üblichen Tresor wie bisher, Grad 28 überall nicht größer als Grad 6", radien([4, 4])[0] == 3 + 2 * 1.7 && abs(radien([28, 28])[0] - radien([6, 6])[0]) < 1e-9)
        // Achterpakete gegen die einfache Rechnung, mit übereinanderliegenden Punkten (Abstand 0) und einer Zahl, die nicht aufgeht
        let px = (0..<53).map { Float($0 % 7 == 0 ? 10 : Galaxie.hash($0) * 400) }, py = (0..<53).map { Float($0 % 7 == 0 ? 10 : Galaxie.hash($0 + 99) * 400) }
        var sx = [Double](repeating: 0, count: 53), sy = sx
        for i in 0..<53 { for j in (i + 1)..<max(53, i + 1) {
            var dx = Double(px[j] - px[i]), dy = Double(py[j] - py[i]), d2 = dx * dx + dy * dy
            if d2 < 1 { dx = Double(i - j) * 0.01 + 0.1; dy = 0.1; d2 = 1 }
            let w = 60 / max(d2, 25)
            sx[i] -= dx * w; sy[i] -= dy * w; sx[j] += dx * w; sy[j] += dy * w
        } }
        let f = GraphModell.abstossung(px, py, 60)
        let ab = (0..<53).map { max(abs(Double(f.x[$0]) - sx[$0]), abs(Double(f.y[$0]) - sy[$0])) }.max()!
        pruefe("Abstoßung in Achterpaketen stimmt (Abweichung \(ab))", ab < 0.001)
        // 60 Seiten in 4 Ordnern: Ketten, Nabe, ein paar Waisen
        for i in 0..<60 {
            var text = "# Seite \(i)\n"
            if i % 15 != 14 { text += "[[F\((i + 1) % 4)/S\(i + 1)]] " }       // Kette
            if i % 5 == 0 { text += "[[F0/S0]] " }                               // Nabe
            if i >= 56 { text = "# Waise \(i)\n" }
            schreibe("F\(i % 4)/S\(i).md", text)
        }
        // S(i+1) liegt in F((i+1)%4): Kette stimmt, weil der Name allein reicht
        a.heft.neuLesen()
        let g = a.heft.graph
        withAnimation(Bewegung.gleit) { a.heft.modus = .graph }
        _ = await t.bis(3) { g.knoten.count >= 60 }
        pruefe("60 Knoten + Beispielseite vom Kern", g.knoten.count >= 60 && !g.kanten.isEmpty)
        let waisen = g.knoten.filter { $0.grad == 0 }.count
        pruefe("Waisen werden gezeigt (\(waisen))", waisen >= 4)
        await t.warte(0.25)
        let z0 = (g.knoten[5].x, g.knoten[5].y)
        t.bild("graph-fall.png")
        pruefe("Zeitgeber läuft beim Auffallen", g.laeuft)
        let ruhe = await t.bis(8) { !g.laeuft }
        pruefe("Layout konvergiert, Zeitgeber aus", ruhe)
        let t1 = g.ticks; await t.warte(1.0)
        pruefe("Ruhe: keine Takte mehr (\(g.ticks - t1))", g.ticks == t1)
        pruefe("Simulation hat Takte gemacht (\(g.ticks))", g.ticks > 10 && z0.0.isFinite)
        let xs = g.knoten.map(\.x), ys = g.knoten.map(\.y)
        pruefe("Layout endlich und gestreut", xs.allSatisfy { $0.isFinite && abs($0) < 5000 } && (xs.max()! - xs.min()!) > 100 && (ys.max()! - ys.min()!) > 100)
        // Hover dimmt animiert, Ruhe danach wieder aus
        let i = g.knoten.firstIndex { $0.id.hasSuffix("S0.md") }!
        g.setzeHover(i)
        await t.warte(0.05)
        t.bild("graph-hover.png")
        _ = await t.bis(3) { !g.laeuft }
        let n = g.knoten.filter { $0.ziel < 1 }.count
        pruefe("Hover: Rest gedimmt (\(n)), Zeitgeber wieder aus", n > 20 && !g.laeuft && g.knoten[i].licht == 1 && g.knoten.contains { $0.licht < 0.2 })
        g.setzeHover(nil); _ = await t.bis(3) { !g.laeuft }
        // Ziehen: Nachbar federt mit
        let nb = g.kanten.first { $0.0 == i }!.1
        let vor = (g.knoten[nb].x, g.knoten[nb].y)
        let p = g.bildschirm(g.knoten[i].x, g.knoten[i].y)
        g.ziehenStart(i); g.ziehen(CGPoint(x: p.x + 150, y: p.y)); await t.warte(0.5); g.ziehenEnde()
        _ = await t.bis(8) { !g.laeuft }
        pruefe("Ziehen: Nachbar bewegt sich mit", hypot(g.knoten[nb].x - vor.0, g.knoten[nb].y - vor.1) > 10)
        pruefe("Ruhe: Graph zeichnet mit 30 Bildern", await t.bis(3) { g.ruhig })
        g.setzeHover(i)
        pruefe("Hover: sofort volle Bildrate", !g.ruhig)
        g.setzeHover(nil); _ = await t.bis(3) { !g.laeuft }
        // Zoom
        UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
        await t.warte(0.8)
        t.bild("graph.png")
        UI.s.setze(hell: true, fenster: a.fenster, animiert: false)
        await t.warte(0.8)
        t.bild("graph-hell.png")
        let z = g.zoom; g.zoome(1.5, um: CGPoint(x: 400, y: 300))
        pruefe("Zoom ändert Maßstab", abs(g.zoom - z * 1.5) < 1e-9)
        UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
        // Klick öffnet Seite und geht zurück ins Schreiben
        g.klick(i)
        await t.warte(0.8)
        pruefe("Klick: Modus Schreiben, Seite offen", a.heft.modus == .schreiben && a.heft.seite?.lastPathComponent == "S0.md")
        // 500 Knoten: Schrittzeit
        var ks: [[String: Any]] = [], es: [[String: Any]] = []
        for j in 0..<500 { ks.append(["id": "O/\(j).md", "titel": "\(j)", "ordner": "O", "grad": j % 7]); if j > 0 { es.append(["von": "O/\(j).md", "nach": "O/\((j * 7) % j).md"]) } }
        let g2 = GraphModell(); g2.setze(["knoten": ks, "kanten": es])
        let t0 = CACurrentMediaTime(); _ = await t.bis(30) { !g2.laeuft }
        print("500 Knoten bis Ruhe: \(String(format: "%.2f", CACurrentMediaTime() - t0)) s, \(g2.ticks) Takte")
        pruefe("500 Knoten kommen zur Ruhe", !g2.laeuft && g2.ticks > 10)
    }
}
