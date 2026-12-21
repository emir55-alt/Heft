// Tiefe für schwebendes Glas: Lichtkante (Licht von oben links), dunklerer Rand (Mitte wirkt erhöht), weicher Schatten, Drücken senkt.
// Gewählte Glasart: .regular für große Flächen (Seitenleiste, Panels: Lesbarkeit), .clear für kleine Knöpfe über Text (bricht am stärksten). Nur am echten Bildschirm beurteilbar.
import SwiftUI
import AppKit

struct Tiefe<F: InsettableShape>: ViewModifier {
    let form: F
    var gedrueckt = false
    @Environment(\.colorScheme) private var schema
    func body(content: Content) -> some View {
        let dunkel = schema == .dark
        let licht = dunkel ? Color.white.opacity(gedrueckt ? 0.22 : 0.45) : Color.white.opacity(gedrueckt ? 0.7 : 1)
        let fern = dunkel ? Color.white.opacity(0.03) : Color.black.opacity(0.1)
        content
            .overlay {   // innere Kantenabdunklung
                form.stroke(Color.black.opacity(dunkel ? 0.38 : 0.1), lineWidth: 7).blur(radius: 6).clipShape(form).allowsHitTesting(false)
            }
            .overlay {   // Lichtkante: Winkel-Gradient, hell oben links
                form.strokeBorder(AngularGradient(stops: [.init(color: fern, location: 0), .init(color: fern.opacity(0.4), location: 0.3), .init(color: licht.opacity(0.7), location: 0.5), .init(color: licht, location: 0.625), .init(color: licht.opacity(0.7), location: 0.75), .init(color: fern, location: 1)], center: .center), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(dunkel ? (gedrueckt ? 0.3 : 0.5) : (gedrueckt ? 0.08 : 0.2)), radius: gedrueckt ? 4 : 14, y: gedrueckt ? 1.5 : 6)
    }
}

extension View {
    func tiefe<F: InsettableShape>(_ form: F, gedrueckt: Bool = false) -> some View { modifier(Tiefe(form: form, gedrueckt: gedrueckt)) }
}

/// Knopf aus Glas: senkt sich beim Drücken (0.96, Schatten kleiner, Kante dimmt) und federt zurück.
struct GlasKnopf<F: InsettableShape>: ButtonStyle {
    let form: F
    var klar = true
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .glassEffect(klar ? .clear : .regular, in: form)
            .tiefe(form, gedrueckt: c.isPressed)
            .scaleEffect(c.isPressed && !Bewegung.still ? 0.96 : 1)
            .animation(Bewegung.druck, value: c.isPressed)
    }
}

/// AppKit-Hülle: dieselbe Tiefe für NSGlassEffectView-Panels (Suche, Slash).
enum Glas {
    static func veredle(_ g: NSGlassEffectView, inhalt: NSView) {
        g.wantsLayer = true
        g.layer?.masksToBounds = false
        g.layer?.shadowColor = NSColor.black.cgColor; g.layer?.shadowOpacity = 0.4; g.layer?.shadowRadius = 16; g.layer?.shadowOffset = CGSize(width: 0, height: -6)
        let k = Kante(frame: inhalt.bounds); k.autoresizingMask = [.width, .height]; k.radius = g.cornerRadius
        inhalt.addSubview(k, positioned: .above, relativeTo: nil)
    }
    static func kante(in v: NSView) -> Kante? { v.subviews.compactMap { $0 as? Kante }.first }
}

final class Kante: NSView {
    var radius: CGFloat = 12 { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); needsDisplay = true }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let dunkel = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let rr = min(radius, min(bounds.width, bounds.height) / 2)
        // innere Abdunklung: Ringe nach innen mit abnehmender Stärke
        for i in 0..<5 {
            let p = CGPath(roundedRect: bounds.insetBy(dx: CGFloat(i) * 1.4 + 1, dy: CGFloat(i) * 1.4 + 1), cornerWidth: max(1, rr - CGFloat(i)), cornerHeight: max(1, rr - CGFloat(i)), transform: nil)
            c.setStrokeColor(NSColor.black.withAlphaComponent((dunkel ? 0.12 : 0.035) * CGFloat(5 - i) / 5).cgColor); c.setLineWidth(1.6); c.addPath(p); c.strokePath()
        }
        // Lichtkante
        let rand = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: rr, cornerHeight: rr, transform: nil)
        c.saveGState(); c.addPath(rand.copy(strokingWithWidth: 1, lineCap: .butt, lineJoin: .miter, miterLimit: 1)); c.clip()
        let hell = NSColor.white.withAlphaComponent(dunkel ? 0.45 : 0.95).cgColor, fern = (dunkel ? NSColor.white.withAlphaComponent(0.03) : NSColor.black.withAlphaComponent(0.1)).cgColor
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [hell, fern] as CFArray, locations: [0, 1]) {
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: bounds.width, y: bounds.height), options: [])
        }
        c.restoreGState()
    }
}
