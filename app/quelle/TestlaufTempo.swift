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
        let lang = Tresor.wurzel.appendingPathComponent("Lang.md")   // über die App öffnen: direkt gesetzter Text kostet je Taste ein Mehrfaches
        try? s.write(to: lang, atomically: true, encoding: .utf8)
        a.heft.neuLesen(); a.heft.oeffne(lang)
        guard await t.bis(5, { tv.string == s }) else { print("FEHLER lange Seite nicht geladen"); exit(1) }
        await t.warte(0.5)
        print("Zeilen:", s.split(separator: "\n", omittingEmptySubsequences: false).count)
        tv.setSelectedRange(NSRange(location: (s as NSString).length / 2, length: 0))
        // Wie beim Schreiben: Cursor im Bild, Luft zwischen den Tasten. Sonst läuft rueckeNach() bei jeder Taste mit und verfälscht den Wert
        tv.scrollRangeToVisible(tv.selectedRange()); await t.warte(0.5)
        var gerueckt = 0
        var ms: [Double] = []
        Zeit.summe = [:]
        for _ in 0..<50 {
            let t0 = DispatchTime.now().uptimeNanoseconds
            tv.undoManager?.beginUndoGrouping()
            tv.insertText("x", replacementRange: tv.selectedRange())
            tv.undoManager?.endUndoGrouping()
            ms.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
            if tv.leben.nachruecker != nil { gerueckt += 1 }
            await t.warte(0.03)
        }
        ms.sort()
        for (k, v) in Zeit.summe.sorted(by: { $0.key < $1.key }) { print(String(format: "  %@: %.1f ms je Taste", k, v / 50)) }
        print(String(format: "tempo: Median %.1f ms, Max %.1f ms", ms[25], ms[49]), "davon \(gerueckt) mit Nachrücken")
        var wege: [Double] = []
        for i in 0..<40 {
            let t0 = DispatchTime.now().uptimeNanoseconds
            tv.setSelectedRange(NSRange(location: (s as NSString).length / 2 + i * 60, length: 0))
            wege.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
        }
        wege.sort(); print(String(format: "Cursor in andere Zeile: Median %.1f ms, Max %.1f ms", wege[20], wege[39]))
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
        // Nur Cursor/Auswahl gewandert: muss ebenfalls dasselbe ergeben wie volles Gestalten
        var wandern = 0
        for i in 0..<300 {
            let n = (tv.string as NSString).length
            let ort = i % 2 == 0 ? rnd(n + 1) : min(n, NSMaxRange((tv.string as NSString).paragraphRange(for: NSRange(location: tv.selectedRange().location, length: 0))))
            tv.setSelectedRange(NSRange(location: ort, length: i % 5 == 0 ? min(rnd(200), n - ort) : 0))
            let kopie = NSTextStorage(string: tv.string)
            let gv = Hervorhebung.anwenden(kopie, auswahl: tv.selectedRange())
            if beschr(gv) != beschr(tv.gestaltung) || "\(gv.tabellen)\(gv.linien)" != "\(tv.gestaltung.tabellen)\(tv.gestaltung.linien)" || gv.hinweise.map({ "\($0.ganz)" }) != tv.gestaltung.hinweise.map({ "\($0.ganz)" }) || !tv.textStorage!.isEqual(to: kopie) { print("FEHLER Auswahl Schritt \(i) bei \(tv.selectedRange())"); wandern += 1; break }
        }
        if wandern == 0 { print("Vergleich Auswahl/voll: 300 Bewegungen OK") }
        exit(fehler + wandern == 0 ? 0 : 1)
    }
}
