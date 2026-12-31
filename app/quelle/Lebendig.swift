// Kleine Bewegungen beim Schreiben: gleitende Schreibmarke, nachrückender Text, federnde Häkchen und Punkte. In Ruhe läuft kein Zeitgeber.
import AppKit
import QuartzCore

/// Eine Feder, die jederzeit ein neues Ziel bekommen darf und ihr Tempo behält.
struct Federwert {
    var x: CGFloat = 0, v: CGFloat = 0, ziel: CGFloat = 0
    var ruht: Bool { abs(x - ziel) < 0.2 && abs(v) < 4 }
    mutating func schritt(_ dt: Double, _ f: Bewegung.Feder) {
        let w = 2 * Double.pi / f.dauer, c = 2 * (1 - f.bounce) * w, n = max(1, Int((dt * 480).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n { v += CGFloat((-w * w * Double(x - ziel) - c * Double(v)) * h); x += v * CGFloat(h) }
        if ruht { x = ziel; v = 0 }
    }
}

/// Ruft `schritt(dt)` je Bild, bis er false liefert.
final class Antrieb {
    private var t: Bildtakt?, zuletzt = 0.0
    var laeuft: Bool { t != nil }
    func los(_ schritt: @escaping (Double) -> Bool) {
        guard t == nil || CACurrentMediaTime() - zuletzt > 0.5 else { return }   // Bildschirm abgezogen: Takt ist tot, neu starten
        t?.stopp(); zuletzt = CACurrentMediaTime()
        t = Bildtakt { [weak self] j in
            guard let self else { return false }
            let dt = min(max(j - self.zuletzt, 0), 0.05); self.zuletzt = j
            if schritt(dt) { return true }
            self.t = nil; return false
        }
    }
}

/// Ersetzt die Systemmarke: gleitet zur neuen Stelle und zieht sich bei Tempo in die Länge.
/// Die Ansicht springt je Taste einmal ans Ziel, nur die Ebene darin gleitet: ein neuer Rahmen je Bild ließe AppKit jedes Mal die Ziehflächen des Fensters rechnen.
final class Schreibmarke: NSView {
    private let strich = CALayer()
    private var x = Federwert(), y = Federwert(), h = Federwert()
    private let antrieb = Antrieb()
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); lege() }

    /// `sofort`: der Text selbst wurde umgebrochen oder verschoben, dann klebt die Marke an ihm.
    func setze(_ r: NSRect?, sofort: Bool = false) {
        guard let r else { isHidden = true; return }
        let neu = isHidden || sofort || Bewegung.still
        guard neu || x.ziel != r.minX || y.ziel != r.minY || h.ziel != r.height else { return }
        x.ziel = r.minX; y.ziel = r.minY; h.ziel = r.height
        blinke(); frame = r
        if neu { for k in [\Schreibmarke.x, \.y, \.h] { self[keyPath: k].x = self[keyPath: k].ziel; self[keyPath: k].v = 0 }; isHidden = false; lege(); return }
        antrieb.los { [weak self] dt in
            guard let s = self else { return false }
            s.x.schritt(dt, Bewegung.markeF); s.y.schritt(dt, Bewegung.markeF); s.h.schritt(dt, Bewegung.markeF); s.lege()
            return !(s.x.ruht && s.y.ruht && s.h.ruht)
        }
    }
    private func lege() {
        let zug = y.ruht ? min(abs(x.v) * 0.012, 6) : 0   // nur innerhalb der Zeile, sonst wird sie zum Klotz
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strich.backgroundColor = Farbe.cg(Farbe.nt())
        strich.frame = NSRect(x: (x.v > 0 ? x.x - zug : x.x) - frame.minX, y: y.x - frame.minY, width: 2 + zug, height: max(2, h.x))
        CATransaction.commit()
    }
    private func blinke() {
        wantsLayer = true
        if strich.superlayer == nil { strich.cornerRadius = 1; layer?.addSublayer(strich) }
        let a = CAKeyframeAnimation(keyPath: "opacity"); a.values = [1, 1, 0, 0, 1]; a.keyTimes = [0, 0.5, 0.62, 0.88, 1]; a.duration = 1.1; a.repeatCount = .infinity
        layer?.add(a, forKey: "blinken")
    }
}

/// Deckt den Text unterhalb einer Änderung ab, solange dessen Abbild an den neuen Platz federt.
final class Nachruecker: NSView {
    let bild = CALayer()   // Ebene statt Ansicht: ein neuer Rahmen je Bild ließe AppKit jedes Mal die Ziehflächen des Fensters rechnen
    var weg = Federwert()
    let antrieb = Antrieb()
    var tabellen: [NSView] = []   // stehen schon am neuen Platz und rücken mit ihrer eigenen Ebene nach: ihre Zellen ins Abbild zu zeichnen kostete je Return am meisten
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func lege() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        bild.frame.origin.y = weg.x
        for t in tabellen { t.layer?.sublayerTransform = CATransform3DMakeTranslation(0, weg.x, 0) }
        CATransaction.commit()
    }
    override func viewWillMove(toSuperview neu: NSView?) {
        super.viewWillMove(toSuperview: neu)
        if neu == nil { for t in tabellen { t.layer?.sublayerTransform = CATransform3DIdentity }; tabellen = [] }
    }
}

final class Lebenszustand {
    let marke = Schreibmarke()
    let rest = Antrieb()              // gestaltet eine große Seite nach dem Öffnen fertig
    var lage: (rest: Int, y: CGFloat)?
    var nachruecker: Nachruecker?
    var pop: [Int: Double] = [:]      // Zeichenposition -> Startzeit
    var punkte = 0
    var griffZeit = 0.0
}

extension Textansicht {
    // MARK: Schreibmarke

    func markeNachfuehren(sofort: Bool = false) {
        let a = selectedRange(), aktiv = window?.isKeyWindow == true || testbetrieb || demoModus
        guard aktiv, a.length == 0, let w = window, w.firstResponder === self, !gestaltung.tabellen.contains(where: { NSLocationInRange(a.location, $0) }) else { leben.marke.setze(nil); return }
        let r = convert(w.convertFromScreen(firstRect(forCharacterRange: a, actualRange: nil)), from: nil)
        leben.marke.setze(r.height > 1 ? NSRect(x: r.minX - 1, y: r.minY, width: 2, height: r.height) : nil, sofort: sofort)
    }

    // MARK: Nachrückender Text

    /// Vor einer Änderung: Wo beginnt der Absatz dahinter? Er wird über seinen Abstand zum Textende wiedergefunden.
    func merkeLage(_ r: NSRange) {
        leben.lage = nil
        let s = string as NSString
        guard !Bewegung.still, window != nil, NSMaxRange(r) <= s.length else { return }
        let absatz = s.paragraphRange(for: NSRange(location: NSMaxRange(r), length: 0)), ende = NSMaxRange(absatz)
        // Getippt wird unter dem laufenden Abbild: es verdeckte die neuen Zeichen
        if let n = leben.nachruecker, let y = rect(NSRange(location: absatz.location, length: 1))?.midY, y > n.frame.minY { n.removeFromSuperview(); leben.nachruecker = nil }
        guard ende < s.length, let y = rect(NSRange(location: ende, length: 1))?.minY, y < visibleRect.maxY else { return }
        leben.lage = (s.length - ende, y)
    }

    /// Nach Änderung und Gestaltung: alles darunter federt vom alten an den neuen Platz.
    func rueckeNach() {
        guard let l = leben.lage else { return }
        leben.lage = nil
        let len = (string as NSString).length, sicht = visibleRect
        guard l.rest <= len else { return }
        // Erst alles Sichtbare setzen: nach der Änderung sind die Höhen darüber nur geschätzt, der Text spränge sonst um die Differenz
        if let lm = textLayoutManager, let cm = lm.textContentManager, let a = lm.textViewportLayoutController.viewportRange?.location,
           let e = cm.location(cm.documentRange.location, offsetBy: len - l.rest), let b = NSTextRange(location: cm.offset(from: a, to: e) < 0 ? e : a, end: e) { lm.ensureLayout(for: b) }
        guard let y = rect(NSRange(location: len - l.rest, length: 1))?.minY else { return }
        let rest = leben.nachruecker?.weg
        let weg = l.y - y + (rest?.x ?? 0)
        // Darunter hat sich nichts bewegt: ein laufendes Abbild federt weiter. Ein neues je Taste kostete nach jedem Umbruch mehrere Bilder.
        // shortcut: ändert die Taste das Aussehen darunter (``` geöffnet), zeigt das Abbild bis zu 0,4 s noch das alte
        // Ab dem Ende des geänderten Absatzes: der reservierte Platz einer folgenden Tabelle oder eines Bildes gehört mit dazu
        let oben = min(y, l.rest < len ? rect(NSRange(location: len - l.rest - 1, length: 1))?.maxY ?? y : y)
        guard abs(l.y - y) > 1 else { return }
        leben.nachruecker?.removeFromSuperview(); leben.nachruecker = nil
        guard abs(weg) > 1, abs(weg) < sicht.height, y < sicht.maxY else { return }
        textLayoutManager?.textViewportLayoutController.layoutViewport(); rahmenNachfuehren()
        let r = NSRect(x: 0, y: oben, width: bounds.width, height: max(1, sicht.maxY - oben + max(0, -weg)))
        guard let rep = bitmapImageRepForCachingDisplay(in: r) else { return }
        let zu = leben.marke.isHidden; leben.marke.isHidden = true   // sonst steht die alte Marke als Geist im Abbild
        let mit = tabellenAnsichten.filter { $0.frame.minY + TabellenAnsicht.luft >= oben - 1 }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // Das Slash-Menü liegt über dem Abbild und gehört nicht hinein; sein Weichzeichner liefe hier auf der CPU (45 ms je Taste)
        let ohne = mit + subviews.filter { $0 is NSGlassEffectView }
        ohne.forEach { $0.layer?.isHidden = true }
        cacheDisplay(in: r, to: rep); leben.marke.isHidden = zu
        ohne.forEach { $0.layer?.isHidden = false }
        CATransaction.commit()
        let n = Nachruecker(frame: NSRect(x: 0, y: r.minY, width: r.width, height: max(1, sicht.maxY - r.minY)))
        n.wantsLayer = true; n.layer?.backgroundColor = Farbe.cg(Farbe.grund)
        n.bild.contents = rep.cgImage; n.bild.frame = NSRect(x: 0, y: weg, width: r.width, height: r.height)
        n.layer?.addSublayer(n.bild); addSubview(n); leben.nachruecker = n
        // Tabellen liegen über dem Abbild: die geänderte bewegt sich selbst, spätere rücken mit
        n.layer?.zPosition = 1; leben.marke.layer?.zPosition = 3
        for t in tabellenAnsichten { t.layer?.zPosition = 2 }
        n.weg = Federwert(x: weg, v: rest?.v ?? 0, ziel: 0); n.tabellen = mit; n.lege()
        n.antrieb.los { [weak self, weak n] dt in
            guard let n, n.superview != nil else { return false }
            n.weg.schritt(dt, Bewegung.rueckF); n.lege()
            if n.weg.ruht { n.removeFromSuperview(); if self?.leben.nachruecker === n { self?.leben.nachruecker = nil }; return false }
            return true
        }
    }

    // MARK: Häkchen und Punkte

    /// Zeichen an `ort` federt auf; gezeichnet wird in `draw` mit `popStufe`.
    func poppe(_ ort: Int) {
        guard !Bewegung.still else { return }
        leben.pop[ort] = CACurrentMediaTime()
        Bewegung.takte(0.7, { [weak self] _ in
            guard let self, ort < (self.string as NSString).length, let r = self.rect(NSRange(location: ort, length: 1)) else { return }
            self.setNeedsDisplay(r.insetBy(dx: -30, dy: -12))
        }, fertig: { [weak self] in
            if let t = self?.leben.pop[ort], CACurrentMediaTime() - t >= 0.69 { self?.leben.pop[ort] = nil; self?.needsDisplay = true }
        })
    }
    func popZeit(_ ort: Int) -> Double? { leben.pop[ort].map { CACurrentMediaTime() - $0 } }

    /// Zeichnet um `m` herum skaliert.
    func skaliert(_ s: CGFloat, um m: NSPoint, _ f: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: m.x, yBy: m.y); t.scale(by: max(0.01, s)); t.translateX(by: -m.x, yBy: -m.y); t.concat()
        f(); NSGraphicsContext.restoreGraphicsState()
    }

    /// Kam in der Cursorzeile ein Punkt oder Kästchen dazu, federt es auf.
    func neuePunkte() {
        let alle = gestaltung.punkte + gestaltung.kaestchen
        defer { leben.punkte = alle.count }
        guard alle.count == leben.punkte + 1 else { return }
        let p = (string as NSString).paragraphRange(for: NSRange(location: selectedRange().location, length: 0))
        if let n = alle.first(where: { NSLocationInRange($0.location, p) }) { poppe(n.location) }
    }

    // MARK: Leere Zeile

    func zeichnePlatzhalter() {
        let s = string as NSString, a = selectedRange()
        guard a.length == 0, window?.firstResponder === self, a.location >= gestaltung.kopfEnde, !Slash.offen, !seiteFehlt() else { return }   // ohne Seite steht dort schon OhneSeite
        let p = s.paragraphRange(for: a)
        guard s.substring(with: p).trimmingCharacters(in: .newlines).isEmpty, !gestaltung.codebloecke.contains(where: { NSLocationInRange(a.location, $0) }), let w = window else { return }
        let r = convert(w.convertFromScreen(firstRect(forCharacterRange: a, actualRange: nil)), from: nil)
        guard r.height > 1 else { return }
        let attr: [NSAttributedString.Key: Any] = [.font: Hervorhebung.basis, .foregroundColor: Farbe.nt(0.25)]
        let t = T("Schreib etwas oder tippe / für Blöcke", "Write something or type / for blocks") as NSString
        t.draw(at: NSPoint(x: r.minX + 3, y: r.midY - t.size(withAttributes: attr).height / 2), withAttributes: attr)
    }
}
