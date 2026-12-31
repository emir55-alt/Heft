// Zurück und vor mit zwei Fingern, wie in Safari: Der Pfeil am Rand hängt am Finger, voll gefüllt heißt "loslassen genügt".
import SwiftUI

final class Wisch: ObservableObject {
    static let genug: CGFloat = 90
    @Published private(set) var weg: CGFloat = 0     // > 0 = nach rechts gewischt = zurück
    private var x: CGFloat = 0, y: CGFloat = 0
    private var gilt: Bool?                          // nil = Richtung noch offen

    /// Verbraucht nichts: Senkrechtes Rollen läuft daneben ungestört weiter.
    func rolle(_ phase: NSEvent.Phase, dx: CGFloat, dy: CGFloat, _ m: Heft) {
        if phase == .began { x = 0; y = 0; gilt = nil }
        if phase == .ended || phase == .cancelled {
            if gilt == true, phase == .ended, abs(weg) >= Self.genug { let d = weg > 0 ? -1 : 1; withAnimation(Bewegung.gleit) { m.gehe(d) } }
            gilt = nil
            if weg != 0 { withAnimation(Bewegung.zu) { weg = 0 } }
            return
        }
        guard phase == .began || phase == .changed else { return }
        x += dx; y += dy
        if gilt == nil, max(abs(x), abs(y)) > 10 { gilt = abs(x) > 2 * abs(y) && !(x > 0 ? m.zurueck : m.vor).isEmpty }
        guard gilt == true else { return }
        let neu = (x > 0 ? m.zurueck : m.vor).isEmpty ? 0 : x
        if (abs(neu) >= Self.genug) != (abs(weg) >= Self.genug) { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        weg = neu
    }
}

struct WischPfeil: View {
    @ObservedObject var w: Wisch
    var body: some View {
        ZStack {
            pfeil("chevron.left", w.weg, .leading)
            pfeil("chevron.right", -w.weg, .trailing)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }

    private func pfeil(_ zeichen: String, _ weg: CGFloat, _ rand: Alignment) -> some View {
        let da = max(0, weg), voll = da >= Wisch.genug
        // Bis zur Schwelle 1:1 am Finger, danach zäh
        let x = da <= Wisch.genug ? da : Wisch.genug + (da - Wisch.genug) * 0.15
        return Zeichen(zeichen, 20).foregroundColor(voll ? Farbe.g() : Farbe.t(0.86)).frame(width: 48, height: 48)
            .background(Circle().fill(Farbe.t(voll ? 1 : 0))).glassEffect(.regular, in: Circle())
            .scaleEffect(voll ? 1.12 : 1).animation(Bewegung.druck, value: voll)
            .offset(x: (rand == .leading ? 1 : -1) * (x - 66))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: rand)
    }
}
