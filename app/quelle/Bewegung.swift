// Die ganze Bewegungs-Tabelle von Heft. Öffnen mit leichtem Überschwung, Schließen schneller ohne Nachfedern.
// "Bewegung reduzieren": nur kurze Überblendung, kein Federn, kein Skalieren, kein Versatz.
import SwiftUI
import AppKit
import QuartzCore

enum Bewegung {
    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    struct Feder { let dauer: Double, bounce: Double }
    static let aufF = Feder(dauer: 0.5, bounce: 0.3)
    static let zuF = Feder(dauer: 0.26, bounce: 0)
    static let gleitF = Feder(dauer: 0.42, bounce: 0.22)
    static let druckF = Feder(dauer: 0.3, bounce: 0.45)

    static let rueckF = Feder(dauer: 0.36, bounce: 0.16)   // Nachrücken: Tabellenzeilen und der Text darunter laufen im selben Takt
    static let markeF = Feder(dauer: 0.17, bounce: 0.08)   // Schreibmarke und Fokusrahmen

    private static func a(_ f: Feder) -> Animation { still ? .easeInOut(duration: 0.15) : .spring(duration: f.dauer, bounce: f.bounce) }
    static var auf: Animation { a(aufF) }
    static var zu: Animation { a(zuF) }
    static var gleit: Animation { a(gleitF) }
    static var druck: Animation { a(druckF) }
    static var ueber: Animation { .easeInOut(duration: still ? 0.15 : 0.2) }
    /// Ansichten schieben sich als Ganzes herein und hinaus.
    static func schub(_ kante: Edge) -> AnyTransition { still ? .opacity : .move(edge: kante) }

    /// Fortschritt 0...1 (mit Überschwung) einer Feder nach t Sekunden, für Bewegungen, die von Hand getaktet werden.
    static func wert(_ f: Feder, _ t: Double) -> Double {
        if t <= 0 { return 0 }
        let w = 2 * Double.pi / f.dauer, z = 1 - f.bounce
        if z >= 0.9999 { return 1 - exp(-w * t) * (1 + w * t) }
        let wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * t) * (cos(wd * t) + z * w / wd * sin(wd * t))
    }

    static func ca(_ f: Feder, _ keyPath: String) -> CASpringAnimation {
        let w = 2 * Double.pi / f.dauer
        let s = CASpringAnimation(keyPath: keyPath)
        s.mass = 1; s.stiffness = w * w; s.damping = 2 * (1 - f.bounce) * w; s.duration = s.settlingDuration
        return s
    }

    /// Taktet `schritt(t)` (Sekunden seit Start) bis `dauer`; `fertig` danach. Kein Zeitgeber in Ruhe.
    static func takte(_ dauer: Double, _ schritt: @escaping (Double) -> Void, fertig: @escaping () -> Void = {}) {
        let start = CACurrentMediaTime()
        _ = Bildtakt { jetzt in
            let s = max(0, jetzt - start)
            if s >= dauer { schritt(dauer); fertig(); return false }
            schritt(s); return true
        }
    }
}

/// Ruft `tun(Zeit des nächsten Bildes)` genau einmal je Bild des Bildschirms auf (120 Hz bei ProMotion), bis es false liefert.
/// Am Bildschirm statt am Fenster: ein verdecktes Fenster hielte den Takt an und `fertig` käme nie.
final class Bildtakt: NSObject {
    private var link: CADisplayLink?, ersatz: Timer?
    private let tun: (Double) -> Bool
    init(_ tun: @escaping (Double) -> Bool) {
        self.tun = tun
        super.init()
        if let s = NSApp.keyWindow?.screen ?? NSScreen.main {
            let l = s.displayLink(target: self, selector: #selector(bild(_:)))   // hält self bis invalidate()
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common); link = l
        } else {   // kein Bildschirm da
            let t = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in MainActor.assumeIsolated { self.schritt(CACurrentMediaTime()) } }
            RunLoop.main.add(t, forMode: .common); ersatz = t
        }
    }
    @objc private func bild(_ l: CADisplayLink) { schritt(l.targetTimestamp) }
    private func schritt(_ t: Double) { if !tun(t) { stopp() } }
    func stopp() { link?.invalidate(); link = nil; ersatz?.invalidate(); ersatz = nil }
}

/// Liegt nur während einer Bewegung über der Oberfläche und darf keine Klicks verschlucken.
final class Abbild: NSView { override func hitTest(_ p: NSPoint) -> NSView? { nil } }

/// Die alte Seite schiebt sich als Abbild hinaus, die neue kommt aus der Gegenrichtung nach. Richtung wie in der Seitenleiste.
enum Seitenwechsel {
    private static weak var alt: NSView?
    private(set) static var offen: (() -> Void)?   // die neue Seite fehlt noch: ein Tastendruck setzt sie sofort ein, sonst ginge er in die alte
    /// `setze` füllt die neue Seite erst, wenn das Abbild auf dem Bildschirm ist: die Bewegung beginnt sofort, das Gestalten läuft hinter ihr.
    static func los(_ s: NSScrollView, richtung: Int, setze: @escaping () -> Void) {
        alt?.removeFromSuperview()
        guard let dach = s.superview, let rep = s.bitmapImageRepForCachingDisplay(in: s.bounds) else { setze(); return }
        s.cacheDisplay(in: s.bounds, to: rep)
        let b = Abbild(frame: s.frame); b.wantsLayer = true; b.layer?.contents = rep.cgImage
        dach.addSubview(b, positioned: .above, relativeTo: s); alt = b
        let v: CGFloat = (dach.isFlipped ? 1 : -1) * CGFloat(richtung) * 150, still = Bewegung.still
        // Core Animation statt Handtakt: läuft weiter, während die neue Seite noch gestaltet wird, und AppKit rechnet nicht je Bild die Ziehflächen des Fensters neu
        func blende(_ l: CALayer?, _ von: Double, _ nach: Double, ab: Double, _ dauer: Double) {
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = von; a.toValue = nach; a.duration = dauer
            a.beginTime = (l?.convertTime(CACurrentMediaTime(), from: nil) ?? 0) + ab; a.fillMode = .both
            l?.add(a, forKey: "wechselBlende")
        }
        func schiebe(_ l: CALayer?, _ f: Bewegung.Feder, _ von: CGFloat, _ nach: CGFloat) {
            let a = Bewegung.ca(f, "transform.translation.y"); a.fromValue = von; a.toValue = nach; a.fillMode = .forwards
            l?.add(a, forKey: "wechselSchub")
        }
        b.alphaValue = 0
        blende(b.layer, 1, 0, ab: 0, 0.16); blende(s.layer, 0, 0, ab: 0, 5)   // bleibt aus, bis der neue Text steht
        if !still { schiebe(b.layer, Bewegung.zuF, 0, -v) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak b] in b?.removeFromSuperview() }
        var bilder = 0
        func neu() {
            guard bilder < 2 else { return }
            bilder = 2; offen = nil; setze()
            blende(s.layer, 0, 1, ab: 0, 0.14)
            if !still { schiebe(s.layer, Bewegung.gleitF, v, 0) }
        }
        offen = neu
        // Der erste Takt kann noch vor dem Abschicken dieses Bildes kommen, der zweite nicht
        _ = Bildtakt { _ in if bilder == 0 { bilder = 1; return true }; neu(); return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { neu() }   // Bildschirm aus oder abgezogen: es kommt kein Takt
    }
}

/// Federnder Druck für Knöpfe.
struct Druck: ButtonStyle {
    var stufe: CGFloat = 0.92
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed && !Bewegung.still ? stufe : 1).animation(Bewegung.druck, value: c.isPressed)
    }
}

/// Alter Schnappschuss, ein wachsender Kreis aus dem Knopf legt das neue Bild frei.
/// Diagnose "nur Ein-/Ausblenden": cacheDisplay lässt Glas aus und lieferte teils transparente Flächen; durch die Lücken
/// schien sofort das neue Thema. Jetzt wird der Schnappschuss auf eine deckende Fläche in der alten Fensterfarbe gemalt.
/// Der Kreis startet größer als der Knopf (Radius 18), so ist der Knopf sofort live und sein Symbol morpht sichtbar; am Kreisrand läuft ein feiner Lichtring.
enum Wipe {
    private static weak var offen: NSView?
    private static weak var ring: NSView?
    static let feder = Bewegung.Feder(dauer: 0.5, bounce: 0.12)

    /// Anteil der Pixel mit Alpha < 255 (Diagnose, nur Test).
    static func transparenz(_ rep: NSBitmapImageRep) -> Double {
        guard let d = rep.bitmapData, rep.hasAlpha, rep.samplesPerPixel == 4 else { return 0 }
        var n = 0, t = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 4) { for x in stride(from: 0, to: rep.pixelsWide, by: 4) { t += 1; if d[y * rep.bytesPerRow + x * 4 + 3] < 250 { n += 1 } } }
        return Double(n) / Double(max(t, 1))
    }

    /// Ohne Grund dahinter: den malt die Ebene, die das Bild zeigt.
    static func schnappschuss(_ win: NSWindow) -> CGImage? {
        guard let cv = win.contentView, let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) else { return nil }
        // Schatten rechnet cacheDisplay auf der CPU (Fenster in voller Größe: 0,6 bis 1 s Stillstand). Werte stehen vor dem nächsten Bild wieder, sichtbar ändert sich nichts.
        var schatten: [(CALayer, Float)] = [], filter: [(CALayer, [Any]?)] = [], symbole: [CALayer] = []
        func aus(_ l: CALayer) {
            if l.shadowOpacity > 0 { schatten.append((l, l.shadowOpacity)); l.shadowOpacity = 0 }
            if l.filters?.isEmpty == false { filter.append((l, l.filters)); l.filters = nil }
            // SwiftUI färbt jedes Symbol über eine Zwischenebene, unbeschnitten so groß wie das Fenster: 56 kleine Symbole kosteten 0,7 s
            if !l.masksToBounds, String(describing: type(of: l)) == "ImageLayer" { symbole.append(l); l.masksToBounds = true }
            l.sublayers?.forEach(aus)
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let l = cv.layer { aus(l) }
        cv.cacheDisplay(in: cv.bounds, to: rep)
        for (l, o) in schatten { l.shadowOpacity = o }
        for (l, f) in filter { l.filters = f }
        for l in symbole { l.masksToBounds = false }
        CATransaction.commit()
        return rep.cgImage
    }

    static func los(_ win: NSWindow, mitte punkt: CGPoint, wechsel: () -> Void) {
        offen?.removeFromSuperview(); ring?.removeFromSuperview()
        guard let cv = win.contentView, let rahmen = cv.superview, let bild = schnappschuss(win) else { wechsel(); return }
        let alt = Abbild(frame: cv.frame); alt.wantsLayer = true
        alt.layer?.backgroundColor = Farbe.cg(Farbe.grund)   // vor `wechsel`, also noch die alte Farbe
        alt.layer?.contents = bild; alt.layer?.contentsGravity = .resize; alt.layer?.contentsScale = win.backingScaleFactor
        rahmen.addSubview(alt, positioned: .above, relativeTo: cv); offen = alt
        wechsel()
        let still = Bewegung.still
        let mitte = NSPoint(x: punkt.x, y: alt.bounds.height - punkt.y)
        let r = [NSPoint(x: 0, y: 0), NSPoint(x: alt.bounds.maxX, y: 0), NSPoint(x: 0, y: alt.bounds.maxY), NSPoint(x: alt.bounds.maxX, y: alt.bounds.maxY)].map { hypot($0.x - mitte.x, $0.y - mitte.y) }.max()! + 2
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { alt.removeFromSuperview(); ring?.removeFromSuperview() } }
        if still {
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 1; a.toValue = 0; a.duration = 0.2
            alt.layer?.opacity = 0; alt.layer?.add(a, forKey: "weg")
        } else {
            func kreis(_ r: CGFloat) -> CGRect { CGRect(x: mitte.x - r, y: mitte.y - r, width: 2 * r, height: 2 * r) }
            func pfad(_ r: CGFloat) -> CGPath {
                let p = CGMutablePath(); p.addRect(alt.bounds.insetBy(dx: -4, dy: -4)); p.addEllipse(in: kreis(r))
                return p
            }
            let maske = CAShapeLayer(); maske.frame = alt.bounds; maske.fillRule = .evenOdd; maske.path = pfad(r)
            alt.layer?.mask = maske
            let a = Bewegung.ca(feder, "path"); a.fromValue = pfad(18); a.toValue = pfad(r)
            maske.add(a, forKey: "wipe")
            // Lichtring am Rand: heller Rand mit weichem Schein (physikalisch: Kante der Linse)
            let rv = Abbild(frame: alt.frame); rv.wantsLayer = true; rahmen.addSubview(rv, positioned: .above, relativeTo: alt); ring = rv
            let l = CAShapeLayer(); l.frame = rv.bounds; l.fillColor = nil; l.lineWidth = 1.5
            let neuHell = UI.s.hell
            l.strokeColor = (neuHell ? NSColor.black.withAlphaComponent(0.35) : NSColor.white.withAlphaComponent(0.75)).cgColor
            l.shadowColor = (neuHell ? NSColor.black : NSColor.white).cgColor; l.shadowOpacity = 0.6; l.shadowRadius = 6; l.shadowOffset = .zero
            l.path = CGPath(ellipseIn: kreis(r), transform: nil); rv.layer?.addSublayer(l)
            let ra = Bewegung.ca(feder, "path"); ra.fromValue = CGPath(ellipseIn: kreis(18), transform: nil); ra.toValue = l.path
            l.add(ra, forKey: "pfad")
            let oa = CAKeyframeAnimation(keyPath: "opacity"); oa.values = [1, 1, 0]; oa.keyTimes = [0, 0.7, 1]; oa.duration = ra.duration; l.opacity = 0; l.add(oa, forKey: "aus")
        }
        CATransaction.commit()
    }
}

/// Ziffern rollen einzeln nach oben weiter, wenn sich die Zahl ändert (aus dem DB-Client). Erste Anzeige rollt nicht.
struct Walze: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let z = Array(text)
        HStack(spacing: 0) { ForEach(Array(0..<z.count).reversed(), id: \.self) { p in Stelle(c: z[z.count - 1 - p], still: still) } }
            .accessibilityElement().accessibilityLabel(text)
    }
    private struct Stelle: View {
        let c: Character, still: Bool
        var body: some View {
            ZStack {
                Text(String(c)).monospacedDigit().id(c)
                    .transition(still ? .opacity : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
            }
            .mask(Rectangle().padding(.vertical, -3))
            .animation(still ? .easeInOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.12), value: c)
        }
    }
}

extension View {
    /// Ein Ring wächst aus dem Knopf und verblasst, wenn `n` wechselt.
    func klickring<S: Shape>(_ n: Int, _ form: S) -> some View { modifier(Klickring(n: n, form: form)) }
    /// Kurzes Schütteln, wenn `n` wechselt (nicht beim Erscheinen).
    func schuettel(_ n: Int) -> some View { modifier(Schuettel(n: n)) }
}

private struct Klickring<S: Shape>: ViewModifier {
    let n: Int, form: S
    @Environment(\.accessibilityReduceMotion) private var still
    private struct W { var s = 1.0, o = 0.0 }
    func body(content: Content) -> some View {
        content.overlay {
            if !still {
                form.stroke(Farbe.t(), lineWidth: 1.5).allowsHitTesting(false)
                    .keyframeAnimator(initialValue: W(), trigger: n) { v, w in v.scaleEffect(w.s).opacity(w.o) } keyframes: { _ in
                        KeyframeTrack(\.s) { MoveKeyframe(1); CubicKeyframe(1.45, duration: 0.42) }
                        KeyframeTrack(\.o) { MoveKeyframe(0.55); CubicKeyframe(0, duration: 0.42) }
                    }
            }
        }
    }
}

private struct Schuettel: ViewModifier {
    let n: Int
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var zaehl = 0
    func body(content: Content) -> some View {
        let ruhig = still
        return content
            .keyframeAnimator(initialValue: 0.0, trigger: zaehl) { v, x in v.offset(x: ruhig ? 0 : x) } keyframes: { _ in
                KeyframeTrack { CubicKeyframe(-7, duration: 0.05); CubicKeyframe(7, duration: 0.08); CubicKeyframe(-5, duration: 0.07); CubicKeyframe(3, duration: 0.06); CubicKeyframe(0, duration: 0.06) }
            }
            .onChange(of: n) { zaehl += 1 }
    }
}

/// Schimmernde Platzhalter. TimelineView läuft nur, solange das Skelett sichtbar ist (danach 0 CPU).
struct Skelett: View {
    var zeilen = 6
    var seite = false
    @State private var da = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(paused: still)) { tl in
            let t = still ? 0.3 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            GeometryReader { g in
                VStack(alignment: .leading, spacing: seite ? 12 : 10) {
                    ForEach(0..<zeilen, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Farbe.t(0.09))
                            .frame(width: g.size.width * (0.45 + 0.5 * Double((i * 7) % 6) / 5), height: seite ? 9 : 11)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay {   // Glanzband läuft von links nach rechts durch die Balken
                    LinearGradient(colors: [.clear, Farbe.t(0.16), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.4).offset(x: (t * 1.6 - 0.5) * g.size.width).frame(maxWidth: .infinity, alignment: .leading)
                }
                .mask(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: seite ? 12 : 10) {
                        ForEach(0..<zeilen, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 4, style: .continuous).frame(width: g.size.width * (0.45 + 0.5 * Double((i * 7) % 6) / 5), height: seite ? 9 : 11)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        // erst nach 0,15 s einblenden: sind die Daten vorher da, blitzt nichts auf
        .opacity(da ? 1 : 0).onAppear { withAnimation(.easeOut(duration: 0.2).delay(0.15)) { da = true } }
        .accessibilityHidden(true)
    }
}
