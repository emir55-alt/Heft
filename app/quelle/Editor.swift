// EINE TextKit-2-Textansicht. Die Datei bleibt reines Markdown: gestaltet werden nur Attribute.
import SwiftUI
import AppKit
import Combine

final class Textansicht: NSTextView {
    @objc func fett(_ sender: Any?) { umschliesse("**") }
    @objc func kursiv(_ sender: Any?) { umschliesse("*") }
    static let zumTitel = Notification.Name("heft.zumTitel")

    /// ↑ in der ersten Textzeile (hinter dem Kopf): weiter in den Titel, wie in Notion.
    override func moveUp(_ sender: Any?) {
        let a = selectedRange(), start = min(max(gestaltung.kopfEnde, 0), (string as NSString).length)
        super.moveUp(sender)
        let b = selectedRange()   // erst normal bewegen: umbrochene erste Zeilen gehen zuerst zeilenweise hoch
        if a.length == 0, a.location >= start, b.location < start || b == a {
            setSelectedRange(a); NotificationCenter.default.post(name: Self.zumTitel, object: nil)
        }
    }

    /// Auswahl in Markdown-Zeichen setzen oder, wenn sie schon davon umschlossen ist, sie entfernen. Ein Undo-Schritt.
    func umschliesse(_ z: String) {
        let r = selectedRange(), s = string as NSString, n = (z as NSString).length
        if r.location >= n, NSMaxRange(r) + n <= s.length,
           s.substring(with: NSRange(location: r.location - n, length: n)) == z, s.substring(with: NSRange(location: NSMaxRange(r), length: n)) == z {
            let voll = NSRange(location: r.location - n, length: r.length + 2 * n), innen = s.substring(with: r)
            guard shouldChangeText(in: voll, replacementString: innen) else { return }
            replaceCharacters(in: voll, with: innen); didChangeText()
            setSelectedRange(NSRange(location: r.location - n, length: r.length)); return
        }
        let neu = z + s.substring(with: r) + z
        guard shouldChangeText(in: r, replacementString: neu) else { return }
        replaceCharacters(in: r, with: neu); didChangeText()
        setSelectedRange(NSRange(location: r.location + n, length: r.length))
    }

    var gestaltung = Gestaltung() { didSet { bz.frisch = false } }
    static let spalte: CGFloat = 680
    static let kopfhoehe: CGFloat = 112
    var kopfansicht: NSView?   // Titel und Eigenschaften über dem Text, scrollt mit
    weak var modell: Heft?
    var gewaehlt: Int?         // Zeilenanfang des gewählten Bildes
    var neuGestalten: (() -> Void)?
    var neuGestaltenUm: ((Int) -> Void)?
    var tabellenAnsichten: [TabellenAnsicht] = []
    let bz = BlockZustand()
    let leben = Lebenszustand()
    var umleiten = true          // aus: Cursor darf (programmatisch) in einer Tabellenzeile stehen
    var schreibtTabelle = false  // Raster schreibt gerade in den Text

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        let rand = max(36, (s.width - Self.spalte) / 2)
        let oben: CGFloat = kopfansicht == nil ? 40 : 36 + Self.kopfhoehe + 12
        if textContainerInset.width != rand || textContainerInset.height != oben { textContainerInset = NSSize(width: rand, height: oben) }
        let b = s.width - 2 * rand - 10
        if s.width > 200, abs(Bilder.breite - b) > 0.5 {
            Bilder.breite = b
            if !gestaltung.bildreihen.isEmpty { DispatchQueue.main.async { [self] in
                if let ts = textStorage { Hervorhebung.bildplatz(ts, gestaltung); needsDisplay = true; rahmenNachfuehren() }
            } }
        }
        if !gestaltung.tabellen.isEmpty { ordneTabellen() }
        // Beim Rollen ändert sich ständig die geschätzte Höhe: SwiftUI nur bei echter Änderung neu setzen lassen
        let k = NSRect(x: rand + 5, y: 36, width: max(100, s.width - 2 * rand - 10), height: Self.kopfhoehe)
        if let a = kopfansicht, a.frame != k { a.frame = k }
    }

    func rect(_ r: NSRange) -> NSRect? {
        guard let lm = textLayoutManager, let cm = lm.textContentManager,
              let a = cm.location(cm.documentRange.location, offsetBy: r.location),
              let e = cm.location(a, offsetBy: r.length), let tr = NSTextRange(location: a, end: e) else { return nil }
        lm.ensureLayout(for: tr)
        var u: NSRect?
        lm.enumerateTextSegments(in: tr, type: .standard, options: []) { _, f, _, _ in u = u.map { $0.union(f) } ?? f; return true }
        return u?.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    private func kasten(_ r: NSRange) -> NSRect? {
        rect(r).map { NSRect(x: $0.minX + ($0.width - 16) / 2 - 2, y: $0.midY - 8, width: 16, height: 16) }
    }

    override func keyDown(with e: NSEvent) { Seitenwechsel.offen?(); super.keyDown(with: e) }
    /// Den Rest einer großen Seite gestalten, mindestens bis `ziel` oder bis `frist` um ist.
    func holeNach(ziel: Int = .max, frist: Double = .infinity) {
        guard gestaltung.bis < ziel, let ts = textStorage else { return }
        Hervorhebung.weiter(ts, &gestaltung, auswahl: selectedRange(), ziel: ziel, frist: frist)
        leben.punkte = gestaltung.punkte.count + gestaltung.kaestchen.count
    }

    /// `rect()` misst beim Zeichnen rund um den sichtbaren Text und ersetzt geschätzte Höhen durch echte. Das hier tun, bevor TextKit die Zeilen
    /// legt, sonst stehen Punkte, Kästchen und Tabellen nach einem Sprung in einer großen Seite neben ihrem Text.
    /// Der Rollstand geht mit, damit derselbe Text sichtbar bleibt. Dadurch kann neuer Text in die Nähe kommen: wiederholen, bis nichts mehr wandert.
    private func beruhige() {
        guard let lm = textLayoutManager, let cm = lm.textContentManager, let c = enclosingScrollView?.contentView else { return }
        let start = cm.documentRange.location, len = (string as NSString).length
        for _ in 0..<4 {
            let oben = max(0, visibleRect.minY - textContainerOrigin.y)
            guard let f = lm.textLayoutFragment(for: CGPoint(x: 0, y: oben)) else { return }
            let anker = f.rangeInElement.location, a = cm.offset(from: start, to: anker)
            let e = lm.textLayoutFragment(for: CGPoint(x: 0, y: oben + visibleRect.height)).map { cm.offset(from: start, to: $0.rangeInElement.endLocation) } ?? len
            let vorher = f.layoutFragmentFrame.minY
            holeNach(ziel: e + 4000)
            guard let von = cm.location(start, offsetBy: max(0, a - 4000)), let bis = cm.location(start, offsetBy: min(len, max(a, e) + 4000)),
                  let r = NSTextRange(location: von, end: bis) else { return }
            lm.ensureLayout(for: r)
            let d = ((lm.textLayoutFragment(for: anker)?.layoutFragmentFrame.minY ?? vorher) - vorher).rounded()
            guard d != 0 else { return }
            c.setBoundsOrigin(NSPoint(x: c.bounds.minX, y: c.bounds.minY + d))
        }
    }

    /// Ein Sprung zielt sonst auf geschätzte Höhen und landet ein paar Abschnitte daneben.
    override func scrollRangeToVisible(_ r: NSRange) {
        if (string as NSString).length > 20000 { _ = rect(NSRange(location: max(0, r.location - 4000), length: min(r.location, 4000) + r.length)) }
        super.scrollRangeToVisible(r)
    }

    override func layout() { beruhige(); super.layout(); holeNach(ziel: NSMaxRange(sichtnah)); rahmenNachfuehren(holen: true); rueckPosition(); markeNachfuehren(sofort: true) }
    override func shouldChangeText(in r: NSRange, replacementString t: String?) -> Bool {
        guard super.shouldChangeText(in: r, replacementString: t) else { return false }
        if t != nil { merkeLage(r) }
        setzeHover(nil)   // der Griff rechnete sonst je Taste alle Blöcke neu aus; er kommt mit der nächsten Mausbewegung wieder
        return true
    }
    var ohneSeite: ((String) -> Bool)?   // Tippen ohne offene Seite öffnet das Blatt
    var seiteFehlt: () -> Bool = { false }
    override func doCommand(by s: Selector) {
        // Return und Tab ohne Seite legen nichts an
        if seiteFehlt(), s == #selector(insertNewline(_:)) || s == #selector(insertTab(_:)) { return }
        super.doCommand(by: s)
    }
    override func becomeFirstResponder() -> Bool { defer { DispatchQueue.main.async { self.markeNachfuehren(); self.needsDisplay = true } }; return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { defer { DispatchQueue.main.async { self.markeNachfuehren(); self.needsDisplay = true } }; return super.resignFirstResponder() }

    override func draw(_ dirty: NSRect) {
        rahmenNachfuehren()
        let s = string as NSString, nah = sichtnah
        Farbe.nt(0.06).setFill()
        for c in gestaltung.codebloecke where NSMaxRange(c) <= s.length && nah.trifft(c) {
            if let r = rect(c) { NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x, y: r.minY - 4, width: bounds.width - 2 * textContainerOrigin.x, height: r.height + 8), xRadius: 6, yRadius: 6).fill() }
        }
        zeichneBloeckeUnten()
        super.draw(dirty)
        zeichneBilder()
        zeichneBloeckeOben()
        Farbe.nt(0.3).setFill()
        for z in gestaltung.zitate where nah.trifft(z) {
            if let r = rect(z) { NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x + 2, y: r.minY, width: 3, height: r.height), xRadius: 1.5, yRadius: 1.5).fill() }
        }
        let punkt: [NSAttributedString.Key: Any] = [.font: Hervorhebung.basis, .foregroundColor: Farbe.nt(0.85)]
        let g = ("•" as NSString).size(withAttributes: punkt)
        for p in gestaltung.punkte where NSMaxRange(p) <= s.length && nah.trifft(p) {
            guard let r = rect(p), r.insetBy(dx: -40, dy: -20).intersects(dirty) else { continue }
            let mitte = NSPoint(x: r.minX - 14 + g.width / 2, y: r.midY)
            skaliert(popZeit(p.location).map { Bewegung.wert(Bewegung.druckF, $0) } ?? 1, um: mitte) { ("•" as NSString).draw(at: NSPoint(x: r.minX - 14, y: r.midY - g.height / 2), withAttributes: punkt) }
        }
        for k in gestaltung.kaestchen where NSMaxRange(k) <= s.length && nah.trifft(k) {
            guard let b = kasten(k) else { continue }
            let erledigt = s.substring(with: k).lowercased().contains("x")
            let zeit = popZeit(k.location), mitte = NSPoint(x: b.midX, y: b.midY)
            if let z = zeit, z < 0.45 {   // Ring läuft aus dem Kästchen
                let w = CGFloat(1 - pow(1 - z / 0.45, 3)) * 9
                let ring = NSBezierPath(roundedRect: b.insetBy(dx: -w, dy: -w), xRadius: 4 + w, yRadius: 4 + w)
                Farbe.nt(0.5 * (1 - z / 0.45)).setStroke(); ring.lineWidth = 1.5; ring.stroke()
            }
            skaliert(zeit.map { 0.55 + 0.45 * Bewegung.wert(Bewegung.druckF, $0) } ?? 1, um: mitte) {
                let p = NSBezierPath(roundedRect: b.insetBy(dx: 0.75, dy: 0.75), xRadius: 4, yRadius: 4)
                guard erledigt else { Farbe.nt(0.5).setStroke(); p.lineWidth = 1.5; p.stroke(); return }
                Farbe.nt().setFill(); p.fill()
                // Der Haken zeichnet sich: erst der kurze, dann der lange Strich
                let f = zeit.map { min(1, max(0, ($0 - 0.06) / 0.22)) } ?? 1, eins = min(1, f / 0.35), zwei = max(0, (f - 0.35) / 0.65)
                let h = NSBezierPath(), q = [NSPoint(x: b.minX + 4, y: b.midY), NSPoint(x: b.minX + 7, y: b.maxY - 4.5), NSPoint(x: b.maxX - 4, y: b.minY + 4.5)]
                h.move(to: q[0]); h.line(to: NSPoint(x: q[0].x + (q[1].x - q[0].x) * eins, y: q[0].y + (q[1].y - q[0].y) * eins))
                if zwei > 0 { h.line(to: NSPoint(x: q[1].x + (q[2].x - q[1].x) * zwei, y: q[1].y + (q[2].y - q[1].y) * zwei)) }
                h.lineWidth = 1.8; h.lineCapStyle = .round; h.lineJoinStyle = .round
                if f > 0 { Farbe.ng().setStroke(); h.stroke() }
            }
        }
        zeichnePlatzhalter()
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if kastenKlick(p) { return }
        if kopierKlick(p) { return }
        if griffDown(p) { return }
        if hinweisKlick(p) { return }
        if bildKlick(p) { return }
        if verweisKlick(p, cmd: e.modifierFlags.contains(.command)) { return }
        super.mouseDown(with: e)
    }

    func kastenKlick(_ p: NSPoint) -> Bool {
        let s = string as NSString
        let nah = sichtnah
        for k in gestaltung.kaestchen where NSMaxRange(k) <= s.length && nah.trifft(k) {
            if let b = kasten(k), b.insetBy(dx: -4, dy: -4).contains(p) { umschalten(k); return true }
        }
        return false
    }

    @objc func fensterWechsel() { markeNachfuehren() }

    func umschalten(_ k: NSRange) {
        let z = NSRange(location: k.location + 1, length: 1)
        let neu = (string as NSString).substring(with: z) == " " ? "x" : " "
        if shouldChangeText(in: z, replacementString: neu) { replaceCharacters(in: z, with: neu); didChangeText(); poppe(k.location) }
    }
}

/// Schreiben <-> Seiten, Seitenleiste ein/aus: Der Text bricht genau einmal um und federt dann als Ganzes an seinen Platz (nicht je Bild neu umbrechen).
final class Rolle: NSScrollView {
    private var vorher: (ort: NSPoint, breite: CGFloat)?
    private var ort: NSPoint? { (documentView as? NSTextView).map { NSPoint(x: convert(.zero, to: nil).x + $0.textContainerInset.width, y: convert(NSPoint(x: 0, y: bounds.minY), to: nil).y) } }
    func umbruchMerken() { vorher = Bewegung.still ? nil : ort.map { ($0, bounds.width) } }
    override func layout() {
        super.layout()
        if kommt, bounds.width > 0 { kommt = false; feder("transform.translation.x", von: -bounds.width) }
        guard let v = vorher, bounds.width != v.breite, let o = ort, let l = layer else { return }
        vorher = nil
        for (k, d) in [("transform.translation.x", v.ort.x - o.x), ("transform.translation.y", (v.ort.y - o.y) * (l.superlayer?.contentsAreFlipped() == true ? -1 : 1))] where abs(d) > 1 {
            feder(k, von: d)
        }
    }

    // Graph <-> Text: der Ort springt, die Ebene federt nach. Ein echt verschobener Editor zeichnet seinen Text in jedem Bild neu.
    private var abo: AnyCancellable?, kommt = false
    private var weg: CGFloat { window.map { ($0.contentView?.bounds.width ?? 0) - convert(NSPoint.zero, to: nil).x } ?? 0 }
    func folge(_ m: Heft) {
        abo = m.$modus.removeDuplicates().dropFirst().sink { [weak self] neu in
            guard let self, !Bewegung.still, self.window != nil else { return }
            if neu == .graph { self.raus = self.weg; self.standbild(true); self.feder("transform.translation.x", von: self.raus) }
            else if self.raus > 0 {   // zurück, bevor er ganz draußen war
                let x = (self.layer?.presentation()?.value(forKeyPath: "transform.translation.x") as? CGFloat ?? 0) - self.raus
                self.raus = 0; self.standbild(false); self.feder("transform.translation.x", von: x)
            }
        }
    }
    private var raus: CGFloat = 0, bild: Abbild?
    /// TextKit räumt den Text ab, sobald er außerhalb liegt: hinaus gleitet deshalb ein Bild davon.
    private func standbild(_ an: Bool) {
        bild?.removeFromSuperview(); bild = nil; contentView.alphaValue = 1
        guard an, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: rep)
        let b = Abbild(frame: bounds); b.wantsLayer = true; b.layer?.contents = rep.cgImage
        addSubview(b); bild = b; contentView.alphaValue = 0
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); kommt = window?.isVisible == true && !Bewegung.still }
    private func feder(_ k: String, von d: CGFloat) {
        let a = Bewegung.ca(Bewegung.gleitF, k); a.fromValue = d; a.toValue = 0; a.isAdditive = true; layer?.add(a, forKey: k)
    }
}

struct Editor: NSViewRepresentable {
    @ObservedObject var m: Heft
    let leisteZu: Bool

    func makeCoordinator() -> Koordinator { Koordinator(m) }
    /// Nimmt immer den ganzen Platz. Ohne das misst SwiftUI den Editor per Auto Layout, beim Rollen in jedem Bild.
    func sizeThatFits(_ p: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? { p.replacingUnspecifiedDimensions(by: .zero) }

    func makeNSView(context: Context) -> NSScrollView {
        let cs = NSTextContentStorage(), lm = NSTextLayoutManager()
        cs.addTextLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        lm.textContainer = tc
        let tv = Textansicht(frame: .zero, textContainer: tc)
        tv.isRichText = false; tv.allowsUndo = true
        tv.seiteFehlt = { [weak m] in m.map { $0.seite == nil && $0.code == nil } ?? false }
        tv.ohneSeite = { [weak m, weak tv] t in tv?.seiteFehlt() == true && m?.tippeOhneSeite(t) == true }
        tv.usesFindBar = true; tv.isIncrementalSearchingEnabled = true   // ⌘F: Suchen und Ersetzen in der Seite
        tv.isAutomaticQuoteSubstitutionEnabled = false; tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false; tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false; tv.isAutomaticDataDetectionEnabled = false
        tv.drawsBackground = false
        tv.insertionPointColor = .clear   // eigene Marke, siehe Lebendig.swift
        tv.isVerticallyResizable = true; tv.autoresizingMask = NSView.AutoresizingMask.width
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.typingAttributes = Hervorhebung.grund
        tv.delegate = context.coordinator
        tv.modell = m
        tv.registerForDraggedTypes(tv.registeredDraggedTypes + [.fileURL])
        tv.neuGestalten = { [weak c = context.coordinator] in c?.gestalten() }
        tv.neuGestaltenUm = { [weak c = context.coordinator] in c?.gestalte(um: $0) }
        let kopf = NSHostingView(rootView: Eigenschaftenzeile(m: m))
        kopf.autoresizingMask = []
        kopf.safeAreaRegions = []; kopf.sizingOptions = []   // sonst setzt jeder Rollschritt über den Randabstand das ganze Fenster neu
        tv.addSubview(kopf); tv.kopfansicht = kopf
        tv.addSubview(tv.leben.marke); tv.leben.marke.isHidden = true
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(tv, selector: #selector(Textansicht.fensterWechsel), name: n, object: nil)
        }
        context.coordinator.ansicht = tv; context.coordinator.leisteZu = leisteZu
        context.coordinator.beobachteAenderungen(tv)
        _ = Markierung.eins   // ab jetzt mithören, sonst kennt die Seitenansicht einen früher gesetzten Cursor nicht
        let s = Rolle()
        s.folge(m)
        s.documentView = tv
        s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        s.automaticallyAdjustsContentInsets = false; s.contentInsets.top = 58; s.wantsLayer = true
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        let c = context.coordinator
        if c.modus != m.modus || c.leisteZu != leisteZu { c.modus = m.modus; c.leisteZu = leisteZu; (s as? Rolle)?.umbruchMerken() }
        guard let tv = c.ansicht, c.ladeId != m.ladeId, c.geplant != m.ladeId else { return }
        let wechsel = c.ladeId >= 0
        tv.leben.lage = nil; tv.leben.nachruecker?.removeFromSuperview(); tv.leben.nachruecker = nil
        guard wechsel, !m.ladeBehalten else { setze(s, tv, c); return }
        // Bis dahin ist c.ladeId != m.ladeId: `textDidChange` schreibt den alten Text nicht in die neue Datei
        c.geplant = m.ladeId
        Seitenwechsel.los(s, richtung: m.richtung) { if c.ladeId != m.ladeId { setze(s, tv, c) } }
    }

    private func setze(_ s: NSScrollView, _ tv: Textansicht, _ c: Koordinator) {
        c.ladeId = m.ladeId; c.geplant = -1
        Bilder.cache.removeAll(); tv.gewaehlt = nil
        tv.umleiten = false; c.setztText = true; defer { tv.umleiten = true; c.setztText = false; tv.markeNachfuehren() }
        let alt = tv.selectedRange().location, oben = s.contentView.bounds.origin
        tv.setzeHover(nil)
        if m.ladeBehalten {
            // Änderung von außen oder neuer Kopf: nur die Stelle tauschen, Cursor und Scrollstand halten
            let (r, neu) = Sichern.unterschied(tv.string, m.text), n = (neu as NSString).length
            c.ersetze(r, neu, cursor: alt >= NSMaxRange(r) ? alt + n - r.length : min(alt, r.location + n))
            tv.undoManager?.removeAllActions()
            tv.ladeRueckverweise(m.seite)
            s.contentView.scroll(to: oben); s.reflectScrolledClipView(s.contentView)
            m.ladeBehalten = false
        } else {
            tv.string = m.text
            tv.undoManager?.removeAllActions()
            tv.ladeRueckverweise(m.seite)
            tv.setSelectedRange(NSRange(location: Kopf.bereich(m.text as NSString).map(NSMaxRange) ?? 0, length: 0))
            c.gestalten(zuerst: 12000)
            tv.scroll(NSPoint(x: 0, y: -s.contentInsets.top))   // .zero läge um die Höhe der Kopfleiste zu tief
        }
    }

    final class Koordinator: NSObject, NSTextViewDelegate {
        let m: Heft
        weak var ansicht: Textansicht?
        var ladeId = -1
        var geplant = -1        // diese Seite wird nach dem nächsten Bild eingesetzt (Seitenwechsel.los)
        var setztText = false   // neue Seite wird eingesetzt: updateNSView gestaltet danach genau einmal
        lazy var modus = m.modus
        var leisteZu = false
        init(_ m: Heft) { self.m = m }

        private var schluessel = ""
        private var altPara = NSRange(location: 0, length: 0)
        private var altAktiv = NSRange(location: 0, length: 0)   // alle Zeilen der Auswahl beim letzten Gestalten
        private var offen: (bereich: NSRange, delta: Int)?   // Textänderung seit der letzten Gestaltung
        private var mehrere = false                          // mehr als eine Änderung seit der letzten Gestaltung
        private var beobachter: Any?

        func beobachteAenderungen(_ tv: Textansicht) {
            beobachter = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: nil, queue: nil) { [weak self, weak tv] n in
                MainActor.assumeIsolated {
                    guard let self, let ts = n.object as? NSTextStorage, ts === tv?.textStorage, ts.editedMask.contains(.editedCharacters) else { return }
                    if self.offen != nil || self.mehrere { self.mehrere = true; self.offen = nil } else { self.offen = (ts.editedRange, ts.changeInLength) }
                }
            }
        }

        /// Alles neu gestalten. `zuerst`: nur etwa so viele Zeichen sofort, den Rest in kleinen Stücken je Bild (1 MB am Stück: 350 ms).
        func gestalten(zuerst: Int? = nil) {
            guard let tv = ansicht, let ts = tv.textStorage else { return }
            Bilder.ordner = m.seite?.deletingLastPathComponent()
            let a = tv.selectedRange()
            tv.gestaltung = Hervorhebung.anwenden(ts, auswahl: a, zuerst: zuerst)
            gestaltet(tv)
            if tv.gestaltung.bis != .max { tv.leben.rest.los { [weak tv] _ in tv?.holeNach(frist: 0.003); return tv.map { $0.gestaltung.bis != .max } ?? false } }
        }

        /// Nur den Block um `ort` neu gestalten (Ausklappen: in jedem Bild).
        func gestalte(um ort: Int) {
            guard let tv = ansicht, ort <= (tv.string as NSString).length else { return }
            altAktiv = (tv.string as NSString).paragraphRange(for: NSRange(location: ort, length: 0))
            verschiebe()
        }

        private func gestaltet(_ tv: Textansicht) {
            let s = tv.string as NSString
            altPara = s.paragraphRange(for: NSRange(location: min(tv.selectedRange().location, s.length), length: 0))
            altAktiv = s.paragraphRange(for: tv.selectedRange())
            offen = nil; mehrere = false
            schluessel = Self.schluessel(tv)
            tv.needsDisplay = true
            tv.ordneTabellen()
            tv.neuePunkte()
        }

        private func verschiebe() {
            guard let tv = ansicht, let ts = tv.textStorage else { return }
            Bilder.ordner = m.seite?.deletingLastPathComponent()
            guard let g = Hervorhebung.anwendenAuswahl(ts, alt: tv.gestaltung, altAktiv: altAktiv, auswahl: tv.selectedRange()) else { gestalten(); return }
            tv.gestaltung = g
            gestaltet(tv)
        }

        /// Nach einer Textänderung: nur der betroffene Block, wenn das sicher geht, sonst alles.
        func aktualisieren() {
            guard let tv = ansicht, let ts = tv.textStorage else { return }
            guard let o = offen, !mehrere else { gestalten(); return }
            Bilder.ordner = m.seite?.deletingLastPathComponent()
            if let (g, p) = Hervorhebung.anwendenTeil(ts, alt: tv.gestaltung, altPara: altPara, auswahl: tv.selectedRange(), aend: o.bereich, delta: o.delta) {
                tv.gestaltung = g; gestaltet(tv); altPara = p
            } else { gestalten() }
        }

        /// Eine Stelle ohne Zutun des Nutzers tauschen. Der Cursor geht kurz mit: so gestaltet jeder Schritt nur einen Block statt der ganzen Seite.
        func ersetze(_ r: NSRange, _ neu: String, cursor: Int) {
            guard let tv = ansicht, let ts = tv.textStorage else { return }
            if r.length > 0 || !neu.isEmpty {
                tv.setSelectedRange(NSRange(location: r.location, length: 0)); verschiebe()
                ts.replaceCharacters(in: r, with: neu)
                tv.setSelectedRange(NSRange(location: r.location + (neu as NSString).length, length: 0)); aktualisieren()
            }
            tv.setSelectedRange(NSRange(location: cursor, length: 0)); verschiebe()
        }

        /// Ändert sich der Absatz der Auswahl (oder ob der Kopf offen ist), werden die Zeichen neu versteckt oder gezeigt.
        private static func schluessel(_ tv: Textansicht) -> String {
            let s = tv.string as NSString, a = tv.selectedRange()
            let p = s.paragraphRange(for: NSRange(location: min(a.location, s.length), length: 0))
            return "\(p.location),\(p.length),\(a.length),\(a.location < (Kopf.bereich(s).map(NSMaxRange) ?? 0))"
        }

        func textViewDidChangeSelection(_ n: Notification) {
            NotificationCenter.default.post(name: Notification.Name("HeftCursor"), object: n.object, userInfo: ["pos": (n.object as? NSTextView)?.selectedRange().location ?? 0])
            ansicht?.tabelleUmleiten()
            guard let tv = ansicht, !setztText else { return }
            defer { tv.markeNachfuehren() }
            guard Self.schluessel(tv) != schluessel else { return }
            if offen != nil { aktualisieren() } else { verschiebe() }
        }

        func textDidChange(_ n: Notification) {
            guard let tv = ansicht, ladeId == m.ladeId else { return }   // Modell ist schon bei der nächsten Seite: sonst landet der alte Text in ihrer Datei
            if m.seite == nil, m.code == nil, tv.hasMarkedText() { return }   // halbes Totzeichen: erst insertText entscheidet
            Zeit.messe("gestalten") { if offen != nil || mehrere { aktualisieren() } }
            Zeit.messe("nachruecken") { tv.rueckeNach() }
            tv.markeNachfuehren()
            Zeit.messe("modell") { m.textGeaendert(tv.string) }
            Zeit.messe("slash") { Slash.pruefe(tv) }
        }
    }
}
