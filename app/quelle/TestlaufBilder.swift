// HEFT_TEST=bilder: Einfügen aus der Zwischenablage, Stufe per Leiste, Undo, Reihe; Bild bilder.png nach HEFT_OUT.
// Immer mit Wegwerf-Tresor starten (HEFT_ROOT=$(mktemp -d)). Die Zwischenablage des Nutzers wird nicht berührt (eigenes Pasteboard).
import AppKit

enum TestlaufBilder {
    static func testbild(_ w: CGFloat, _ h: CGFloat, _ farbe: NSColor, _ text: String) -> Data {
        let b = NSImage(size: NSSize(width: w, height: h))
        b.lockFocus()
        NSGradient(starting: farbe, ending: farbe.blended(withFraction: 0.6, of: .black)!)!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
        (text as NSString).draw(at: NSPoint(x: 24, y: h / 2 - 40), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 80), .foregroundColor: NSColor.white])
        b.unlockFocus()
        return Bilder.png(b.tiffRepresentation!)!
    }

    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "bilder" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Seite oder Textansicht"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let fm = FileManager.default
        let ordner = k.url.deletingLastPathComponent().appendingPathComponent("bilder")
        tv.window?.makeFirstResponder(tv)
        let h = (tv.string as NSString).range(of: "# Alle Blockarten")
        tv.setSelectedRange(NSRange(location: NSMaxRange(h), length: 0))

        // 1. Zwischenablage (eigenes Pasteboard, nicht die des Nutzers)
        let pb = NSPasteboard(name: NSPasteboard.Name("heft-test-\(UUID().uuidString)"))
        pb.clearContents()
        pb.setData(NSImage(data: testbild(1200, 800, .systemBlue, "Screenshot"))!.tiffRepresentation!, forType: .tiff)
        pruefe("Zwischenablage-Bild wird erkannt", tv.bildAusZwischenablage(pb))
        let name = "Beispielseite-1.png"
        pruefe("Datei bilder/\(name) liegt da und ist PNG", (try? Data(contentsOf: ordner.appendingPathComponent(name)))?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        let zeile = "![|voll](bilder/\(name))"
        pruefe("Markdown-Zeile steht als eigene Zeile", tv.string.contains("\n" + zeile + "\n"))
        pruefe("Bild als Reihe aus einem Element erkannt", tv.gestaltung.bildreihen.first?.elemente.count == 1)
        pb.clearContents(); pb.setString("nur Text", forType: .string)
        pruefe("Text in der Zwischenablage wird nicht als Bild genommen", !tv.bildAusZwischenablage(pb))
        await t.warte(0.2)

        // 2. Stufe per Leiste, Undo
        guard let ort = tv.gestaltung.bildreihen.first?.elemente.first?.zeile.location else { print("FEHLER kein Bild"); exit(1) }
        let um = tv.undoManager!
        while um.groupingLevel > 0 { um.endUndoGrouping() }; um.groupsByEvent = false   // headless: kein Event-Ende, das die Gruppen trennt
        um.beginUndoGrouping(); tv.setzeStufe(ort, "halb"); um.endUndoGrouping()
        pruefe("Stufe halb steht im Text", tv.string.contains("![|halb](bilder/\(name))"))
        await t.warte(0.2)
        tv.undoManager?.undo()
        pruefe("Undo bringt |voll zurück", tv.string.contains(zeile) && !tv.string.contains("|halb"))
        await t.warte(0.2)
        tv.undoManager?.redo()
        pruefe("Redo: wieder halb", tv.string.contains("![|halb]("))
        await t.warte(0.2)
        um.groupsByEvent = true; um.beginUndoGrouping()   // wie im Betrieb: offene Gruppe
        pruefe("Markdown der Bildzeile ist versteckt (Cursor woanders)", {
            let l = (tv.string as NSString).range(of: "![|halb]")
            return tv.textStorage?.attribute(.foregroundColor, at: l.location, effectiveRange: nil) as? NSColor == .clear
        }())

        // 3. Zwei Dateien (Drop) = Reihe, Name zählt hoch
        let tmp = fm.temporaryDirectory.appendingPathComponent("heft-bildtest-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try? testbild(900, 900, .systemOrange, "B").write(to: tmp.appendingPathComponent("b.png"))
        try? testbild(600, 900, .systemGreen, "C").write(to: tmp.appendingPathComponent("c.png"))
        let z = tv.bildEinfuegen([.datei(tmp.appendingPathComponent("b.png")), .datei(tmp.appendingPathComponent("c.png"))])
        pruefe("zwei Zeilen Beispielseite-2 und -3", z == ["![|voll](bilder/Beispielseite-2.png)", "![|voll](bilder/Beispielseite-3.png)"])
        pruefe("Zeilen stehen direkt untereinander, durch Leerzeile vom Bild darüber getrennt", tv.string.contains("![|halb](bilder/\(name))\n\n" + z.joined(separator: "\n") + "\n"))
        pruefe("zwei Reihen: Einzelbild und Reihe aus 2", tv.gestaltung.bildreihen.map(\.elemente.count) == [1, 2, 1])
        // Schmaleres Fenster: nur den Bildplatz nachziehen muss dasselbe ergeben wie alles neu gestalten
        let breit = Bilder.breite, teil = NSTextStorage(attributedString: tv.textStorage!), alles = NSTextStorage(attributedString: tv.textStorage!)
        Bilder.breite = breit * 0.6
        Hervorhebung.bildplatz(teil, tv.gestaltung); _ = Hervorhebung.anwenden(alles, auswahl: tv.selectedRange())
        Bilder.breite = breit
        pruefe("Schmaler: Bildplatz allein nachgezogen = ganz neu gestaltet", teil.isEqual(to: alles) && !teil.isEqual(to: tv.textStorage!))
        for (alt, neu) in [("![|voll](bilder/Beispielseite-2", "![Apfel|voll](bilder/Beispielseite-2"), ("![|voll](bilder/Beispielseite-3", "![Birne|voll](bilder/Beispielseite-3"), ("![|halb](", "![Ein Screenshot|halb](")] {
            let r = (tv.string as NSString).range(of: alt)
            if tv.shouldChangeText(in: r, replacementString: neu) { tv.replaceCharacters(in: r, with: neu); tv.didChangeText() }
        }
        await t.warte(0.4)
        // Cursor nach unten, Bildzeilen bleiben versteckt; Einzelbild gewählt, damit Rand und Leiste im Bild sind
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        await t.warte(0.3)
        tv.gewaehlt = ort; tv.needsDisplay = true
        tv.scroll(NSPoint(x: 0, y: 480))
        await t.warte(0.4)
        t.bild("bilder.png")
        pruefe("Kern-Test: Datei auf Platte erst nach Sichern (kein Zwang), Text enthält alle drei Bilder", ["-1", "-2", "-3"].allSatisfy { tv.string.contains("Beispielseite\($0).png") })
        // 4. Verkleinern (4000x3000) und Bild löschen + Undo
        let gro = tmp.appendingPathComponent("gross.png"); try? testbild(4000, 3000, .systemPink, "G").write(to: gro)
        let zg = tv.bildEinfuegen([.datei(gro)])
        let gu = ordner.appendingPathComponent(zg.first.flatMap { $0.components(separatedBy: "bilder/").last?.dropLast(1) }.map(String.init) ?? "")
        let gi = NSImage(contentsOf: gu).flatMap { $0.representations.first }
        pruefe("4000x3000 wird <= 2000 px", gi != nil && max(gi!.pixelsWide, gi!.pixelsHigh) <= 2000 && gi!.pixelsWide > 1000)
        let vor = tv.string
        guard let ge = tv.gestaltung.bildreihen.flatMap(\.elemente).first(where: { $0.pfad.hasSuffix(gu.lastPathComponent) }) else { print("FEHLER Bild nicht gefunden"); exit(1) }
        um.endUndoGrouping(); um.beginUndoGrouping()
        tv.gewaehlt = ge.zeile.location; tv.deleteBackward(nil)
        pruefe("Bild löschen entfernt die Zeile, Datei bleibt", !tv.string.contains(gu.lastPathComponent) && fm.fileExists(atPath: gu.path))
        um.endUndoGrouping(); um.undo()
        pruefe("Undo bringt die Bildzeile zurück", tv.string == vor)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
