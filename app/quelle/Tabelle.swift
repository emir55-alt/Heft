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
    var r = 0, s = 0
    override func didAddSubview(_ v: NSView) { super.didAddSubview(v); v.clipsToBounds = true }   // das innere Etikett, siehe Raster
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

enum Hinweis { case zeile(Int, neu: Bool), spalte(Int, neu: Bool) }

final class TabellenAnsicht: NSView, NSTextFieldDelegate {
    weak var tv: Textansicht?
    var bereich = NSRange(location: 0, length: 0)
    var tab = Tab("")
    var felder: [[Zelle]] = []
    var breiten: [CGFloat] = []
    var hinweis: Hinweis?
    var fokusNach: (Int, Int)?
    let rechts = Plus(), unten = Plus()
    private let raster = Raster()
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
        raster.wantsLayer = true; raster.clipsToBounds = true
        addSubview(raster)
        for p in [rechts, unten] { addSubview(p); p.alphaValue = 0 }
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
            }
        }
        layoutTabelle()
        if let h = hinweis { animiere(h); hinweis = nil }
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

    func layoutTabelle() {
        guard let tv, !felder.isEmpty else { return }
        let n = felder[0].count
        var w = [CGFloat](repeating: 90, count: n)
        for (r, z) in tab.zeilen.enumerated() {
            for (s, c) in z.c.enumerated() where s < n { w[s] = max(w[s], (c as NSString).size(withAttributes: [.font: r == 0 && tab.kopf ? Self.fett : Self.schrift]).width + 24) }
        }
        let summe = w.reduce(0, +)
        if summe > Bilder.breite { w = w.map { max(50, $0 * Bilder.breite / summe) } }
        breiten = w
        var x: CGFloat = 0
        for s in 0..<n {
            for r in 0..<felder.count { felder[r][s].frame = NSRect(x: x + 8, y: CGFloat(r) * Tab.zeilenhoehe + 7, width: w[s] - 16, height: 22) }
            x += w[s]
        }
        rechts.frame = NSRect(x: tabellenbreite + 4, y: 0, width: 18, height: tabellenhoehe)
        unten.frame = NSRect(x: 0, y: tabellenhoehe + 4, width: tabellenbreite, height: 18)
        setzeRahmen()
        raster.needsDisplay = true
    }

    /// Die Textlage ändert sich auch nach der Gestaltung noch (TextKit schätzt Höhen), deshalb wird das auch bei jedem Layout/Zeichnen nachgeführt.
    func setzeRahmen() {
        guard let tv, !felder.isEmpty, NSMaxRange(bereich) <= (tv.string as NSString).length, let z = tv.rect(NSRange(location: bereich.location, length: 1)) else { return }
        let f = NSRect(x: tv.textContainerOrigin.x + tv.textContainer!.lineFragmentPadding, y: z.minY - Tab.reserviert(felder.count) + 4, width: tabellenbreite + 26, height: tabellenhoehe + 26)
        if abs(f.minY - frame.minY) > 0.5 || abs(f.minX - frame.minX) > 0.5 || abs(f.width - frame.width) > 0.5 || abs(f.height - frame.height) > 0.5 { frame = f; raster.frame = bounds }
    }

    func setzeRaster(_ r: Raster) {
        guard !felder.isEmpty else { return }
        let w = tabellenbreite, h = tabellenhoehe
        r.rahmen.frame = NSRect(x: 0, y: 0, width: w, height: h); r.rahmen.borderColor = Farbe.cg(Farbe.nt(0.14))
        r.innen.frame = NSRect(x: 0.5, y: 0.5, width: max(0, w - 1), height: max(0, h - 1))
        r.innen.bounds.origin = CGPoint(x: 0.5, y: 0.5)   // innen gelten dieselben Koordinaten wie außen
        r.kopf.frame = NSRect(x: 0, y: 0, width: w, height: Tab.zeilenhoehe)
        r.kopf.backgroundColor = Farbe.cg(Farbe.nt(0.06)); r.kopf.isHidden = !tab.kopf
        let l = CGMutablePath()
        for r in 1..<max(1, felder.count) { l.move(to: CGPoint(x: 0, y: CGFloat(r) * Tab.zeilenhoehe)); l.addLine(to: CGPoint(x: w, y: CGFloat(r) * Tab.zeilenhoehe)) }
        var x: CGFloat = 0
        for b in breiten.dropLast() { x += b; l.move(to: CGPoint(x: x, y: 0)); l.addLine(to: CGPoint(x: x, y: h)) }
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
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { zeigeKnoepfe(true) }
    override func mouseExited(with e: NSEvent) { zeigeKnoepfe(false) }

    func zeigeKnoepfe(_ an: Bool) {
        NSAnimationContext.runAnimationGroup { c in c.duration = Bewegung.still ? 0.1 : 0.16; rechts.animator().alphaValue = an ? 1 : 0; unten.animator().alphaValue = an ? 1 : 0 }
        rechts.sichtbar = an; unten.sichtbar = an
    }

    func zelle(_ p: NSPoint) -> (Int, Int)? {
        guard !felder.isEmpty, p.x >= 0, p.y >= 0, p.x < tabellenbreite, p.y < tabellenhoehe else { return nil }
        var x: CGFloat = 0, s = 0
        while s < breiten.count - 1, x + breiten[s] <= p.x { x += breiten[s]; s += 1 }
        return (Int(p.y / Tab.zeilenhoehe), s)
    }

    override func mouseDown(with e: NSEvent) { if let (r, s) = zelle(convert(e.locationInWindow, from: nil)) { fokus(r, s) } }

    override func menu(for e: NSEvent) -> NSMenu? {
        guard let (r, s) = zelle(convert(e.locationInWindow, from: nil)) else { return nil }
        let m = NSMenu()
        func punkt(_ t: String, _ an: Bool = true, _ f: @escaping () -> Void) {
            let i = NSMenuItem(title: t, action: #selector(menuPunkt(_:)), keyEquivalent: ""); i.target = self; i.representedObject = Aktion(f); i.isEnabled = an; m.addItem(i)
        }
        punkt(T("Zeile darüber einfügen", "Insert Row Above")) { self.zeileEinfuegen(r) }
        punkt(T("Zeile darunter einfügen", "Insert Row Below")) { self.zeileEinfuegen(r + 1) }
        punkt(T("Spalte links einfügen", "Insert Column Left")) { self.spalteEinfuegen(s) }
        punkt(T("Spalte rechts einfügen", "Insert Column Right")) { self.spalteEinfuegen(s + 1) }
        m.addItem(.separator())
        punkt(T("Zeile löschen", "Delete Row"), tab.zeilen.count > 1) { self.zeileLoeschen(r) }
        punkt(T("Spalte löschen", "Delete Column"), tab.spalten > 1) { self.spalteLoeschen(s) }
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
        aendere(hinweis: .zeile(i, neu: true), fokus: (i, 0)) { t in
            t.zeilen.insert(TabZeile(c: Array(repeating: "", count: t.spalten), orig: nil), at: min(i, t.zeilen.count))
        }
    }

    func spalteEinfuegen(_ j: Int) { aendere(hinweis: .spalte(j, neu: true), fokus: (0, j)) { $0.fuegeSpalteEin(min(j, $0.spalten)) } }

    /// Die letzte Zeile und die letzte Spalte bleiben, damit die Tabelle nie ungefragt verschwindet.
    func zeileLoeschen(_ i: Int) {
        guard tab.zeilen.count > 1 else { NSSound.beep(); return }
        aendere(hinweis: .zeile(i, neu: false), fokus: (min(i, tab.zeilen.count - 2), 0)) { $0.zeilen.remove(at: i) }
    }

    func spalteLoeschen(_ j: Int) {
        guard tab.spalten > 1 else { NSSound.beep(); return }
        aendere(hinweis: .spalte(j, neu: false), fokus: (0, min(j, tab.spalten - 2))) { $0.loescheSpalte(j) }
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

    /// Neue Zeile/Spalte gleitet rund 15 pt herein, nach einem Löschen rücken die Nachfolger auf. Reduzierte Bewegung: nur Überblendung.
    private func animiere(_ h: Hinweis) {
        func los(_ vs: [NSView], _ pfad: String, _ von: CGFloat, blenden: Bool) {
            for v in vs {
                guard let l = v.layer else { continue }
                if blenden { let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = Bewegung.still ? 0.15 : 0.2; l.add(o, forKey: "ein") }
                if !Bewegung.still { let a = Bewegung.ca(Bewegung.aufF, pfad); a.fromValue = von; a.toValue = 0; l.add(a, forKey: "gleit") }
            }
        }
        switch h {
        case .zeile(let i, let neu):
            guard i < felder.count else { return }
            if neu { los(felder[i], "transform.translation.y", -15, blenden: true) }
            else { los(felder[i...].flatMap { $0 }, "transform.translation.y", Tab.zeilenhoehe, blenden: false) }
        case .spalte(let j, let neu):
            guard let n = felder.first?.count, j < n else { return }
            if neu { los(felder.map { $0[j] }, "transform.translation.x", -15, blenden: true) }
            else { los(felder.flatMap { $0[j...] }, "transform.translation.x", 90, blenden: false) }
        }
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

    /// Nach jeder Gestaltung: je Tabellenblock eine Rasteransicht, am reservierten Platz.
    func ordneTabellen() {
        let len = (string as NSString).length
        let bl = gestaltung.tabellen.filter { NSMaxRange($0) <= len }
        while tabellenAnsichten.count > bl.count { tabellenAnsichten.removeLast().removeFromSuperview() }
        while tabellenAnsichten.count < bl.count { let a = TabellenAnsicht(self); addSubview(a); tabellenAnsichten.append(a) }
        for (a, b) in zip(tabellenAnsichten, bl) { a.lade(b) }
        DispatchQueue.main.async { [weak self] in self?.rahmenNachfuehren() }
    }

    /// Nur Tabellen nahe am sichtbaren Text neu positionieren (rect() erzwingt Layout, bei vielen Tabellen zu teuer pro Taste).
    /// shortcut: Tabellen weit außerhalb behalten ihren alten Rahmen bis sie in die Nähe scrollen, dann holt layout()/draw() das nach.
    func rahmenNachfuehren() {
        guard !tabellenAnsichten.isEmpty else { return }
        var nah: NSRange?
        if let vp = textLayoutManager?.textViewportLayoutController.viewportRange, let cm = textLayoutManager?.textContentManager {
            let a = cm.offset(from: cm.documentRange.location, to: vp.location), e = cm.offset(from: cm.documentRange.location, to: vp.endLocation)
            nah = NSRange(location: max(0, a - 3000), length: e - a + 6000)
        }
        for t in tabellenAnsichten where nah.map({ NSIntersectionRange($0, t.bereich).length > 0 || NSLocationInRange(t.bereich.location, $0) }) ?? true { t.setzeRahmen() }
    }

    /// Cursor per Tastatur in eine versteckte Tabellenzeile geraten: stattdessen in die Rasterzelle.
    func tabelleUmleiten() {
        guard umleiten, !schreibtTabelle, window?.firstResponder === self else { return }
        let a = selectedRange()
        tabellenAnsichten.first { NSLocationInRange(a.location, $0.bereich) }?.fokusZeile(bei: a.location)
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
