// Das "/"-Menü als Ansicht: rollt sich aus der Cursorzeile ab und wieder ein. Höhe, Markierung und Rollstand
// sind Züge, die ihre Geschwindigkeit behalten: eine Taste mitten in der Bewegung lenkt nur um, nichts springt.
import AppKit
import QuartzCore

/// Feder ohne Nachfedern in Punkten; das Ziel darf sich jederzeit ändern.
struct Zug {
    var x: CGFloat, ziel: CGFloat, v: CGFloat = 0
    init(_ x: CGFloat) { self.x = x; ziel = x }
    var ruht: Bool { x == ziel && v == 0 }
    mutating func schritt(_ dt: Double, _ dauer: Double) {
        let w = 2 * Double.pi / dauer, d = x - ziel, c = v + w * d, e = exp(-w * dt)
        x = ziel + (d + c * dt) * e; v = (v - w * c * dt) * e
        if abs(x - ziel) < 0.25, abs(v) < 8 { x = ziel; v = 0 }
    }
}

final class MenueAnsicht: NSView {
    var zeileVon: (NSPoint) -> Int? = { _ in nil }
    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { if let i = zeileVon(convert(e.locationInWindow, from: nil)), i != Slash.wahl { Slash.wahl = i; Slash.zeige(rollen: false) } }
    override func mouseDown(with e: NSEvent) { if let i = zeileVon(convert(e.locationInWindow, from: nil)) { Slash.klick(i) } }
}

/// Passt alles hinein, rollt die Seite darunter weiter wie bisher.
final class MenueRolle: NSScrollView {
    var vonHand: () -> Void = {}
    override func scrollWheel(with e: NSEvent) {
        if let d = documentView, d.frame.height > frame.height { vonHand(); super.scrollWheel(with: e) } else { nextResponder?.scrollWheel(with: e) }
    }
}

/// Eine Zeile; bleibt beim Filtern dieselbe Ansicht. Sie steht sofort am neuen Platz: gleitende Zeilen liefen durcheinander.
final class MenueZeile: NSView {
    var weg = false
    private var teile: [(NSColor) -> Void] = []
    var an = false { didSet { if an != oldValue { faerbe() } } }
    private func faerbe() { let f = an ? Farbe.ng() : Farbe.nt(0.88); teile.forEach { $0(f) } }
    init(_ e: Slash.Eintrag, name: String, breite: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: breite, height: Slashmenue.zeile))
        func text(_ t: String, _ f: NSFont, _ r: NSRect, _ a: NSTextAlignment = .left, _ deck: CGFloat? = nil) {
            let l = NSTextField(labelWithString: t); l.font = f; l.frame = r; l.alignment = a; addSubview(l)
            if a == .right { l.lineBreakMode = .byTruncatingHead }
            teile.append { l.textColor = deck.map($0.withAlphaComponent) ?? $0 }
        }
        if let sy = e.symbol {
            let iv = NSImageView(image: Zeichen.bild(sy)); iv.frame = NSRect(x: 15, y: 7, width: 18, height: 18); addSubview(iv)
            teile.append { iv.contentTintColor = $0 }
        } else { text(e.kuerzel, .systemFont(ofSize: 11.5, weight: .bold), NSRect(x: 12, y: 8, width: 24, height: 16), .center) }
        text(name, .systemFont(ofSize: 13), NSRect(x: 43, y: 7, width: 170, height: 17))
        if !e.kuerzel.isEmpty, e.symbol != nil { text(e.kuerzel, .systemFont(ofSize: 12), NSRect(x: breite - 75, y: 8, width: 60, height: 16), .right, 0.45) }
        faerbe()
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class Slashmenue {
    static let breite: CGFloat = 280, kopf: CGFloat = 26, zeile: CGFloat = 32, rand: CGFloat = 5, eng: CGFloat = 24
    static func hoehe(_ n: Int) -> CGFloat { rand * 2 + kopf + zeile * CGFloat(n) }
    private final class Halter: NSView { override var isFlipped: Bool { true } }

    let glas = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: breite, height: eng))
    let rolle = MenueRolle(), inhalt = MenueAnsicht()
    private let halter = Halter(), marke = NSView(), titel = NSTextField(labelWithString: "")
    private var zeilen: [String: MenueZeile] = [:]
    private var hoch = Zug(eng), markeY = Zug(0), roll = Zug(0), rollt = false
    private var ort = NSPoint.zero, unten = true      // Kante an der Cursorzeile; von dort rollt das Menü ab
    private var ganz: CGFloat = 0, schliesst = false
    private(set) var takt: Bildtakt?
    private var zuletzt = 0.0

    init() {
        glas.cornerRadius = 12; glas.alphaValue = 0
        halter.wantsLayer = true; halter.layer?.cornerRadius = 12; halter.layer?.masksToBounds = true
        rolle.drawsBackground = false; rolle.hasVerticalScroller = false; rolle.documentView = inhalt
        rolle.vonHand = { [weak self] in self?.rollt = false }
        marke.wantsLayer = true; marke.layer?.cornerRadius = 7; marke.layer?.backgroundColor = Farbe.cg(Farbe.nt())
        marke.frame = NSRect(x: Self.rand, y: 0, width: Self.breite - 2 * Self.rand, height: Self.zeile)
        titel.font = .systemFont(ofSize: 11, weight: .semibold); titel.textColor = Farbe.nt(0.4)
        titel.frame = NSRect(x: Self.rand + 10, y: Self.rand + 6, width: 200, height: 16)
        inhalt.addSubview(marke); inhalt.addSubview(titel); halter.addSubview(rolle); glas.contentView = halter
        halter.setFrameSize(glas.frame.size); Glas.veredle(glas, inhalt: halter)
    }

    /// Neuer Stand: alles, was schon zu sehen ist, bewegt sich dorthin.
    func setze(_ eintraege: [Slash.Eintrag], name: (Slash.Eintrag) -> String, titel t: String, wahl: Int) {
        let neu = zeilen.isEmpty
        titel.stringValue = t; ganz = Self.hoehe(eintraege.count)
        var fort = zeilen
        for (i, e) in eintraege.enumerated() {
            let k = e.name + "\n" + e.kuerzel, y = Self.rand + Self.kopf + Self.zeile * CGFloat(i)
            fort[k] = nil
            let z = zeilen[k] ?? MenueZeile(e, name: name(e), breite: Self.breite)
            if zeilen[k] == nil { zeilen[k] = z; inhalt.addSubview(z) }
            z.weg = false; z.alphaValue = 1; z.setFrameOrigin(NSPoint(x: 0, y: y))
        }
        let n = eintraege.count
        // Unterhalb der neuen Liste bleiben alte Zeilen stehen, bis die Kante sie beim Einrollen zudeckt
        for (k, z) in fort { if z.frame.minY < Self.hoehe(n) - Self.rand { z.removeFromSuperview(); zeilen[k] = nil } else { z.weg = true } }
        inhalt.zeileVon = { p in let i = Int(floor((p.y - Self.rand - Self.kopf) / Self.zeile)); return p.x >= 0 && p.x <= Self.breite && i >= 0 && i < n ? i : nil }
        markeY.ziel = Self.rand + Self.kopf + Self.zeile * CGFloat(wahl)
        if neu { markeY.x = markeY.ziel }
    }

    /// Platz an der Cursorzeile. `rahmen` ist die Lage in Ruhe.
    func lege(_ rahmen: NSRect, unten u: Bool, rollen: Bool) {
        unten = u; ort = NSPoint(x: rahmen.minX, y: u ? rahmen.minY : rahmen.maxY); hoch.ziel = rahmen.height
        if rollen {
            let jetzt = rollt ? roll.ziel : rolle.contentView.bounds.minY, oben = markeY.ziel - Self.rand
            roll.ziel = max(0, min(max(jetzt, oben + Self.zeile + 2 * Self.rand - rahmen.height), oben <= Self.rand + Self.kopf ? 0 : oben))
            if !rollt { roll.x = rolle.contentView.bounds.minY; roll.v = 0 }
            rollt = !roll.ruht
        }
        if Bewegung.still { hoch = Zug(hoch.ziel); markeY = Zug(markeY.ziel); roll = Zug(roll.ziel) }
        male(); starte()
    }

    func schliesse() {
        guard !schliesst else { return }
        schliesst = true; inhalt.zeileVon = { _ in nil }
        if !Bewegung.still { hoch.ziel = Self.eng }
        starte()
    }

    private func starte() {
        guard takt == nil else { return }
        zuletzt = 0
        takt = Bildtakt { self.bild($0) }   // hält das Menü, bis es ruht: beim Einrollen kennt es sonst niemand mehr
    }

    private func bild(_ t: Double) -> Bool {
        let dt = zuletzt == 0 ? 1.0 / 120 : min(max(t - zuletzt, 0), 1.0 / 30)   // ein Hänger überspringt nichts, die Bewegung läuft danach weiter
        zuletzt = t
        hoch.schritt(dt, schliesst ? 0.22 : 0.3); markeY.schritt(dt, 0.18); if rollt { roll.schritt(dt, 0.22) }
        var ruhe = hoch.ruht && markeY.ruht && (!rollt || roll.ruht)
        for (k, z) in zeilen where z.weg {
            z.alphaValue = max(0, z.alphaValue - dt / 0.15)
            if z.alphaValue == 0 { z.removeFromSuperview(); zeilen[k] = nil } else { ruhe = false }
        }
        if schliesst {
            let a = Bewegung.still ? glas.alphaValue - dt / 0.12 : min(glas.alphaValue, (hoch.x - Self.eng - 2) / 90)
            glas.alphaValue = max(0, a)
            if a <= 0 { glas.removeFromSuperview(); takt = nil; return false }
        } else if glas.alphaValue < 1 { glas.alphaValue = min(1, glas.alphaValue + dt / 0.08); ruhe = false }
        male()
        if ruhe && !schliesst { rollt = false; takt = nil; return false }
        return true
    }

    private func male() {
        let h = hoch.x, r = NSRect(x: ort.x, y: unten ? ort.y : ort.y - h, width: Self.breite, height: h)
        if glas.frame != r { glas.frame = r }
        if halter.frame.size != r.size { halter.setFrameSize(r.size) }
        // Beim Schrumpfen bleibt der Ausschnitt groß, bis das Glas unten angekommen ist: das Glas deckt ihn zu
        let sicht = NSRect(x: 0, y: 0, width: Self.breite, height: max(schliesst ? rolle.frame.height : hoch.ziel, h))
        if rolle.frame != sicht { rolle.frame = sicht }
        let g = NSSize(width: Self.breite, height: max(ganz, sicht.height))
        if inhalt.frame.size != g { inhalt.setFrameSize(g) }
        if rollt, rolle.contentView.bounds.minY != roll.x { rolle.contentView.scroll(to: NSPoint(x: 0, y: roll.x)) }
        if marke.frame.minY != markeY.x { marke.setFrameOrigin(NSPoint(x: Self.rand, y: markeY.x)) }
        for z in zeilen.values { z.an = !z.weg && abs(z.frame.minY - markeY.x) < Self.zeile / 2 }   // die Schrift kippt, wenn die Markierung unter ihr ist
    }
}
