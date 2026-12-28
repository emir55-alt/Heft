import SwiftUI
import AppKit

/// Alle Farben hängen vom Thema ab (dunkel = weiß auf schwarz, hell = schwarz auf weiß). Gleiche Stufe = gleiche Instanz (Tipp-Test vergleicht Attribute).
enum Farbe {
    nonisolated(unsafe) private static var cache: [String: NSColor] = [:]
    private static func dyn(_ art: String, _ a: CGFloat, _ dunkel: CGFloat, _ hell: CGFloat, _ ad: CGFloat? = nil, _ ah: CGFloat? = nil) -> NSColor {
        let k = "\(art)\(a)"
        if let c = cache[k] { return c }
        let c = NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: dunkel, alpha: ad ?? a) : NSColor(white: hell, alpha: ah ?? a)
        }
        cache[k] = c; return c
    }
    /// Schrift- und Linienfarbe in Stufe a (dunkel weiß, hell schwarz).
    static func nt(_ a: CGFloat = 1) -> NSColor { dyn("t", a, 1, 0) }
    /// Gegenfarbe: Schrift auf der gefüllten Kapsel.
    static func ng(_ a: CGFloat = 1) -> NSColor { dyn("g", a, 0, 1) }
    /// Fläche für Popovers und Leisten im Editor.
    static func nf() -> NSColor { dyn("f", 1, 0.157, 0.96) }
    static func t(_ a: CGFloat = 1) -> Color { Color(nsColor: nt(a)) }
    static func g(_ a: CGFloat = 1) -> Color { Color(nsColor: ng(a)) }

    /// Für CALayer: löst die dynamische Farbe jetzt auf.
    static func cg(_ c: NSColor) -> CGColor { var r = c.cgColor; NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { r = c.cgColor }; return r }

    static let schrift = nt(0.88)
    static let leise = nt(0.35)
    static let grund = ng(1)
    static let tisch = Color(nsColor: NSColor(name: nil) { ap in ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.047, alpha: 1) : NSColor(white: 0.93, alpha: 1) })
    static let schatten = Color(nsColor: NSColor(name: nil) { ap in NSColor(white: 0, alpha: ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.5 : 0.14) })
}

/// Text in der gewählten Sprache (Deutsch, Englisch).
func T(_ de: String, _ en: String) -> String { UI.s.englisch ? en : de }

/// Thema und die Stellen, aus denen Bewegungen wachsen (Fensterkoordinaten, y nach unten).
final class UI: ObservableObject {
    static let s = UI()
    @Published var hell = UserDefaults.standard.bool(forKey: "hell")
    @Published var sucheOffen = false
    /// Seitenleiste ausgeblendet. Tests starten immer mit Leiste und lassen die Einstellung in Ruhe.
    @Published var leisteZu = !testbetrieb && UserDefaults.standard.bool(forKey: "leisteZu") { didSet { if !testbetrieb { UserDefaults.standard.set(leisteZu, forKey: "leisteZu") } } }
    /// Sprache der Oberfläche; ohne gespeicherten Wert die des Systems.
    @Published var englisch: Bool = {
        if let s = UserDefaults.standard.string(forKey: "sprache") { return s == "en" }
        return !(Locale.preferredLanguages.first ?? "de").hasPrefix("de")
    }()
    var lupe = CGRect.zero
    var themaMitte = CGPoint.zero

    func setze(englisch en: Bool) {
        englisch = en; UserDefaults.standard.set(en ? "en" : "de", forKey: "sprache")
        delegate.baueMenue()
    }

    var erscheinung: NSAppearance { NSAppearance(named: hell ? .aqua : .darkAqua)! }

    func setze(hell h: Bool, fenster: NSWindow?, animiert: Bool) {
        let tun = {
            self.hell = h; UserDefaults.standard.set(h, forKey: "hell")
            NSApp.appearance = self.erscheinung; fenster?.appearance = self.erscheinung
            fenster?.backgroundColor = Farbe.grund
        }
        if animiert, let f = fenster { Wipe.los(f, mitte: themaMitte, wechsel: tun) } else { tun() }
    }
}
