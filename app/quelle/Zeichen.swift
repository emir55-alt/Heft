// Alle Symbole von Heft als eigene Striche: Raster 20 x 20 (y nach unten), Inhalt meist 2...18, runde Enden, kleine Radien,
// Wellen für Handschrift, hier und da ein offener Strich. Schlüssel sind die SF-Namen, damit die Aufrufer gleich bleiben.
import SwiftUI
import AppKit

struct Zeichen: View {
    let name: String, em: CGFloat
    init(_ name: String, _ em: CGFloat = 18) { self.name = name; self.em = em }
    var body: some View { Image(nsImage: Self.bild(name, em)).renderingMode(.template).accessibilityHidden(true) }

    private static var fertig: [String: NSImage] = [:]

    /// `em` = Kantenlänge in Punkt, der sichtbare Teil ist rund 4/5 davon. Ohne Farbe als Schablone. Kleine Größen behalten mindestens 1,1 pt Strich.
    static func bild(_ name: String, _ em: CGFloat = 18, _ farbe: NSColor? = nil) -> NSImage {
        let id = "\(name) \(em)"
        if farbe == nil, let b = fertig[id] { return b }
        let s = Stift(); s.zeichne(name)
        let b = NSImage(size: NSSize(width: em, height: em), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: em / 20, y: em / 20)
            c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(max(1.2, 1.1 * 20 / em))
            c.setStrokeColor((farbe ?? .black).cgColor); c.setFillColor((farbe ?? .black).cgColor)
            c.addPath(s.strich); c.strokePath()
            c.addPath(s.punkte); c.fillPath()
            return true
        }
        if farbe == nil { b.isTemplate = true; fertig[id] = b }
        return b
    }

    static func gibtEs(_ name: String) -> Bool { let s = Stift(); s.zeichne(name); return !s.strich.isEmpty }
}

private final class Stift {
    var strich = CGMutablePath(), punkte = CGMutablePath()
    typealias E = (x: CGFloat, y: CGFloat, r: CGFloat)

    // MARK: Werkzeug

    func linie(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) { strich.move(to: CGPoint(x: x1, y: y1)); strich.addLine(to: CGPoint(x: x2, y: y2)) }
    func kreis(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { strich.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    func punkt(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 0.85) { punkte.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    func kasten(_ x: CGFloat, _ y: CGFloat, _ b: CGFloat, _ h: CGFloat, _ r: CGFloat = 1.6) { zug([(x, y, r), (x + b, y, r), (x + b, y + h, r), (x, y + h, r)], zu: true) }
    /// Streckenzug mit Eckradien.
    func zug(_ p: [E], zu: Bool = false) {
        func q(_ e: E) -> CGPoint { CGPoint(x: e.x, y: e.y) }
        if zu { strich.move(to: CGPoint(x: (p[0].x + p[p.count - 1].x) / 2, y: (p[0].y + p[p.count - 1].y) / 2)) } else { strich.move(to: q(p[0])) }
        for i in (zu ? 0 : 1)..<p.count {
            if zu || i < p.count - 1 { strich.addArc(tangent1End: q(p[i]), tangent2End: q(p[(i + 1) % p.count]), radius: p[i].r) } else { strich.addLine(to: q(p[i])) }
        }
        if zu { strich.closeSubpath() }
    }
    /// Handschrift: ein halber, dann `n` ganze Bögen, dazwischen Spitzen.
    func welle(_ x: CGFloat, _ y: CGFloat, _ n: Int = 2, _ b: CGFloat = 2.6, _ h: CGFloat = 1.3) {
        strich.move(to: CGPoint(x: x, y: y + h)); strich.addQuadCurve(to: CGPoint(x: x + b / 2, y: y), control: CGPoint(x: x + b * 0.32, y: y + h))
        for i in 0..<n { let a = x + b / 2 + CGFloat(i) * b; strich.addQuadCurve(to: CGPoint(x: a + b, y: y), control: CGPoint(x: a + b / 2, y: y + 2 * h)) }
    }
    /// Verbindung zweier Kreise von Rand zu Rand.
    func steg(_ a: E, _ b: E) {
        let d = hypot(b.x - a.x, b.y - a.y), u = (b.x - a.x) / d, v = (b.y - a.y) / d
        linie(a.x + u * a.r, a.y + v * a.r, b.x - u * b.r, b.y - v * b.r)
    }
    func plus(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { linie(x - r, y, x + r, y); linie(x, y - r, x, y + r) }
    /// Dreht alles bisher Gezeichnete um die Mitte.
    func dreh(_ viertel: CGFloat) {
        var t = CGAffineTransform(translationX: 10, y: 10).rotated(by: viertel * .pi / 2).translatedBy(x: -10, y: -10)
        strich = strich.mutableCopy(using: &t)!
    }
    func kurve(_ c1: (CGFloat, CGFloat), _ c2: (CGFloat, CGFloat), _ z: (CGFloat, CGFloat)) {
        strich.addCurve(to: CGPoint(x: z.0, y: z.1), control1: CGPoint(x: c1.0, y: c1.1), control2: CGPoint(x: c2.0, y: c2.1))
    }
    func blatt() {
        zug([(4, 2.2, 1.6), (11.9, 2.2, 0.8), (16, 6.3, 0.8), (16, 17.8, 1.6), (4, 17.8, 1.6)], zu: true)
        zug([(11.4, 2.4, 0), (11.4, 6.8, 1.2), (15.8, 6.8, 0)])
    }
    func ordner() { zug([(5.2, 6.7, 0), (17.9, 6.7, 1.6), (17.9, 16.8, 1.6), (2.1, 16.8, 1.6), (2.1, 3.4, 1.6), (8.8, 3.4, 1.1), (10.5, 6.7, 0)]) }
    func pfeil() { linie(10, 16.6, 10, 3.6); zug([(4.9, 8.6, 0), (10, 3.5, 0), (15.1, 8.6, 0)]) }
    func pfeilAnLinie() { linie(10, 17.2, 10, 7.4); zug([(5.8, 11.5, 0), (10, 7.3, 0), (14.2, 11.5, 0)]); linie(3.6, 3.2, 16.4, 3.2) }
    func zeilen(_ x: (CGFloat) -> CGFloat) { for (y, b) in [(4.4, 14), (8.1, 9), (11.9, 14), (15.6, 6.5)] as [(CGFloat, CGFloat)] { linie(x(b), y, x(b) + b, y) } }
    func doppelt() { kasten(7, 7, 10.4, 10.4); zug([(4.2, 13, 0), (2.6, 13, 1.4), (2.6, 2.6, 1.6), (13, 2.6, 1.4), (13, 4.2, 0)]) }

    // MARK: Zeichen

    func zeichne(_ name: String) {
        switch name {
        case "sidebar.left": kasten(2.2, 3.6, 15.6, 12.8); linie(7, 3.6, 7, 16.4)
        case "magnifyingglass": kreis(8.6, 8.6, 6.4); linie(13.2, 13.2, 17.9, 17.9)
        case "doc.text": blatt(); welle(6.7, 11.6, 2, 2.8, 1.4)
        case "doc.richtext": kasten(3.6, 2.2, 12.8, 15.6); linie(6.8, 6.1, 10.8, 6.1); welle(6.7, 11.4, 2, 2.8, 1.4)
        case "arrow.down.doc": blatt(); linie(10, 8.6, 10, 14.6); zug([(7.4, 12, 0), (10, 14.6, 0), (12.6, 12, 0)])
        case "doc.badge.plus": blatt(); plus(10, 12.1, 2.6)
        case "doc.on.doc": doppelt()
        case "plus.square.on.square": doppelt(); plus(12.2, 12.2, 2.4)
        case "book.closed": kasten(3.6, 2.4, 12.8, 15.2); linie(6.9, 2.4, 6.9, 17.6); linie(9.9, 6.2, 13.2, 6.2)
        case "folder": ordner()
        case "folder.badge.plus": ordner(); plus(10, 11.8, 2.5)
        case "folder.open":
            zug([(15.6, 9.4, 0), (15.6, 5.8, 1.3), (9.6, 5.8, 0.6), (7.9, 3.4, 1.1), (2.1, 3.4, 1.6), (2.1, 16.8, 1.6), (15.7, 16.8, 1.4), (18.3, 9.4, 1), (6.2, 9.4, 1.4), (4.7, 13.7, 0)])
        case "calendar": kasten(2.8, 4, 14.4, 13.4); linie(2.8, 8.2, 17.2, 8.2); linie(6.8, 2.2, 6.8, 5.6); linie(13.2, 2.2, 13.2, 5.6); linie(6.8, 12.6, 9.4, 12.6)
        case "point.3.connected.trianglepath.dotted":
            let a: E = (5.2, 14.6, 2.9), b: E = (15.6, 11.9, 2.1), c: E = (8.6, 4.3, 1.8)
            for k in [a, b, c] { kreis(k.x, k.y, k.r) }
            steg(a, c); steg(a, b)
        case "sun.max":
            kreis(10, 10, 3.6)
            for i in 0..<8 { let w = CGFloat(i) * .pi / 4; linie(10 + 6.4 * cos(w), 10 + 6.4 * sin(w), 10 + 8 * cos(w), 10 + 8 * sin(w)) }
        case "moon":   // Sichel aus zwei Kreisbögen: Achse -40°, halbe Öffnung 57°
            let m = CGPoint(x: 9.4, y: 10.6), r: CGFloat = 7.4, achse = -40 * CGFloat.pi / 180, o = 57 * CGFloat.pi / 180, d: CGFloat = 3.6
            let innen = CGPoint(x: m.x + d * cos(achse), y: m.y + d * sin(achse)), h = r * sin(o), k = r * cos(o) - d, w = atan2(h, k)
            strich.addRelativeArc(center: m, radius: r, startAngle: achse + o, delta: 2 * .pi - 2 * o)
            strich.addRelativeArc(center: innen, radius: hypot(h, k), startAngle: achse - w, delta: 2 * w - 2 * .pi)
            strich.closeSubpath()
        case "info.circle": kreis(10, 10, 7.7); punkt(10, 6.3); zug([(8.5, 9.3, 0), (10.1, 9.3, 0), (10.1, 13.8, 0)]); linie(8.2, 13.8, 12, 13.8)
        case "pencil": zug([(2.9, 17.1, 0.5), (4.1, 12.6, 0.8), (13.7, 3, 1.4), (17, 6.3, 1.4), (7.4, 15.9, 0.8)], zu: true); linie(11.4, 5.3, 14.7, 8.6)
        case "lightbulb":
            strich.move(to: CGPoint(x: 7.4, y: 14.6)); kurve((7.4, 12.8), (4.4, 11.8), (4.4, 7.8)); kurve((4.4, 4.7), (6.9, 2.2), (10, 2.2)); kurve((13.1, 2.2), (15.6, 4.7), (15.6, 7.8)); kurve((15.6, 11.8), (12.6, 12.8), (12.6, 14.6)); strich.closeSubpath()
            linie(8.4, 17.6, 11.6, 17.6)
        case "exclamationmark.triangle": zug([(10, 1.9, 1.7), (18.7, 17, 1.7), (1.3, 17, 1.7)], zu: true); linie(10, 7.6, 10, 11.4); punkt(10, 14.1)
        case "text.quote": linie(3.4, 3.8, 3.4, 16.2); welle(7.2, 5.6, 3, 2.9, 1.5); welle(7.2, 12, 2, 2.9, 1.5)
        case "text.alignleft": zeilen { _ in 3 }
        case "text.aligncenter": zeilen { 10 - $0 / 2 }
        case "text.alignright": zeilen { 17 - $0 }
        case "list.bullet": for y in [4.6, 10, 15.4] as [CGFloat] { punkt(3.6, y, 1.1); linie(7.8, y, 17.4, y) }
        case "list.number":
            for y in [4.6, 10, 15.4] as [CGFloat] { linie(9, y, 17.4, y) }
            zug([(2.7, 3.6, 0), (4.3, 2.6, 0), (4.3, 7.8, 0)]); linie(2.7, 7.8, 5.9, 7.8)
            strich.move(to: CGPoint(x: 2.7, y: 12.9)); kurve((2.7, 10.9), (5.9, 10.9), (5.9, 12.8)); kurve((5.9, 14.6), (2.7, 14.6), (2.7, 17.3)); strich.addLine(to: CGPoint(x: 5.9, y: 17.3))
        case "checkmark.square": kasten(2.8, 2.8, 14.4, 14.4); zug([(6.3, 10.4, 0), (9, 13.1, 0), (13.9, 7.2, 0)])
        case "tablecells": kasten(2.2, 3.8, 15.6, 12.4); linie(2.2, 8, 17.8, 8); linie(7.2, 3.8, 7.2, 16.2)
        case "photo":
            kasten(2.8, 2.8, 14.4, 14.4); kreis(7.1, 7, 1.6)
            strich.move(to: CGPoint(x: 3.2, y: 16.4)); kurve((5, 11.4), (8, 9.6), (9.8, 12.2)); kurve((11.2, 14.2), (12.1, 14.4), (13.1, 12.2)); kurve((14, 10.3), (15.2, 9.4), (17.2, 9.4))
        case "chevron.left.forwardslash.chevron.right": zug([(5.9, 6.2, 0), (2, 10, 0), (5.9, 13.8, 0)]); zug([(14.1, 6.2, 0), (18, 10, 0), (14.1, 13.8, 0)]); linie(11.5, 4, 8.5, 16)
        case "function": zug([(14.8, 5.8, 0), (14.8, 3.2, 0), (5.2, 3.2, 0), (11, 10, 0), (5.2, 16.8, 0), (14.8, 16.8, 0), (14.8, 14.2, 0)])
        case "minus": linie(2.6, 10, 17.4, 10)
        case "plus": plus(10, 10, 6.4)
        case "xmark": linie(4.6, 4.6, 15.4, 15.4); linie(15.4, 4.6, 4.6, 15.4)
        case "checkmark": zug([(3.4, 10.8, 0), (7.9, 15.3, 0), (16.6, 5, 0)])
        case "chevron.right": zug([(7.2, 3.8, 0), (13.4, 10, 0), (7.2, 16.2, 0)])
        case "chevron.left": zug([(12.8, 3.8, 0), (6.6, 10, 0), (12.8, 16.2, 0)])
        case "chevron.up.chevron.down": zug([(6, 7.4, 0), (10, 3.4, 0), (14, 7.4, 0)]); zug([(6, 12.6, 0), (10, 16.6, 0), (14, 12.6, 0)])
        case "arrow.up": pfeil()
        case "arrow.right": pfeil(); dreh(1)
        case "arrow.down": pfeil(); dreh(2)
        case "arrow.left": pfeil(); dreh(3)
        case "arrow.up.to.line": pfeilAnLinie()
        case "arrow.right.to.line": pfeilAnLinie(); dreh(1)
        case "arrow.down.to.line": pfeilAnLinie(); dreh(2)
        case "arrow.left.to.line": pfeilAnLinie(); dreh(3)
        case "trash":
            linie(2.6, 5.2, 17.4, 5.2); zug([(7, 5.2, 0), (7.9, 2.4, 0.9), (12.1, 2.4, 0.9), (13, 5.2, 0)])
            zug([(4.4, 5.2, 0), (5.4, 17.7, 1.6), (14.6, 17.7, 1.6), (15.6, 5.2, 0)]); linie(8.3, 8.6, 8.3, 14.2); linie(11.7, 8.6, 11.7, 14.2)
        case "command":
            let r: CGFloat = 2.2
            for (x, y, w) in [(4.8, 4.8, 0), (4.8, 15.2, -1), (15.2, 15.2, -2), (15.2, 4.8, -3)] as [(CGFloat, CGFloat, CGFloat)] {
                strich.move(to: CGPoint(x: x + r * cos(w * .pi / 2), y: y + r * sin(w * .pi / 2)))
                strich.addRelativeArc(center: CGPoint(x: x, y: y), radius: r, startAngle: w * .pi / 2, delta: -1.5 * .pi)
            }
            for p in [4.8 + r, 15.2 - r] { linie(p, 4.8, p, 15.2); linie(4.8, p, 15.2, p) }
        default: break
        }
    }
}
