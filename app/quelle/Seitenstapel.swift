// Die gerenderten A4-Seiten untereinander, mit Rollen. Meldet die Seite, die gerade oben im Blick ist.
import SwiftUI
import AppKit

final class Stapel: NSView {
    override var isFlipped: Bool { true }
    var bilder: [NSImage] = [] { didSet { views.forEach { $0.removeFromSuperview() }; views = bilder.map { b in
        let v = NSImageView(image: b); v.imageScaling = .scaleProportionallyUpOrDown; v.wantsLayer = true
        v.layer?.shadowColor = NSColor.black.cgColor; v.layer?.shadowOpacity = 0.6; v.layer?.shadowRadius = 14; v.layer?.shadowOffset = CGSize(width: 0, height: -4)
        addSubview(v); return v }; zeichneMarke(); needsLayout = true } }
    private var views: [NSImageView] = []
    /// Markierter Block: Seite (ab 1) und Rechteck als Anteil der Seite (von oben links).
    var marke: (seite: Int, rect: NSRect)? { didSet { zeichneMarke() } }

    /// Hellgrau (#ebebeb) per Multiplizieren in die Seite gemalt: Text bleibt stehen.
    private func zeichneMarke() {
        for (i, v) in views.enumerated() {
            guard i < bilder.count else { continue }
            guard let m = marke, m.seite == i + 1 else { v.image = bilder[i]; continue }
            let o = bilder[i], eng = Self.eng(m.rect, in: o)
            v.image = Self.markiert(o, eng)
        }
    }
    /// Einmal in die vollen Pixel gemalt: als Zeichenblock (NSImage mit Handler) liefe das in jedem Bild einer Größenänderung neu.
    static func markiert(_ o: NSImage, _ eng: NSRect) -> NSImage {
        guard let cg = o.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0, space: cg.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return o }
        let w = CGFloat(cg.width), h = CGFloat(cg.height), k = w / max(1, o.size.width)
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.setBlendMode(.multiply); c.setFillColor(CGColor(gray: 0.92, alpha: 1))
        c.addPath(CGPath(roundedRect: CGRect(x: eng.minX * w, y: (1 - eng.maxY) * h, width: eng.width * w, height: eng.height * h).insetBy(dx: -4 * k, dy: -3 * k), cornerWidth: 2 * k, cornerHeight: 2 * k, transform: nil))
        c.fillPath()
        return c.makeImage().map { NSImage(cgImage: $0, size: o.size) } ?? o
    }
    /// Kern liefert nur Blockanfang und -ende grob: auf die tatsächlich bedruckten Pixel im Rechteck zuschneiden.
    static func eng(_ r: NSRect, in img: NSImage) -> NSRect {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let d = cg.dataProvider?.data, let p = CFDataGetBytePtr(d), cg.bitsPerPixel >= 24 else { return r }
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
        let w = max(1, bounds.width - 2 * Self.rand), h = w * 297 / 210
        for (i, v) in views.enumerated() { v.frame = NSRect(x: Self.rand, y: Self.rand + CGFloat(i) * (h + Self.rand), width: w, height: h); v.layer?.shadowPath = CGPath(rect: v.bounds, transform: nil) }   // sonst rechnet der Bildschirm die Schattenform je Bild aus
        let gesamt = Self.rand + CGFloat(views.count) * (h + Self.rand)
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
        context.coordinator.stapel = st; context.coordinator.rolle = s
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Koordinator.gerollt), name: NSView.boundsDidChangeNotification, object: s.contentView)
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let st = context.coordinator.stapel else { return }
        if st.bilder.count != m.vorschau.bilder.count || zip(st.bilder, m.vorschau.bilder).contains(where: { $0 !== $1 }) {
            st.bilder = m.vorschau.bilder
            if let u = m.seite { Markierung.eins.laden(seite: u, text: m.text) }
        }
    }

    final class Koordinator: NSObject {
        let m: Heft
        weak var stapel: Stapel?
        weak var rolle: NSScrollView?
        private var letzter = -1
        init(_ m: Heft) {
            self.m = m
            super.init()
            Markierung.eins.geaendert = { [weak self] in self?.markiere() }
        }

        /// Block unter dem Cursor markieren; zu ihm rollen, wenn es ein anderer Block ist und er nicht im Blick liegt.
        func markiere() {
            guard let s = stapel, let r = rolle, let b = Markierung.eins.aktuell, b.seite <= s.bilder.count else { stapel?.marke = nil; return }
            s.marke = (b.seite, NSRect(x: b.x0 / b.breite, y: b.y0 / b.hoehe, width: (b.x1 - b.x0) / b.breite, height: (b.y1 - b.y0) / b.hoehe))
            guard b.von != letzter else { return }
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
            let h = s.seitenhoehe + Stapel.rand
            let i = min(s.bilder.count - 1, max(0, Int((r.contentView.bounds.minY + r.contentView.bounds.height / 3) / h)))
            if m.aktuelleSeite != i + 1 { DispatchQueue.main.async { self.m.aktuelleSeite = i + 1 } }
        }
    }
}
