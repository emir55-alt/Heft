// Tabellen: die Datei bleibt eine GFM-Pipe-Tabelle. Im Editor sind die Zeilen versteckt (wie bei Bildern), darüber liegt ein echtes Raster.
// Jede Änderung wird als kleinster Textunterschied in die Textansicht zurückgeschrieben (Undo, Sichern, Punkt laufen wie sonst).
// shortcut: Zeilen sind einzeilig und fest hoch (kein Umbruch in Zellen), Spaltenbreite folgt dem Inhalt bis zur Textbreite.
import AppKit
import QuartzCore

struct TabZeile { var c: [String]; var orig: String? }   // orig = Originalzeile, solange nichts daran geändert wurde

struct Tab {
    var zeilen: [TabZeile] = []
    var trenn: [String]?            // Zellen der Trennzeile (nil = keine, dann kein Kopf)
    var trennOrig: String?
    var endetMitNL = true
    static let trennRe = try! NSRegularExpression(pattern: "^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")

    static func istTrenn(_ l: String) -> Bool { l.contains("-") && trennRe.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) != nil }

    static func zellen(_ l: String) -> [String] {
        var t = l.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|"), !t.hasSuffix("\\|") { t.removeLast() }
        var aus: [String] = [], cur = "", i = t.startIndex
        while i < t.endIndex {
            let c = t[i], n = t.index(after: i)
            if c == "\\", n < t.endIndex, t[n] == "|" { cur.append("|"); i = t.index(after: n); continue }
            if c == "|" { aus.append(cur.trimmingCharacters(in: .whitespaces)); cur = "" } else { cur.append(c) }
            i = n
        }
        aus.append(cur.trimmingCharacters(in: .whitespaces))
        return aus
    }

    static func zeile(_ c: [String]) -> String { "| " + c.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |" }

    init(_ text: String) {
        endetMitNL = text.hasSuffix("\n")
        var l = text.components(separatedBy: "\n")
        if endetMitNL { l.removeLast() }
        if l.count > 1, Self.istTrenn(l[1]) { trenn = Self.zellen(l[1]); trennOrig = l[1]; l.remove(at: 1) }
        zeilen = l.map { TabZeile(c: Self.zellen($0), orig: $0) }
    }

    var spalten: Int { max(1, zeilen.map(\.c.count).max() ?? 1, trenn?.count ?? 0) }
    var kopf: Bool { trenn != nil }

    mutating func setze(_ r: Int, _ s: Int, _ t: String) {
        while zeilen[r].c.count <= s { zeilen[r].c.append("") }
        zeilen[r].c[s] = t; zeilen[r].orig = nil
    }

    mutating func alleOrigWeg() { for i in zeilen.indices { zeilen[i].orig = nil }; trennOrig = nil }

    mutating func fuegeSpalteEin(_ j: Int) {
        let n = spalten
        alleOrigWeg()
        for i in zeilen.indices { while zeilen[i].c.count < n { zeilen[i].c.append("") }; zeilen[i].c.insert("", at: j) }
        if trenn != nil { while trenn!.count < n { trenn!.append("---") }; trenn!.insert("---", at: j) }
    }

    mutating func loescheSpalte(_ j: Int) {
        alleOrigWeg()
        for i in zeilen.indices where j < zeilen[i].c.count { zeilen[i].c.remove(at: j) }
        if trenn != nil, j < trenn!.count { trenn!.remove(at: j) }
    }

    mutating func dupliziereSpalte(_ j: Int) {
        fuegeSpalteEin(j + 1)
        for i in zeilen.indices { zeilen[i].c[j + 1] = zeilen[i].c[j] }
        if trenn != nil { trenn![j + 1] = trenn![j] }
    }

    mutating func verschiebeSpalte(_ v: Int, _ n: Int) {
        let z = spalten
        alleOrigWeg()
        for i in zeilen.indices { while zeilen[i].c.count < z { zeilen[i].c.append("") }; zeilen[i].c.insert(zeilen[i].c.remove(at: v), at: n) }
        if trenn != nil { while trenn!.count < z { trenn!.append("---") }; trenn!.insert(trenn!.remove(at: v), at: n) }
    }

    func ausrichtung(_ j: Int) -> NSTextAlignment {
        guard let t = trenn, j < t.count else { return .left }
        return t[j].hasSuffix(":") ? (t[j].hasPrefix(":") ? .center : .right) : .left
    }

    mutating func richteAus(_ j: Int, _ a: NSTextAlignment) {
        guard trenn != nil else { return }
        while trenn!.count <= j { trenn!.append("---") }
        trenn![j] = a == .center ? ":---:" : a == .right ? "---:" : "---"; trennOrig = nil
    }

    func text() -> String {
        let n = spalten
        func pad(_ c: [String], _ f: String) -> [String] { c + Array(repeating: f, count: max(0, n - c.count)) }
        var aus: [String] = []
        for (i, z) in zeilen.enumerated() {
            aus.append(z.orig ?? Self.zeile(pad(z.c, "")))
            if i == 0, let t = trenn { aus.append(trennOrig ?? Self.zeile(pad(t, "---"))) }
        }
        return aus.joined(separator: "\n") + (endetMitNL ? "\n" : "")
    }

    /// Anzahl Anzeigezeilen eines Blocks (ohne Trennzeile), für den reservierten Platz.
    static func anzeigezeilen(_ s: NSString, _ b: NSRange) -> Int {
        var n = 0, pos = b.location
        while pos < NSMaxRange(b) { let l = s.lineRange(for: NSRange(location: pos, length: 0)); n += 1; pos = NSMaxRange(l) }
        if n > 1 {
            var z = s.lineRange(for: NSRange(location: b.location, length: 0)); z = s.lineRange(for: NSRange(location: NSMaxRange(z), length: 0))
            if istTrenn(s.substring(with: z).trimmingCharacters(in: .newlines)) { n -= 1 }
        }
        return n
    }
    static let zeilenhoehe: CGFloat = 36
    static func reserviert(_ zeilen: Int) -> CGFloat { 4 + CGFloat(zeilen) * zeilenhoehe + 32 }
}

/// Linien und Kopfgrund als Vektorebenen: Gezeichnetes ließe AppKit beim Rollen in jedem Bild neu malen (je Tabelle 2 ms).
final class Raster: NSView {
    let innen = CALayer(), kopf = CALayer(), linien = CAShapeLayer(), rahmen = CALayer()
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func updateLayer() {
        guard let l = layer else { return }
        if innen.superlayer == nil {
            innen.masksToBounds = true; innen.cornerRadius = 6; linien.fillColor = nil; linien.lineWidth = 1
            innen.addSublayer(kopf); innen.addSublayer(linien); l.addSublayer(innen); l.addSublayer(rahmen)
            rahmen.cornerRadius = 6.5; rahmen.borderWidth = 1
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        linien.contentsScale = window?.backingScaleFactor ?? 2
        (superview as? TabellenAnsicht)?.setzeRaster(self)
        CATransaction.commit()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}

final class Zelle: NSTextField {
    override func didAddSubview(_ v: NSView) { super.didAddSubview(v); v.clipsToBounds = true }   // das innere Etikett, siehe Raster
    var r = 0, s = 0
    private var tabelle: TabellenAnsicht? { superview as? TabellenAnsicht }
    override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { (currentEditor() as? NSTextView)?.insertionPointColor = Farbe.nt(); tabelle?.rahmeEin(r, s) }; return ok }
    override func menu(for e: NSEvent) -> NSMenu? { tabelle?.menue(r, s) }
    /// Beim Tippen liegt der Feldeditor über der Zelle und brächte sonst nur das Textmenü des Systems: Tabellenbefehle davor setzen.
    @objc(textView:menu:forEvent:atIndex:) func textView(_ v: NSTextView, menu: NSMenu, for e: NSEvent, at i: Int) -> NSMenu? {
        guard let m = tabelle?.menue(r, s) else { return menu }
        m.addItem(.separator())
        for p in menu.items { menu.removeItem(p); m.addItem(p) }
        return m
    }
}

enum Achse { case zeile, spalte }

/// Griff am Rand einer Zeile oder Spalte: Klick öffnet das Menü, Ziehen verschiebt.
final class Griff: NSView {
    let achse: Achse
    var index = 0
    private var start: NSPoint?, zieht = false
    private var tabelle: TabellenAnsicht? { superview as? TabellenAnsicht }
    init(_ a: Achse) {
        achse = a; super.init(frame: .zero); wantsLayer = true; alphaValue = 0; clipsToBounds = true
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel(a == .zeile ? T("Zeile bearbeiten oder ziehen", "Edit or drag row") : T("Spalte bearbeiten oder ziehen", "Edit or drag column"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { alphaValue > 0 ? super.hitTest(p) : nil }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func accessibilityPerformPress() -> Bool { menue(); return true }
    private func menue() { tabelle?.menue(achse, index)?.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + 4), in: self) }
    private func ort(_ e: NSEvent) -> NSPoint { superview!.convert(e.locationInWindow, from: nil) }
    override func mouseDown(with e: NSEvent) { start = ort(e); zieht = false }
    override func mouseDragged(with e: NSEvent) {
        guard let a = start, let t = tabelle else { return }
        let p = ort(e), weg = achse == .zeile ? p.y - a.y : p.x - a.x
        if !zieht { guard abs(weg) > 3 else { return }; zieht = true; NSCursor.closedHand.push(); t.ziehBeginn(achse, index) }
        t.ziehe(um: weg)
    }
    override func mouseUp(with e: NSEvent) {
        defer { start = nil; zieht = false }
        if zieht { NSCursor.pop(); tabelle?.ziehEnde() } else if start != nil { menue() }
    }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        Farbe.grund.setFill(); p.fill(); Farbe.nt(0.3).setStroke(); p.lineWidth = 1; p.stroke()
        Farbe.nt(0.75).setFill()
        let (sp, ze) = achse == .zeile ? (2, 3) : (3, 2)
        for a in 0..<sp { for b in 0..<ze { NSBezierPath(ovalIn: NSRect(x: bounds.midX - CGFloat(sp) * 2.5 + CGFloat(a) * 5 + 1.25, y: bounds.midY - CGFloat(ze) * 2.5 + CGFloat(b) * 5 + 1.25, width: 2.5, height: 2.5)).fill() } }
    }
    func poppe() {
        guard !Bewegung.still, let l = layer else { return }
        let m = NSPoint(x: bounds.midX, y: bounds.midY)
        let k = CATransform3DMakeAffineTransform(CGAffineTransform(translationX: m.x, y: m.y).scaledBy(x: 0.4, y: 0.4).translatedBy(x: -m.x, y: -m.y))
        let a = Bewegung.ca(Bewegung.druckF, "transform"); a.fromValue = NSValue(caTransform3D: k); a.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        l.add(a, forKey: "pop")
    }
}

final class Plus: NSView {
    var aktion: () -> Void = {}
    override var isFlipped: Bool { true }
    /// Klickbar, solange die Leiste gewollt sichtbar ist (nicht vom Fade abhängig).
    var sichtbar = false
    private var ueber = false { didSet { animiereHebung() } }
    override func hitTest(_ p: NSPoint) -> NSView? { sichtbar ? super.hitTest(p) : nil }
    override func mouseDown(with e: NSEvent) { aktion() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { ueber = true }
    override func mouseExited(with e: NSEvent) { ueber = false }
    /// Hover: das Teil hebt sich (Schatten wächst, leichte Vergrößerung) statt nur heller zu werden.
    private func animiereHebung() {
        wantsLayer = true
        guard let l = layer else { return }
        l.shadowColor = NSColor.black.cgColor; l.shadowOffset = CGSize(width: 0, height: -3)
        let still = Bewegung.still
        let o = Bewegung.ca(Bewegung.druckF, "shadowOpacity"); o.toValue = ueber ? 0.35 : 0; o.fromValue = l.presentation()?.shadowOpacity ?? l.shadowOpacity
        let r = Bewegung.ca(Bewegung.druckF, "shadowRadius"); r.toValue = ueber ? 7 : 0; r.fromValue = l.presentation()?.shadowRadius ?? l.shadowRadius
        l.shadowOpacity = ueber ? 0.35 : 0; l.shadowRadius = ueber ? 7 : 0
        l.add(o, forKey: "so"); l.add(r, forKey: "sr")
        if !still {
            let m = CGAffineTransform(translationX: bounds.midX, y: bounds.midY).scaledBy(x: 1.08, y: 1.08).translatedBy(x: -bounds.midX, y: -bounds.midY)
            let a = Bewegung.ca(Bewegung.druckF, "transform"); a.fromValue = l.presentation().map { NSValue(caTransform3D: $0.transform) }
            let ziel3 = ueber ? CATransform3DMakeAffineTransform(m) : CATransform3DIdentity
            a.toValue = NSValue(caTransform3D: ziel3); l.transform = ziel3; l.add(a, forKey: "hebung")
        }
        needsDisplay = true
    }
    override func draw(_ r: NSRect) {
        Farbe.nt(0.08).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        let p = NSBezierPath(), m = NSPoint(x: bounds.midX, y: bounds.midY)
        p.move(to: NSPoint(x: m.x - 4, y: m.y)); p.line(to: NSPoint(x: m.x + 4, y: m.y))
        p.move(to: NSPoint(x: m.x, y: m.y - 4)); p.line(to: NSPoint(x: m.x, y: m.y + 4))
        p.lineWidth = 1.5; p.lineCapStyle = .round; Farbe.nt(0.55).setStroke(); p.stroke()
    }
}

final class Aktion: NSObject { let f: () -> Void; init(_ f: @escaping () -> Void) { self.f = f } }

enum Hinweis { case neu(Achse, Int), weg(Achse, Int), zug(Achse, Int, Int) }

final class TabellenAnsicht: NSView, NSTextFieldDelegate {
    weak var tv: Textansicht?
    var bereich = NSRange(location: 0, length: 0)
    var nr = 0   // die wievielte Tabelle der Seite
    /// Auch außer Sicht behalten: hier wird gerade geschrieben, gezogen oder geändert.
    var gebraucht: Bool { gehoben != nil || hinweis != nil || fokusNach != nil || (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }
    var tab = Tab("")
    var felder: [[Zelle]] = []
    var breiten: [CGFloat] = []
    var hinweis: Hinweis?
    var fokusNach: (Int, Int)?
    let rechts = Plus(), unten = Plus()
    let griffZ = Griff(.zeile), griffS = Griff(.spalte)
    static let luft: CGFloat = 10      // Rand links und oben, in dem die Griffe liegen
    // Alles Gezeichnete folgt diesen Federn: Zeilenanfänge, Spaltenanfänge, Gesamtmaß.
    private var ys: [Federwert] = [], xs: [Federwert] = [], breit = Federwert(), hoch = Federwert()
    private let antrieb = Antrieb()
    private var gehoben: (achse: Achse, index: Int, slot: Int, start: CGFloat, bild: NSView)?
    private var losgelassen = false
    private let fokusrahmen = NSView(), raster = Raster()
    // fx/fy: Abstand zur Zelle, so läuft der Rahmen mit, wenn Zeilen nachrücken
    private var fx = Federwert(), fy = Federwert(), fb = Federwert(), fokusort: (Int, Int)?
    static let schrift = NSFont.systemFont(ofSize: Hervorhebung.breite)
    static let fett = NSFont.systemFont(ofSize: Hervorhebung.breite, weight: .semibold)

    var tabellenbreite: CGFloat { breiten.reduce(0, +) }
    var tabellenhoehe: CGFloat { CGFloat(felder.count) * Tab.zeilenhoehe }

    private var quelle = ""
    override var isFlipped: Bool { true }

    init(_ tv: Textansicht) {
        self.tv = tv
        super.init(frame: .zero)
        wantsLayer = true
        setBoundsOrigin(NSPoint(x: -Self.luft, y: -Self.luft))
        fokusrahmen.wantsLayer = true; fokusrahmen.isHidden = true; fokusrahmen.layer?.borderWidth = 1.5; fokusrahmen.layer?.cornerRadius = 5
        raster.wantsLayer = true; raster.clipsToBounds = true
        addSubview(raster); addSubview(fokusrahmen)
        for p in [rechts, unten, griffZ, griffS] { addSubview(p); p.alphaValue = 0 }
        rechts.aktion = { [weak self] in if let s = self { s.spalteEinfuegen(s.tab.spalten) } }
        unten.aktion = { [weak self] in if let s = self { s.zeileEinfuegen(s.tab.zeilen.count) } }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Anzeige

    func lade(_ b: NSRange) {
        guard let tv else { return }
        bereich = b
        let q = (tv.string as NSString).substring(with: b)
        // unveränderte Tabelle (nur verschoben): nichts neu aufbauen, sonst kostet jeder Tastendruck bei vielen Tabellen
        if q == quelle, !felder.isEmpty, hinweis == nil, fokusNach == nil { return }
        quelle = q
        tab = Tab(q)
        let n = tab.spalten
        if tab.zeilen.count != felder.count || n != (felder.first?.count ?? 0) { baue(n) }
        for (r, z) in felder.enumerated() {
            for (s, f) in z.enumerated() {
                let neu = s < tab.zeilen[r].c.count ? tab.zeilen[r].c[s] : ""
                // Leerzeichen am Ende gehören noch dem Tippenden, nicht überschreiben
                if f.stringValue.trimmingCharacters(in: .whitespaces) != neu { f.stringValue = neu }
                f.font = r == 0 && tab.kopf ? Self.fett : Self.schrift
                if f.alignment != tab.ausrichtung(s) { f.alignment = tab.ausrichtung(s) }
            }
        }
        let h = hinweis; hinweis = nil
        layoutTabelle(h)
        if case .neu(let a, let i) = h { blendeEin(a, i) }
        if let (r, s) = fokusNach { fokusNach = nil; fokus(r, s) }
    }

    private func baue(_ n: Int) {
        felder.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        felder = (0..<tab.zeilen.count).map { r in (0..<n).map { s in
            let f = Zelle(); f.r = r; f.s = s
            f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
            f.textColor = Farbe.schrift; f.delegate = self; f.cell?.allowsUndo = false
            f.cell?.usesSingleLineMode = true; f.lineBreakMode = .byTruncatingTail; f.wantsLayer = true
            addSubview(f, positioned: .below, relativeTo: rechts)
            return f
        } }
    }

    func layoutTabelle(_ h: Hinweis? = nil) {
        guard tv != nil, !felder.isEmpty else { return }
        let n = felder[0].count
        var w = [CGFloat](repeating: 90, count: n)
        for (r, z) in tab.zeilen.enumerated() {
            for (s, c) in z.c.enumerated() where s < n { w[s] = max(w[s], (c as NSString).size(withAttributes: [.font: r == 0 && tab.kopf ? Self.fett : Self.schrift]).width + 24) }
        }
        let summe = w.reduce(0, +)
        if summe > Bilder.breite { w = w.map { max(50, $0 * Bilder.breite / summe) } }
        breiten = w
        ys = Self.uebertrage(ys, zu: anfaenge(.zeile), h, .zeile); xs = Self.uebertrage(xs, zu: anfaenge(.spalte), h, .spalte)
        let erst = breit.ziel == 0
        breit.ziel = tabellenbreite; hoch.ziel = tabellenhoehe
        if case .zug(let a, _, let nach) = h, gehoben?.achse == a { gehoben?.index = nach }
        if let (r, s) = fokusort { if r < felder.count, s < n { fb.ziel = breiten[s] } else { rahmeAus() } }
        if erst || Bewegung.still || window == nil { ruhe() } else { bewege() }
        lege()
    }

    func groessen(_ a: Achse) -> [CGFloat] { a == .spalte ? breiten : Array(repeating: Tab.zeilenhoehe, count: felder.count) }
    private func anfaenge(_ a: Achse) -> [CGFloat] { var p: CGFloat = 0; return groessen(a).map { g in defer { p += g }; return p } }

    /// Übernimmt laufende Federn auf die neue Zählung, damit nichts springt. Neues startet auf dem Platz seines Vorgängers.
    static func uebertrage(_ alt: [Federwert], zu ziele: [CGFloat], _ h: Hinweis?, _ achse: Achse) -> [Federwert] {
        guard !alt.isEmpty else { return ziele.map { Federwert(x: $0, v: 0, ziel: $0) } }
        var q = Array(alt.indices)
        switch h {
        case .neu(let a, let i) where a == achse: q.insert(max(0, i - 1), at: min(i, q.count))
        case .weg(let a, let i) where a == achse && i < q.count: q.remove(at: i)
        case .zug(let a, let v, let n) where a == achse && v < q.count: q.insert(q.remove(at: v), at: min(n, q.count - 1))
        default: break
        }
        return ziele.enumerated().map { i, z in var f = alt[i < q.count ? q[i] : alt.count - 1]; f.ziel = z; return f }
    }

    private func ruhe() {
        func fest(_ f: inout Federwert) { f.x = f.ziel; f.v = 0 }
        for i in ys.indices { fest(&ys[i]) }; for i in xs.indices { fest(&xs[i]) }
        fest(&breit); fest(&hoch); fest(&fx); fest(&fy); fest(&fb)
    }

    private func bewege() {
        if Bewegung.still { ruhe(); lege(); senkeAb(); return }
        antrieb.los { [weak self] dt in
            guard let t = self else { return false }
            let f = Bewegung.rueckF
            for i in t.ys.indices { t.ys[i].schritt(dt, f) }; for i in t.xs.indices { t.xs[i].schritt(dt, f) }
            t.breit.schritt(dt, f); t.hoch.schritt(dt, f)
            t.fx.schritt(dt, Bewegung.markeF); t.fy.schritt(dt, Bewegung.markeF); t.fb.schritt(dt, Bewegung.markeF)
            t.lege()
            guard (t.ys + t.xs + [t.breit, t.hoch, t.fx, t.fy, t.fb]).allSatisfy(\.ruht) else { return true }
            t.senkeAb(); return false
        }
    }

    /// Legt alle Teile auf den Stand der Federn.
    private func lege() {
        guard ys.count == felder.count, xs.count == breiten.count else { return }
        for (r, z) in felder.enumerated() { for (s, f) in z.enumerated() {
            f.frame = NSRect(x: xs[s].x + 8, y: ys[r].x + 7, width: breiten[s] - 16, height: 22)
            f.alphaValue = gehoben.map { $0.index == ($0.achse == .zeile ? r : s) } == true ? 0 : 1
        } }
        rechts.frame = NSRect(x: breit.x + 4, y: 0, width: 18, height: hoch.x)
        unten.frame = NSRect(x: 0, y: hoch.x + 4, width: breit.x, height: 18)
        if let g = gehoben { g.bild.setFrameOrigin(g.achse == .zeile ? NSPoint(x: 0, y: ys[g.index].x) : NSPoint(x: xs[g.index].x, y: 0)) }
        if let (r, s) = fokusort, r < ys.count, s < xs.count { fokusrahmen.frame = NSRect(x: xs[s].x + fx.x + 1, y: ys[r].x + fy.x + 1, width: max(4, fb.x - 1), height: Tab.zeilenhoehe - 1) }
        fokusrahmen.layer?.borderColor = Farbe.cg(Farbe.nt(0.7))
        setzeRahmen()
        raster.needsDisplay = true
    }

    /// Die Textlage ändert sich auch nach der Gestaltung noch (TextKit schätzt Höhen), deshalb wird das auch bei jedem Layout/Zeichnen nachgeführt.
    func setzeRahmen() {
        guard let tv, !felder.isEmpty, NSMaxRange(bereich) <= (tv.string as NSString).length, let z = tv.rect(NSRange(location: bereich.location, length: 1)) else { return }
        let l = Self.luft
        let f = NSRect(x: tv.textContainerOrigin.x + tv.textContainer!.lineFragmentPadding - l, y: z.minY - Tab.reserviert(felder.count) + 4 - l, width: max(breit.x, breit.ziel) + 26 + l, height: max(hoch.x, hoch.ziel) + 26 + l)
        if abs(f.minY - frame.minY) > 0.5 || abs(f.minX - frame.minX) > 0.5 || abs(f.width - frame.width) > 0.5 || abs(f.height - frame.height) > 0.5 { frame = f; raster.frame = NSRect(x: 0, y: 0, width: f.width - l, height: f.height - l) }
    }

    func setzeRaster(_ r: Raster) {
        guard ys.count == felder.count, xs.count == breiten.count else { return }
        let w = breit.x, h = hoch.x
        r.rahmen.frame = NSRect(x: 0, y: 0, width: w, height: h); r.rahmen.borderColor = Farbe.cg(Farbe.nt(0.14))
        r.innen.frame = NSRect(x: 0.5, y: 0.5, width: max(0, w - 1), height: max(0, h - 1))
        r.innen.bounds.origin = CGPoint(x: 0.5, y: 0.5)   // innen gelten dieselben Koordinaten wie außen
        r.kopf.frame = NSRect(x: 0, y: 0, width: w, height: Tab.zeilenhoehe)
        r.kopf.backgroundColor = Farbe.cg(Farbe.nt(0.06)); r.kopf.isHidden = !tab.kopf
        let l = CGMutablePath()
        func strich(_ a: Achse, _ p: CGFloat) {
            guard p > 0.5 else { return }
            l.move(to: a == .zeile ? CGPoint(x: 0, y: p) : CGPoint(x: p, y: 0)); l.addLine(to: a == .zeile ? CGPoint(x: w, y: p) : CGPoint(x: p, y: h))
        }
        for (a, fs) in [(Achse.zeile, ys), (.spalte, xs)] {
            let zug = gehoben?.achse == a, g = groessen(a)
            for (i, f) in fs.enumerated() where !zug || i != gehoben?.index { strich(a, f.x); if zug { strich(a, f.x + g[i]) } }   // beim Ziehen auch die Unterkante, sonst fehlt sie an der Lücke
        }
        r.linien.path = l; r.linien.strokeColor = Farbe.cg(Farbe.nt(0.14))
    }

    // MARK: Maus

    override func hitTest(_ p: NSPoint) -> NSView? {
        let v = super.hitTest(p)
        if let v, v !== self { return v }
        return NSRect(x: 0, y: 0, width: tabellenbreite, height: tabellenhoehe).contains(convert(p, from: superview)) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { zeigeKnoepfe(true); mouseMoved(with: e) }
    override func mouseExited(with e: NSEvent) { if gehoben == nil { zeigeKnoepfe(false); zeigeGriffe(nil) } }
    override func mouseMoved(with e: NSEvent) {
        guard gehoben == nil else { return }
        // Über dem Griff selbst (halb außerhalb) bleibt die nächste Zelle gemeint
        let p = convert(e.locationInWindow, from: nil)
        zeigeGriffe(zelle(NSPoint(x: p.x < 0 ? 1 : p.x, y: p.y < 0 ? 1 : p.y)))
    }

    func zeigeKnoepfe(_ an: Bool) {
        NSAnimationContext.runAnimationGroup { c in c.duration = Bewegung.still ? 0.1 : 0.16; rechts.animator().alphaValue = an ? 1 : 0; unten.animator().alphaValue = an ? 1 : 0 }
        if an, !rechts.sichtbar, !Bewegung.still {
            for (p, pfad) in [(rechts, "transform.translation.x"), (unten, "transform.translation.y")] { let a = Bewegung.ca(Bewegung.aufF, pfad); a.fromValue = -16; a.toValue = 0; p.layer?.add(a, forKey: "ein") }
        }
        rechts.sichtbar = an; unten.sichtbar = an
    }

    func zeigeGriffe(_ z: (Int, Int)?) {
        guard let (r, s) = z, r < ys.count, s < xs.count else { griffZ.alphaValue = 0; griffS.alphaValue = 0; return }
        func setze(_ g: Griff, _ i: Int, _ f: NSRect) {
            let neu = g.alphaValue == 0 || g.index != i
            g.index = i; g.frame = f; g.alphaValue = 1; g.needsDisplay = true
            if neu { g.poppe() }
        }
        setze(griffZ, r, NSRect(x: -7, y: ys[r].ziel + 7, width: 14, height: 22))
        setze(griffS, s, NSRect(x: xs[s].ziel + breiten[s] / 2 - 11, y: -7, width: 22, height: 14))
    }

    // MARK: Fokusrahmen

    /// Der Rahmen gleitet von Zelle zu Zelle; beim ersten Fokus erscheint er direkt an seinem Platz.
    func rahmeEin(_ r: Int, _ s: Int) {
        guard r < ys.count, s < xs.count else { return }
        let vor = fokusort
        fokusort = (r, s); fb.ziel = breiten[s]
        if let (a, b) = vor, a < ys.count, b < xs.count { fx.x += xs[b].x - xs[s].x; fy.x += ys[a].x - ys[r].x; bewege() }
        else { fx = Federwert(); fy = Federwert(); fb = Federwert(x: fb.ziel, v: 0, ziel: fb.ziel); fokusrahmen.isHidden = false; lege() }
    }
    private func rahmeAus() { fokusort = nil; fokusrahmen.isHidden = true }
    func controlTextDidEndEditing(_ n: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let t = self, !t.felder.joined().contains(where: { $0.currentEditor() != nil }) else { return }
            t.rahmeAus()
        }
    }

    // MARK: Ziehen
    // shortcut: beim Ziehen scrollt der Text nicht mit; nötig erst bei Tabellen, die höher als das Fenster sind.

    private func rechteck(_ a: Achse, _ i: Int) -> NSRect {
        a == .zeile ? NSRect(x: 0, y: ys[i].x, width: tabellenbreite, height: Tab.zeilenhoehe) : NSRect(x: xs[i].x, y: 0, width: breiten[i], height: tabellenhoehe)
    }

    /// Bild eines Ausschnitts auf deckendem Grund, ohne Griffe und Knöpfe.
    private func abbild(_ r: NSRect) -> NSView? {
        let weg = [rechts, unten, griffZ, griffS, fokusrahmen], vorher = weg.map(\.isHidden)
        weg.forEach { $0.isHidden = true }; defer { zip(weg, vorher).forEach { $0.isHidden = $1 } }
        guard r.width >= 1, r.height >= 1, let rep = bitmapImageRepForCachingDisplay(in: r) else { return nil }
        cacheDisplay(in: r, to: rep)
        let v = NSView(frame: r); v.wantsLayer = true
        v.layer?.backgroundColor = Farbe.cg(Farbe.grund); v.layer?.contents = rep.cgImage
        return v
    }

    func ziehBeginn(_ a: Achse, _ i: Int) {
        senkeAb()
        guard i < groessen(a).count, let b = abbild(rechteck(a, i)) else { return }
        window?.makeFirstResponder(tv); rahmeAus(); zeigeGriffe(nil); zeigeKnoepfe(false)
        addSubview(b); gehoben = (a, i, i, a == .zeile ? ys[i].x : xs[i].x, b); losgelassen = false
        hebe(b, true); lege()
    }

    private func hebe(_ v: NSView, _ an: Bool) {
        guard let l = v.layer else { return }
        l.shadowColor = NSColor.black.cgColor; l.shadowOffset = CGSize(width: 0, height: -4); l.shadowRadius = 10; l.cornerRadius = 5
        let m = NSPoint(x: v.bounds.midX, y: v.bounds.midY), g: CGFloat = an && !Bewegung.still ? 1.025 : 1
        let ziel = CATransform3DMakeAffineTransform(CGAffineTransform(translationX: m.x, y: m.y).scaledBy(x: g, y: g).translatedBy(x: -m.x, y: -m.y))
        let t = Bewegung.ca(Bewegung.druckF, "transform"); t.fromValue = NSValue(caTransform3D: l.transform); t.toValue = NSValue(caTransform3D: ziel)
        let o = Bewegung.ca(Bewegung.gleitF, "shadowOpacity"); o.fromValue = l.shadowOpacity; o.toValue = an ? 0.5 : 0
        l.transform = ziel; l.shadowOpacity = an ? 0.5 : 0; l.borderWidth = 1; l.borderColor = Farbe.cg(Farbe.nt(an ? 0.45 : 0.14))
        l.add(t, forKey: "heben"); l.add(o, forKey: "schatten")
    }

    /// Das Gehobene folgt der Maus, die anderen machen an der neuen Stelle Platz.
    func ziehe(um weg: CGFloat) {
        guard var g = gehoben, !losgelassen else { return }
        let gr = groessen(g.achse), ort = min(max(-8, g.start + weg), gr.reduce(0, +) - gr[g.index] + 8)
        var slot = 0, p: CGFloat = 0
        for i in gr.indices where i != g.index { if ort > p + gr[i] / 2 { slot += 1 }; p += gr[i] }
        g.slot = slot; gehoben = g
        var platz = 0; p = 0
        func ziel(_ i: Int, _ z: CGFloat, fest: Bool) {
            func setze(_ f: inout Federwert) { f.ziel = z; if fest { f.x = z; f.v = 0 } }
            if g.achse == .zeile { setze(&ys[i]) } else { setze(&xs[i]) }
        }
        for i in gr.indices where i != g.index {
            if platz == slot { p += gr[g.index] }
            ziel(i, p, fest: false); p += gr[i]; platz += 1
        }
        ziel(g.index, ort, fest: true)
        lege(); bewege()
    }

    func ziehEnde() {
        guard let g = gehoben, !losgelassen else { return }
        losgelassen = true; hebe(g.bild, false)
        if g.slot == g.index { layoutTabelle(); return }
        verschiebe(g.achse, g.index, g.slot)
    }

    /// Räumt das Abbild weg, sobald alles liegt.
    private func senkeAb() {
        guard let g = gehoben, losgelassen else { return }
        gehoben = nil; losgelassen = false; g.bild.removeFromSuperview(); lege()
    }

    func zelle(_ p: NSPoint) -> (Int, Int)? {
        guard !felder.isEmpty, p.x >= 0, p.y >= 0, p.x < tabellenbreite, p.y < tabellenhoehe else { return nil }
        var x: CGFloat = 0, s = 0
        while s < breiten.count - 1, x + breiten[s] <= p.x { x += breiten[s]; s += 1 }
        return (Int(p.y / Tab.zeilenhoehe), s)
    }

    override func mouseDown(with e: NSEvent) { if let (r, s) = zelle(convert(e.locationInWindow, from: nil)) { fokus(r, s) } }

    override func menu(for e: NSEvent) -> NSMenu? { zelle(convert(e.locationInWindow, from: nil)).flatMap { menue($0.0, $0.1) } }

    func menue(_ a: Achse, _ i: Int) -> NSMenu? { a == .zeile ? menue(i, nil) : menue(nil, i) }

    /// Ein Menü für alles: Rechtsklick in der Zelle zeigt Zeile und Spalte, ein Griff nur seine Achse.
    func menue(_ r: Int?, _ s: Int?) -> NSMenu? {
        let m = NSMenu(); m.autoenablesItems = false
        func punkt(_ t: String, _ bild: String, _ an: Bool = true, in ziel: NSMenu? = nil, haken: Bool = false, _ f: @escaping () -> Void) {
            let i = NSMenuItem(title: t, action: #selector(menuPunkt(_:)), keyEquivalent: ""); i.target = self; i.representedObject = Aktion(f); i.isEnabled = an
            i.image = NSImage(systemSymbolName: bild, accessibilityDescription: nil); i.state = haken ? .on : .off; (ziel ?? m).addItem(i)
        }
        if let r {
            punkt(T("Zeile darüber einfügen", "Insert Row Above"), "arrow.up.to.line") { self.zeileEinfuegen(r) }
            punkt(T("Zeile darunter einfügen", "Insert Row Below"), "arrow.down.to.line") { self.zeileEinfuegen(r + 1) }
            punkt(T("Zeile duplizieren", "Duplicate Row"), "plus.square.on.square") { self.dupliziere(.zeile, r) }
            punkt(T("Zeile nach oben", "Move Row Up"), "arrow.up", r > 0) { self.verschiebe(.zeile, r, r - 1) }
            punkt(T("Zeile nach unten", "Move Row Down"), "arrow.down", r + 1 < tab.zeilen.count) { self.verschiebe(.zeile, r, r + 1) }
            m.addItem(.separator())
        }
        if let s {
            punkt(T("Spalte links einfügen", "Insert Column Left"), "arrow.left.to.line") { self.spalteEinfuegen(s) }
            punkt(T("Spalte rechts einfügen", "Insert Column Right"), "arrow.right.to.line") { self.spalteEinfuegen(s + 1) }
            punkt(T("Spalte duplizieren", "Duplicate Column"), "plus.square.on.square") { self.dupliziere(.spalte, s) }
            punkt(T("Spalte nach links", "Move Column Left"), "arrow.left", s > 0) { self.verschiebe(.spalte, s, s - 1) }
            punkt(T("Spalte nach rechts", "Move Column Right"), "arrow.right", s + 1 < tab.spalten) { self.verschiebe(.spalte, s, s + 1) }
            let aus = NSMenuItem(title: T("Spalte ausrichten", "Align Column"), action: nil, keyEquivalent: ""), u = NSMenu(); u.autoenablesItems = false
            aus.image = NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil); aus.submenu = u; aus.isEnabled = tab.kopf; m.addItem(aus)
            for (t, b, a) in [(T("Links", "Left"), "text.alignleft", NSTextAlignment.left), (T("Mitte", "Center"), "text.aligncenter", .center), (T("Rechts", "Right"), "text.alignright", .right)] {
                punkt(t, b, in: u, haken: tab.ausrichtung(s) == a) { self.aendere { $0.richteAus(s, a) } }
            }
            m.addItem(.separator())
        }
        if let r { punkt(T("Zeile löschen", "Delete Row"), "trash", tab.zeilen.count > 1) { self.zeileLoeschen(r) } }
        if let s { punkt(T("Spalte löschen", "Delete Column"), "trash", tab.spalten > 1) { self.spalteLoeschen(s) } }
        punkt(T("Tabelle löschen", "Delete Table"), "trash") { self.tabelleLoeschen() }
        return m
    }
    @objc func menuPunkt(_ i: NSMenuItem) { (i.representedObject as? Aktion)?.f() }

    // MARK: Bearbeiten

    /// `ende`: nil = ganzen Zellinhalt markieren (Tab), true/false = Cursor ans Ende/an den Anfang (Pfeiltasten).
    func fokus(_ r: Int, _ s: Int, ende: Bool? = nil) {
        guard r >= 0, r < felder.count, s >= 0, s < felder[r].count else { return }
        let f = felder[r][s]
        window?.makeFirstResponder(f)
        if let ende, let ed = f.currentEditor() { ed.selectedRange = NSRange(location: ende ? (f.stringValue as NSString).length : 0, length: 0) }
    }

    func fokusZeile(bei ort: Int) {
        let s = tv?.string as NSString? ?? ""
        var li = 0, p = bereich.location
        while p < ort, p < s.length { if s.character(at: p) == 0x0A { li += 1 }; p += 1 }
        fokus(tab.kopf && li >= 2 ? li - 1 : tab.kopf && li == 1 ? 0 : li, 0)
    }

    /// Schreibt die geänderte Tabelle zurück. Hinweis und Fokus greifen in `lade`, das der Textwechsel auslöst.
    private func aendere(hinweis h: Hinweis? = nil, fokus f: (Int, Int)? = nil, _ aend: (inout Tab) -> Void) {
        guard let tv, NSMaxRange(bereich) <= (tv.string as NSString).length else { return }
        var t = Tab((tv.string as NSString).substring(with: bereich))
        aend(&t)
        hinweis = h; fokusNach = f
        tv.ersetzeDiff(bereich, t.text())
        if hinweis != nil || fokusNach != nil { hinweis = nil; if let f = fokusNach { fokusNach = nil; fokus(f.0, f.1) } }
    }

    func zeileEinfuegen(_ i: Int) {
        aendere(hinweis: .neu(.zeile, i), fokus: (i, 0)) { t in
            t.zeilen.insert(TabZeile(c: Array(repeating: "", count: t.spalten), orig: nil), at: min(i, t.zeilen.count))
        }
    }

    func spalteEinfuegen(_ j: Int) { aendere(hinweis: .neu(.spalte, j), fokus: (0, j)) { $0.fuegeSpalteEin(min(j, $0.spalten)) } }

    /// Die letzte Zeile und die letzte Spalte bleiben, damit die Tabelle nie ungefragt verschwindet.
    func zeileLoeschen(_ i: Int) {
        guard tab.zeilen.count > 1 else { NSSound.beep(); return }
        falteZu(.zeile, i)
        aendere(hinweis: .weg(.zeile, i), fokus: (min(i, tab.zeilen.count - 2), 0)) { $0.zeilen.remove(at: i) }
    }

    func spalteLoeschen(_ j: Int) {
        guard tab.spalten > 1 else { NSSound.beep(); return }
        falteZu(.spalte, j)
        aendere(hinweis: .weg(.spalte, j), fokus: (0, min(j, tab.spalten - 2))) { $0.loescheSpalte(j) }
    }

    func dupliziere(_ a: Achse, _ i: Int) {
        aendere(hinweis: .neu(a, i + 1), fokus: a == .zeile ? (i + 1, 0) : (0, i + 1)) { t in
            if a == .zeile { t.zeilen.insert(t.zeilen[i], at: i + 1) } else { t.dupliziereSpalte(i) }
        }
    }

    func verschiebe(_ a: Achse, _ v: Int, _ n: Int) {
        guard v != n, groessen(a).indices.contains(v), groessen(a).indices.contains(n) else { return }
        aendere(hinweis: .zug(a, v, n)) { t in
            if a == .zeile { t.zeilen.insert(t.zeilen.remove(at: v), at: n) } else { t.verschiebeSpalte(v, n) }
        }
        // Gleicher Inhalt (z. B. zwei leere Zeilen): der Text blieb gleich, dann federt nur alles auf seinen Platz
        layoutTabelle()
    }

    func tabelleLoeschen() {
        guard let tv, NSMaxRange(bereich) <= (tv.string as NSString).length else { return }
        let ort = bereich.location
        if let b = abbild(NSRect(x: 0, y: 0, width: tabellenbreite, height: tabellenhoehe)) { b.frame = tv.convert(b.frame, from: self); Self.schrumpfe(b, in: tv, .zeile) }
        window?.makeFirstResponder(tv)
        tv.ersetzeDiff(bereich, "")
        tv.setSelectedRange(NSRange(location: min(ort, (tv.string as NSString).length), length: 0))
    }

    func verlasse(unten: Bool) { tv?.tabelleVerlassen(bereich, unten: unten) }

    func controlTextDidChange(_ n: Notification) {
        guard let f = n.object as? Zelle else { return }
        aendere { $0.setze(f.r, f.s, f.stringValue) }
    }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard let f = c as? Zelle else { return false }
        let (r, s, z, n) = (f.r, f.s, felder.count, felder[0].count)
        switch sel {
        case #selector(NSResponder.insertTab(_:)):
            if s + 1 < n { fokus(r, s + 1) } else if r + 1 < z { fokus(r + 1, 0) } else { zeileEinfuegen(z) }
        case #selector(NSResponder.insertBacktab(_:)):
            if s > 0 { fokus(r, s - 1) } else if r > 0 { fokus(r - 1, n - 1) }
        case #selector(NSResponder.insertNewline(_:)):
            if r + 1 < z { fokus(r + 1, s) } else { zeileEinfuegen(z) }
        case #selector(NSResponder.moveUp(_:)): if r > 0 { fokus(r - 1, s) } else { verlasse(unten: false) }
        case #selector(NSResponder.moveDown(_:)): if r + 1 < z { fokus(r + 1, s) } else { verlasse(unten: true) }
        case #selector(NSResponder.moveLeft(_:)):
            let a = textView.selectedRange(); guard a.length == 0, a.location == 0 else { return false }
            if s > 0 { fokus(r, s - 1, ende: true) } else if r > 0 { fokus(r - 1, n - 1, ende: true) } else { verlasse(unten: false) }
        case #selector(NSResponder.moveRight(_:)):
            let a = textView.selectedRange(); guard a.length == 0, a.location == (textView.string as NSString).length else { return false }
            if s + 1 < n { fokus(r, s + 1, ende: false) } else if r + 1 < z { fokus(r + 1, 0, ende: false) } else { verlasse(unten: true) }
        case #selector(NSResponder.cancelOperation(_:)): verlasse(unten: true)
        default: return false
        }
        return true
    }

    // ⌘Z / ⇧⌘Z gehören dem Text (die Zelle selbst merkt sich nichts).
    @objc func undo(_ s: Any?) { tv?.undoManager?.undo() }
    @objc func redo(_ s: Any?) { tv?.undoManager?.redo() }

    // MARK: Bewegung

    private func blendeEin(_ a: Achse, _ i: Int) {
        for f in a == .zeile ? (i < felder.count ? felder[i] : []) : felder.compactMap({ i < $0.count ? $0[i] : nil }) {
            let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.2; f.layer?.add(o, forKey: "ein")
        }
    }

    /// Das Gelöschte faltet sich im Takt der nachrückenden Nachbarn zusammen.
    private func falteZu(_ a: Achse, _ i: Int) { if let b = abbild(rechteck(a, i)) { Self.schrumpfe(b, in: self, a) } }

    private static func schrumpfe(_ b: NSView, in dach: NSView, _ a: Achse) {
        guard !Bewegung.still else { return }
        let huelle = NSView(frame: b.frame), voll = b.frame.size
        huelle.wantsLayer = true; huelle.layer?.masksToBounds = true; huelle.layer?.zPosition = 2
        b.frame.origin = .zero; huelle.addSubview(b); dach.addSubview(huelle)
        Bewegung.takte(0.5, { [weak huelle] t in
            let p = CGFloat(max(0, 1 - Bewegung.wert(Bewegung.rueckF, t)))
            huelle?.setFrameSize(a == .zeile ? NSSize(width: voll.width, height: voll.height * p) : NSSize(width: voll.width * p, height: voll.height))
            huelle?.alphaValue = p
        }, fertig: { [weak huelle] in huelle?.removeFromSuperview() })
    }
}

extension Textansicht {
    /// Ersetzt `r` durch `neu`, aber nur den Teil, der sich wirklich unterscheidet (eine geänderte Zeile bleibt eine geänderte Zeile).
    func ersetzeDiff(_ r: NSRange, _ neu: String) {
        let alt = (string as NSString).substring(with: r) as NSString, n = neu as NSString
        let m = min(alt.length, n.length)
        var p = 0
        while p < m, alt.character(at: p) == n.character(at: p) { p += 1 }
        if p > 0, UTF16.isLeadSurrogate(alt.character(at: p - 1)) { p -= 1 }
        var s = 0
        while s < m - p, alt.character(at: alt.length - 1 - s) == n.character(at: n.length - 1 - s) { s += 1 }
        if s > 0, UTF16.isTrailSurrogate(alt.character(at: alt.length - s)) { s -= 1 }
        let rr = NSRange(location: r.location + p, length: alt.length - p - s)
        let t = n.substring(with: NSRange(location: p, length: n.length - p - s))
        guard rr.length > 0 || !t.isEmpty else { return }
        schreibtTabelle = true; defer { schreibtTabelle = false }
        if shouldChangeText(in: rr, replacementString: t) { replaceCharacters(in: rr, with: t); didChangeText() }
    }

    /// Nach jeder Gestaltung: je Tabelle nahe am sichtbaren Text (und der um `ort`) eine Rasteransicht am reservierten Platz.
    /// Die übrigen haben nur ihren Platz im Text: hunderte Ansichten geht AppKit in jedem Bild einzeln durch.
    func ordneTabellen(auch ort: Int? = nil) {
        let len = (string as NSString).length
        let bl = gestaltung.tabellen.filter { NSMaxRange($0) <= len }
        let nah = sichtnah, weit = NSRange(location: max(0, nah.location - 3000), length: nah.length + 6000)
        var alt = Dictionary(uniqueKeysWithValues: tabellenAnsichten.map { ($0.nr, $0) })
        var neu: [TabellenAnsicht] = []
        for (i, b) in bl.enumerated() {
            if let a = alt[i] { if weit.trifft(b) || a.gebraucht { alt[i] = nil; neu.append(a) } }
            else if nah.trifft(b) || ort.map({ NSLocationInRange($0, b) }) == true { let a = TabellenAnsicht(self); a.nr = i; neu.append(a) }
        }
        tabellenAnsichten = neu   // vor dem Laden: das ändert die Texthöhe und ruft über setFrameSize wieder hierher
        alt.values.forEach { $0.removeFromSuperview() }
        for a in neu {
            if a.superview == nil { addSubview(a) }
            if a.nr < bl.count { a.lade(bl[a.nr]) }
        }
        DispatchQueue.main.async { [weak self] in self?.rahmenNachfuehren() }
    }

    /// Beim Rollen: Tabellen in der Nähe holen und neu positionieren (rect() erzwingt Layout, bei vielen Tabellen zu teuer pro Taste).
    func rahmenNachfuehren(holen: Bool = false) {
        guard !gestaltung.tabellen.isEmpty else { return }
        let nah = sichtnah
        if holen {
            let da = Set(tabellenAnsichten.map(\.bereich.location)), len = (string as NSString).length
            if gestaltung.tabellen.contains(where: { nah.trifft($0) && NSMaxRange($0) <= len && !da.contains($0.location) }) { ordneTabellen() }
        }
        for t in tabellenAnsichten where nah.trifft(t.bereich) { t.setzeRahmen() }
    }

    /// Die Ansicht der Tabelle um `ort`, auch wenn sie noch außer Sicht ist.
    func tabelle(um ort: Int) -> TabellenAnsicht? {
        guard gestaltung.tabellen.contains(where: { NSLocationInRange(ort, $0) }) else { return nil }
        func da() -> TabellenAnsicht? { tabellenAnsichten.first { NSLocationInRange(ort, $0.bereich) } }
        if da() == nil { ordneTabellen(auch: ort) }
        return da()
    }

    /// Zeichenbereich um den sichtbaren Text. Alles andere weder messen noch zeichnen: rect() erzwingt Layout bis dorthin.
    var sichtnah: NSRange {
        guard let vp = textLayoutManager?.textViewportLayoutController.viewportRange, let cm = textLayoutManager?.textContentManager else { return NSRange(location: 0, length: (string as NSString).length + 1) }
        let a = cm.offset(from: cm.documentRange.location, to: vp.location), e = cm.offset(from: cm.documentRange.location, to: vp.endLocation)
        return NSRange(location: max(0, a - 3000), length: e - a + 6000)
    }

    /// Cursor per Tastatur in eine versteckte Tabellenzeile geraten: stattdessen in die Rasterzelle.
    func tabelleUmleiten() {
        guard umleiten, !schreibtTabelle, window?.firstResponder === self else { return }
        let a = selectedRange()
        tabelle(um: a.location)?.fokusZeile(bei: a.location)
    }

    /// "/Tabelle": Fokus in die erste Kopfzelle der Tabelle ab `ort`.
    func tabelleFokus(ab ort: Int) { tabellenAnsichten.first { $0.bereich.location >= ort }?.fokus(0, 0) }

    /// Esc/Pfeil aus der Tabelle: Cursor in den Text darunter oder darüber (Leerzeile wird bei Bedarf angelegt).
    func tabelleVerlassen(_ b: NSRange, unten: Bool) {
        let s = string as NSString
        var ziel = unten ? NSMaxRange(b) : b.location
        let braucht = unten ? (NSMaxRange(b) >= s.length && s.length > 0 && s.character(at: s.length - 1) != 0x0A) : b.location <= max(gestaltung.kopfEnde, 0)
        if braucht { ersetzeDiff(NSRange(location: ziel, length: 0), "\n"); if unten { ziel += 1 } }
        else if !unten { ziel -= 1 }
        umleiten = false; defer { umleiten = true }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: max(0, ziel), length: 0)); scrollRangeToVisible(selectedRange())
    }
}

extension NSRange {
    func trifft(_ r: NSRange) -> Bool { NSIntersectionRange(self, r).length > 0 || NSLocationInRange(r.location, self) }
}
