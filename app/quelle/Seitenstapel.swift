// Die gerenderten A4-Seiten untereinander, mit Rollen. Meldet die Seite, die gerade oben im Blick ist.
import SwiftUI
import AppKit

/// Eine gesetzte A4-Seite. Das PNG bleibt gepackt (ca. 0,2 MB); entpackt (4,5 MB) wird nur, was im Blick oder daneben liegt.
final class A4Seite {
    let kennung: String, png: Data
    var bild: CGImage?
    init(_ kennung: String, _ png: Data) { self.kennung = kennung; self.png = png }

    /// Im Farbraum des Bildschirms gemalt: sonst rechnet Core Animation jede Seite auf dem Hauptthread um, mitten im Wechsel.
    nonisolated static func entpackt(_ png: Data, _ raum: CGColorSpace?) -> CGImage? {
        guard let q = CGImageSourceCreateWithData(png as CFData, nil), let cg = CGImageSourceCreateImageAtIndex(q, 0, nil) else { return nil }
        guard let c = flaeche(cg, raum) else { return cg }
        return c.makeImage() ?? cg
    }
    nonisolated static func flaeche(_ cg: CGImage, _ raum: CGColorSpace?) -> CGContext? {
        let r = [raum, cg.colorSpace].compactMap { $0 }.first { $0.model == .rgb } ?? CGColorSpaceCreateDeviceRGB()
        let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0, space: r,
                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        c?.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return c
    }
}

/// Zeigt eine Seite direkt als Ebeneninhalt; weiß, bis sie entpackt ist.
final class A4Ansicht: NSView {
    var bild: CGImage? { didSet { if bild !== oldValue { needsDisplay = true } } }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = bild; layer?.backgroundColor = .white }
}

final class Stapel: NSView {
    override var isFlipped: Bool { true }
    var bilder: [A4Seite] = [] { didSet { needsLayout = true; zeige() } }
    /// Nur die Seiten im Blick und je eine daneben haben eine Ansicht: eine Arbeit mit 200 Seiten rollt wie eine mit fünf.
    private var views: [Int: A4Ansicht] = [:]
    private var entpacktGerade = false
    /// Markierter Block: Seite (ab 1) und Rechteck als Anteil der Seite (von oben links).
    var marke: (seite: Int, rect: NSRect)? { didSet { if marke?.seite != oldValue?.seite || marke?.rect != oldValue?.rect { gemalt = nil; zeige() } } }
    private var gemalt: (blatt: A4Seite, bild: CGImage)?   // die Seite mit der Marke

    private func rahmen(_ i: Int) -> NSRect {
        let w = max(1, bounds.width - 2 * Self.rand), h = w * 297 / 210
        return NSRect(x: Self.rand, y: Self.rand + CGFloat(i) * (h + Self.rand), width: w, height: h)
    }

    /// Ansichten und entpackte Bilder dem Ausschnitt nachführen. Läuft bei jedem Rollschritt, tut meist nichts.
    func zeige() {
        guard !bilder.isEmpty, let sicht = enclosingScrollView?.contentView.bounds, sicht.height > 0 else {
            views.values.forEach { $0.removeFromSuperview() }; views = [:]; return
        }
        let schritt = seitenhoehe + Self.rand, letzte = bilder.count - 1
        let a = min(letzte, max(0, Int(sicht.minY / schritt) - 1)), b = min(letzte, max(a, Int(sicht.maxY / schritt) + 1))
        var frei: [A4Ansicht] = []
        for (i, v) in views where i < a || i > b { views[i] = nil; frei.append(v) }
        for i in a...b {
            let v = views[i] ?? frei.popLast() ?? neueAnsicht()
            if views[i] !== v {
                views[i] = v
                setze(v, i)
            }
            v.bild = bild(i)
        }
        frei.forEach { $0.removeFromSuperview() }
        for (i, s) in bilder.enumerated() where s.bild != nil && (i < a - 1 || i > b + 1) { s.bild = nil }
        entpacke(a...b, mitte: Int(sicht.midY / schritt))
    }

    private func neueAnsicht() -> A4Ansicht {
        let v = A4Ansicht()
        v.wantsLayer = true; v.layerContentsRedrawPolicy = .onSetNeedsDisplay
        v.layer?.shadowColor = NSColor.black.cgColor; v.layer?.shadowOpacity = 0.6; v.layer?.shadowRadius = 14; v.layer?.shadowOffset = CGSize(width: 0, height: -4)
        v.setAccessibilityElement(true); v.setAccessibilityRole(.image)
        addSubview(v)
        return v
    }

    private func setze(_ v: A4Ansicht, _ i: Int) {
        v.frame = rahmen(i)
        v.layer?.shadowPath = CGPath(rect: v.bounds, transform: nil)   // sonst rechnet der Bildschirm die Schattenform je Bild aus
    }

    /// Immer nur eine Seite zur Zeit, die nächste an der Mitte zuerst; was inzwischen vorbeigerollt ist, kommt gar nicht erst dran.
    private func entpacke(_ r: ClosedRange<Int>, mitte: Int) {
        guard !entpacktGerade, let i = r.filter({ bilder[$0].bild == nil && !bilder[$0].png.isEmpty }).min(by: { abs($0 - mitte) < abs($1 - mitte) }) else { return }
        entpacktGerade = true
        let s = bilder[i], png = s.png, raum = window?.colorSpace?.cgColorSpace
        Task {
            s.bild = await Task.detached(priority: .userInitiated) { A4Seite.entpackt(png, raum) }.value ?? Self.leer
            entpacktGerade = false
            zeige()
        }
    }
    /// Unlesbares PNG: eine weiße Seite, nicht endlos neu versuchen.
    private static let leer = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)?.makeImage()

    /// Hellgrau (#ebebeb) per Multiplizieren in die Seite gemalt: Text bleibt stehen.
    private func bild(_ i: Int) -> CGImage? {
        guard let o = bilder[i].bild, let m = marke, m.seite == i + 1 else { return bilder[i].bild }
        if gemalt?.blatt !== bilder[i] { gemalt = (bilder[i], Self.markiert(o, Self.eng(m.rect, in: o), breite: 595)) }
        return gemalt?.bild
    }
    /// Einmal in die vollen Pixel gemalt: als Zeichenblock liefe das in jedem Bild einer Größenänderung neu. `breite`: Seite in Punkten.
    static func markiert(_ cg: CGImage, _ eng: NSRect, breite: CGFloat) -> CGImage {
        guard let c = A4Seite.flaeche(cg, cg.colorSpace) else { return cg }
        let w = CGFloat(cg.width), h = CGFloat(cg.height), k = w / max(1, breite)
        c.setBlendMode(.multiply); c.setFillColor(CGColor(gray: 0.92, alpha: 1))
        c.addPath(CGPath(roundedRect: CGRect(x: eng.minX * w, y: (1 - eng.maxY) * h, width: eng.width * w, height: eng.height * h).insetBy(dx: -4 * k, dy: -3 * k), cornerWidth: 2 * k, cornerHeight: 2 * k, transform: nil))
        c.fillPath()
        return c.makeImage() ?? cg
    }
    /// Kern liefert nur Blockanfang und -ende grob: auf die tatsächlich bedruckten Pixel im Rechteck zuschneiden.
    static func eng(_ r: NSRect, in cg: CGImage) -> NSRect {
        guard let d = cg.dataProvider?.data, let p = CFDataGetBytePtr(d), cg.bitsPerPixel >= 24 else { return r }
        let w = cg.width, h = cg.height, bpr = cg.bytesPerRow, bpp = cg.bitsPerPixel / 8
        let xa = max(0, Int(r.minX * CGFloat(w))), xb = min(w, Int(r.maxX * CGFloat(w)))
        let ya = max(0, Int(r.minY * CGFloat(h))), yb = min(h, Int(r.maxY * CGFloat(h)))
        var x0 = xb, x1 = xa, y0 = yb, y1 = ya
        for y in ya..<yb { for x in xa..<xb {
            let o = y * bpr + x * bpp
            if Int(p[o]) + Int(p[o + 1]) + Int(p[o + 2]) < 600 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
        } }
        guard x1 >= x0, y1 >= y0 else { return r }
        return NSRect(x: CGFloat(x0) / CGFloat(w), y: CGFloat(y0) / CGFloat(h), width: CGFloat(x1 - x0 + 1) / CGFloat(w), height: CGFloat(y1 - y0 + 1) / CGFloat(h))
    }
    static let rand: CGFloat = 24
    var seitenhoehe: CGFloat { max(1, (bounds.width - 2 * Self.rand)) * 297 / 210 }

    override func layout() {
        super.layout()
        for (i, v) in views { setze(v, i) }
        messe()
        zeige()
        nachLayout?()
    }
    var nachLayout: (() -> Void)?
    func messe() {
        let gesamt = Self.rand + CGFloat(bilder.count) * (seitenhoehe + Self.rand)
        if abs(frame.height - gesamt) > 0.5 { setFrameSize(NSSize(width: frame.width, height: max(gesamt, superview?.bounds.height ?? 0))) }
    }
}

struct Seitenstapel: NSViewRepresentable {
    @ObservedObject var m: Heft

    func makeCoordinator() -> Koordinator { Koordinator(m) }

    func makeNSView(context: Context) -> NSScrollView {
        let s = NSScrollView()
        let st = Stapel()
        st.autoresizingMask = .width
        s.documentView = st
        s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        s.contentView.postsBoundsChangedNotifications = true
        s.contentView.postsFrameChangedNotifications = true   // höheres Fenster ohne Rollen: weitere Seiten kommen in den Blick
        context.coordinator.stapel = st; context.coordinator.rolle = s
        st.nachLayout = { [weak k = context.coordinator] in if k?.wartet == true { k?.markiere() } }
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Koordinator.gerollt), name: NSView.boundsDidChangeNotification, object: s.contentView)
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Koordinator.gerollt), name: NSView.frameDidChangeNotification, object: s.contentView)
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let st = context.coordinator.stapel else { return }
        if st.bilder.count != m.vorschau.bilder.count || zip(st.bilder, m.vorschau.bilder).contains(where: { $0 !== $1 }) {
            st.bilder = m.vorschau.bilder
            context.coordinator.markiere()
        }
    }

    final class Koordinator: NSObject {
        let m: Heft
        weak var stapel: Stapel?
        weak var rolle: NSScrollView?
        private var letzter = -1
        fileprivate var wartet = false   // Sprung zum Block steht noch aus: das Fach hat noch keine Größe
        init(_ m: Heft) {
            self.m = m
            super.init()
            Markierung.eins.geaendert = { [weak self] in self?.markiere() }
        }

        /// Block unter dem Cursor markieren; zu ihm rollen, wenn es ein anderer Block ist und er nicht im Blick liegt.
        func markiere() {
            guard let s = stapel, let r = rolle, let b = Markierung.eins.aktuell, b.seite <= s.bilder.count else { stapel?.marke = nil; return }
            s.marke = (b.seite, NSRect(x: b.x0 / b.breite, y: b.y0 / b.hoehe, width: (b.x1 - b.x0) / b.breite, height: (b.y1 - b.y0) / b.hoehe))
            guard b.von != letzter else { wartet = false; return }
            wartet = r.contentView.bounds.height <= 0 || s.bounds.width <= 2 * Stapel.rand
            if wartet { return }
            s.messe()   // Seiten und Blockliste kommen zusammen, das Layout erst danach
            letzter = b.von
            let h = s.seitenhoehe, y = Stapel.rand + CGFloat(b.seite - 1) * (h + Stapel.rand) + CGFloat(b.y0 / b.hoehe) * h
            let sicht = r.contentView.bounds
            if y < sicht.minY + 20 || y > sicht.maxY - 80 {
                let ziel = max(0, min(y - sicht.height / 3, s.frame.height - sicht.height))
                r.contentView.scroll(to: NSPoint(x: 0, y: ziel)); r.reflectScrolledClipView(r.contentView)
            }
        }
        @objc func gerollt() {
            guard let s = stapel, let r = rolle, s.bilder.count > 0 else { return }
            s.zeige()
            let h = s.seitenhoehe + Stapel.rand
            let i = min(s.bilder.count - 1, max(0, Int((r.contentView.bounds.minY + r.contentView.bounds.height / 3) / h)))
            if m.aktuelleSeite != i + 1 { DispatchQueue.main.async { self.m.aktuelleSeite = i + 1 } }
        }
    }
}
