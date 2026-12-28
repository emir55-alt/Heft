// HEFT_TEST=1: Bilder (schreiben.png, seiten.png) nach HEFT_OUT. HEFT_TEST=sichern: Sicher-Test auf einem Wegwerf-Tresor (HEFT_ROOT).
// Das Fenster liegt außerhalb des Bildschirms, nichts wird aktiviert.
import AppKit

final class Testlauf {
    let app: App
    init(_ a: App) { app = a }
    var m: Heft { app.heft }
    let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HEFT_OUT"] ?? FileManager.default.currentDirectoryPath)

    func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    func bis(_ s: Double, _ f: () -> Bool) async -> Bool { var t = 0.0; while t < s { if f() { return true }; await warte(0.1); t += 0.1 }; return f() }

    func bild(_ name: String) {
        guard let v = app.fenster.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        app.fenster.displayIfNeeded()
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name))
    }

    /// Fensterbild mit dem Overlay an seinem aktuellen Rahmen (NSHostingView zeichnet fremde Unteransichten nicht mit).
    func bildMitOverlay(_ name: String, _ o: NSView) {
        bild(name)
        guard let cv = app.fenster.contentView, let rep = o.bitmapImageRepForCachingDisplay(in: o.bounds), let basis = NSBitmapImageRep(data: try! Data(contentsOf: out.appendingPathComponent(name))) else { return }
        o.cacheDisplay(in: o.bounds, to: rep)
        let sc = CGFloat(basis.pixelsWide) / cv.bounds.width
        let ziel = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: basis.pixelsWide, pixelsHigh: basis.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: ziel)
        NSImage(data: basis.representation(using: .png, properties: [:])!)!.draw(in: NSRect(x: 0, y: 0, width: basis.pixelsWide, height: basis.pixelsHigh))
        let ov = NSImage(size: o.bounds.size); ov.addRepresentation(rep)
        let y = cv.isFlipped ? cv.bounds.height - o.frame.maxY : o.frame.minY
        ov.draw(in: NSRect(x: o.frame.minX * sc, y: y * sc, width: o.frame.width * sc, height: o.frame.height * sc))
        NSGraphicsContext.restoreGraphicsState()
        try? ziel.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name))
    }

    func suche(_ ks: [Knoten], _ n: String) -> Knoten? {
        for k in ks { if k.name == n { return k }; if let r = suche(k.kinder, n) { return r } }
        return nil
    }

    func los() async {
        await warte(0.8)
        if ProcessInfo.processInfo.environment["HEFT_TEST"] == "sichern" { await sichern() } else { await bilder() }
        exit(0)
    }

    func bilder() async {
        if let k = suche(m.baum, "Beispielseite") { m.waehle(k) }
        await warte(1)
        if let tv = findeText(app.fenster.contentView!) { tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)) }
        await warte(0.5)
        bild("schreiben.png")
        m.modus = .seiten
        _ = await bis(15) { !m.vorschau.bilder.isEmpty }
        await warte(1)
        bild("seiten.png")
        print((m.aktuelleSeite == 2 ? "OK    " : "FEHLER ") + "Vorschau rollt beim Öffnen zur Seite mit dem Cursor")
        print("seiten: \(m.vorschau.bilder.count), fehler: \(m.vorschau.fehler ?? "-")")
    }

    func sichern() async {
        var ok = true
        func pruefe(_ t: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + t); if !b { ok = false } }
        guard let k = suche(m.baum, "Beispielseite"), let tv = findeText(app.fenster.contentView!) else { print("FEHLER keine Seite oder Textansicht"); return }
        m.waehle(k)
        await warte(0.5)
        let url = k.url
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("\n\n- [ ] Test ä ö ü ß\n> Zitat\n", replacementRange: tv.selectedRange())
        pruefe("ungesichert nach Tippen", m.ungesichert)
        await warte(0.5)
        pruefe("nach 0,5 s noch nicht gesichert", (try? String(contentsOf: url, encoding: .utf8)) != tv.string)
        await warte(1.0)
        pruefe("nach 1,5 s steht der Text auf der Platte, identisch", (try? Data(contentsOf: url)) == Data(tv.string.utf8))
        pruefe("Punkt weg nach Sichern", !m.ungesichert)
        // Kästchen anklicken
        let s = tv.string as NSString
        if let kasten = tv.gestaltung.kaestchen.last { tv.umschalten(kasten); pruefe("Kästchen umgeschaltet", s.length == (tv.string as NSString).length && tv.string.contains("- [x] Test")) }
        await warte(1.3)
        pruefe("Umschalten gesichert", (try? String(contentsOf: url, encoding: .utf8))?.contains("- [x] Test ä ö ü ß") == true)
        // Finder-Änderung
        try? "x".write(to: url.deletingLastPathComponent().appendingPathComponent("Extern.md"), atomically: true, encoding: .utf8)
        pruefe("Datei von außen erscheint in der Seitenleiste", await bis(4) { suche(m.baum, "Extern") != nil })
        // Neue Seite
        m.neueSeite(); m.blattTitel = "Unbenannt"; m.blattAnlegen()
        pruefe("Neue Seite Unbenannt.md", FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent("Unbenannt.md").path))
        // PDF
        m.oeffne(url)
        m.pdfSichern()
        let pdf = url.deletingLastPathComponent().appendingPathComponent("PDF/Beispielseite.pdf")
        pruefe("PDF-Knopf läuft", m.pdf == .laeuft)
        _ = await bis(15) { FileManager.default.fileExists(atPath: pdf.path) }
        _ = await bis(3) { m.pdf == .ruhe }
        pruefe("PDF liegt in PDF/", FileManager.default.fileExists(atPath: pdf.path))
        pruefe("PDF/ ist in der Seitenleiste ausgeblendet", suche(m.baum, "Beispielseite")?.kinder.isEmpty != false && suche(m.baum, "PDF") == nil)
        if !(await kopfTests()) { ok = false }
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
    }

    func findeText(_ v: NSView) -> Textansicht? {
        if let t = v as? Textansicht { return t }
        for s in v.subviews { if let t = findeText(s) { return t } }
        return nil
    }
}
