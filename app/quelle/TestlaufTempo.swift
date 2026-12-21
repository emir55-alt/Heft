// HEFT_TEST=tempo: 50 Einfügungen in eine lange Seite (ca. 3000 Zeilen), Median/Max ms pro Tastendruck. Mit HEFT_ROOT=$(mktemp -d) starten.
import AppKit

/// Summiert Zeiten je Schritt (ms), nur zur Messung im tempo-Test.
enum Zeit {
    static var summe: [String: Double] = [:]
    static func messe(_ n: String, _ f: () -> Void) {
        let t0 = DispatchTime.now().uptimeNanoseconds; f()
        summe[n, default: 0] += Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
    }
}

enum TestlaufTempo {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "tempo" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Seite"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        var s = ""
        for i in 0..<150 {
            s += "# Titel \(i)\n\nAbsatz mit **fett**, *kursiv* und `code` Nummer \(i).\n\n- Punkt eins\n- [ ] Aufgabe\n  - tief\n\n> Zitat \(i)\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```\ncode \(i)\n```\n\n"
            if i % 8 == 0 { s += "![x](bilder/bild.png)\n\n" }
        }
        tv.window?.makeFirstResponder(tv)
        tv.string = s
        a.heft.textGeaendert(tv.string)
        await t.warte(0.5)
        print("Zeilen:", s.split(separator: "\n", omittingEmptySubsequences: false).count)
        tv.setSelectedRange(NSRange(location: (s as NSString).length / 2, length: 0))
        var ms: [Double] = []
        Zeit.summe = [:]
        for _ in 0..<50 {
            let t0 = DispatchTime.now().uptimeNanoseconds
            tv.undoManager?.beginUndoGrouping()
            tv.insertText("x", replacementRange: tv.selectedRange())
            tv.undoManager?.endUndoGrouping()
            ms.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
        }
        ms.sort()
        for (k, v) in Zeit.summe.sorted(by: { $0.key < $1.key }) { print(String(format: "  %@: %.1f ms je Taste", k, v / 50)) }
        print(String(format: "tempo: Median %.1f ms, Max %.1f ms", ms[25], ms[49]))
        var an: [Double] = []
        for _ in 0..<10 { let t0 = DispatchTime.now().uptimeNanoseconds; _ = Hervorhebung.anwenden(tv.textStorage!, auswahl: tv.selectedRange()); an.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6) }
        an.sort(); print(String(format: "davon nur Hervorhebung.anwenden: Median %.1f ms", an[5]))
        // Korrektheit: nach zufälligen Änderungen muss das Teil-Gestalten dasselbe ergeben wie volles Gestalten auf einer Kopie
        var zufall: UInt64 = 12345
        func rnd(_ n: Int) -> Int { zufall = zufall &* 6364136223846793005 &+ 1442695040888963407; return Int((zufall >> 33) % UInt64(n)) }
        func beschr(_ g: Gestaltung) -> String {
            "\(g.kaestchen)|\(g.zitate)|\(g.codebloecke)|\(g.punkte)|\(g.kopfEnde)|" + g.bildreihen.map { $0.elemente.map { "\($0.voll)\($0.zeile)\($0.alt)\($0.unterschrift)\($0.stufe)\($0.pfad)\($0.aktiv)" }.joined(separator: ",") }.joined(separator: ";")
        }
        var fehler = 0
        Hervorhebung.teilErfolge = 0
        let ops = ["tippen", "loeschen", "zaun+", "zaun-", "bild", "tabelle", "enter", "kopf#", "aufgabe", "zaunzeile+", "bildweg", "zaun-ende"]
        for i in 0..<200 {
            let ns = tv.string as NSString
            let zeilen = ns.length
            let pos = rnd(zeilen)
            let zl = ns.lineRange(for: NSRange(location: pos, length: 0))
            let op = ops[rnd(ops.count)]
            var r = NSRange(location: pos, length: 0), neu = ""
            switch op {
            case "tippen": neu = "y"
            case "loeschen": r = NSRange(location: pos, length: min(1 + rnd(3), ns.length - pos))
            case "zaun+": r = NSRange(location: zl.location, length: 0); neu = "```\n"
            case "zaun-", "zaun-ende":
                let ab = rnd(2) == 0 ? pos : 0
                var treffer = ns.range(of: "```", options: [], range: NSRange(location: ab, length: ns.length - ab))
                if treffer.location == NSNotFound { treffer = ns.range(of: "```") }
                r = ns.lineRange(for: treffer)
            case "bild", "bildweg":
                if op == "bildweg", let b = tv.gestaltung.bildreihen.randomElement() { r = b.elemente[rnd(b.elemente.count)].voll } else { r = NSRange(location: zl.location, length: 0); neu = "![x](bilder/bild.png)\n" }
            case "tabelle": r = NSRange(location: zl.location, length: 0); neu = "| a | b |\n"
            case "enter": neu = "\n"
            case "kopf#": r = NSRange(location: zl.location, length: 0); neu = "## "
            case "aufgabe": r = NSRange(location: zl.location, length: 0); neu = "- [ ] "
            default: r = NSRange(location: zl.location, length: 0); neu = "```\n"
            }
            if i % 3 == 0 { tv.setSelectedRange(NSRange(location: min(r.location, ns.length), length: 0)) }
            tv.setSelectedRange(NSRange(location: min(r.location, ns.length), length: 0))
            tv.insertText(neu, replacementRange: r)
            let kopie = NSTextStorage(string: tv.string)
            let gv = Hervorhebung.anwenden(kopie, auswahl: tv.selectedRange())
            let ist = tv.textStorage!
            if beschr(gv) != beschr(tv.gestaltung) { print("FEHLER Liste abweichend nach Schritt \(i) (\(op))"); fehler += 1; break }
            if !ist.isEqual(to: kopie) {
                let n = (tv.string as NSString).length
                var k = 0
                while k < n, (ist.attributes(at: k, effectiveRange: nil) as NSDictionary).isEqual(to: kopie.attributes(at: k, effectiveRange: nil)) { k += 1 }
                let z = (tv.string as NSString).lineRange(for: NSRange(location: min(k, n - 1), length: 0))
                print("FEHLER Attribute abweichend nach Schritt \(i) (\(op)) bei \(k): \((tv.string as NSString).substring(with: z).debugDescription)"); fehler += 1; break
            }
        }
        print(fehler == 0 ? "Vergleich Teil/voll: 200 Änderungen OK, davon \(Hervorhebung.teilErfolge) nur Teil-Gestaltung" : "FEHLER Vergleich")
        exit(fehler == 0 ? 0 : 1)
    }
}
