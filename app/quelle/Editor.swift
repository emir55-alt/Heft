// EINE TextKit-2-Textansicht. Die Datei bleibt reines Markdown: gestaltet werden nur Attribute.
import SwiftUI
import AppKit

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

    var gestaltung = Gestaltung()
    static let spalte: CGFloat = 680
    static let kopfhoehe: CGFloat = 112
    var kopfansicht: NSView?   // Titel und Eigenschaften über dem Text, scrollt mit
    weak var modell: Heft?
    var gewaehlt: Int?         // Zeilenanfang des gewählten Bildes
    var neuGestalten: (() -> Void)?
    var tabellenAnsichten: [TabellenAnsicht] = []
    let bz = BlockZustand()
    var umleiten = true          // aus: Cursor darf (programmatisch) in einer Tabellenzeile stehen
    var schreibtTabelle = false  // Raster schreibt gerade in den Text

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        let rand = max(36, (s.width - Self.spalte) / 2)
        let oben: CGFloat = kopfansicht == nil ? 40 : 36 + Self.kopfhoehe + 12
        if textContainerInset.width != rand || textContainerInset.height != oben { textContainerInset = NSSize(width: rand, height: oben) }
        let b = s.width - 2 * rand - 10
        if s.width > 200, abs(Bilder.breite - b) > 0.5 { Bilder.breite = b; DispatchQueue.main.async { self.neuGestalten?() } }
        if !tabellenAnsichten.isEmpty { ordneTabellen() }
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

    override func layout() { super.layout(); rahmenNachfuehren(); rueckPosition() }

    override func draw(_ dirty: NSRect) {
        rahmenNachfuehren()
        let s = string as NSString
        Farbe.nt(0.06).setFill()
        for c in gestaltung.codebloecke where NSMaxRange(c) <= s.length {
            if let r = rect(c) { NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x, y: r.minY - 4, width: bounds.width - 2 * textContainerOrigin.x, height: r.height + 8), xRadius: 6, yRadius: 6).fill() }
        }
        zeichneBloeckeUnten()
        super.draw(dirty)
        zeichneBilder()
        zeichneBloeckeOben()
        Farbe.nt(0.3).setFill()
        for z in gestaltung.zitate {
            if let r = rect(z) { NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x + 2, y: r.minY, width: 3, height: r.height), xRadius: 1.5, yRadius: 1.5).fill() }
        }
        let punkt: [NSAttributedString.Key: Any] = [.font: Hervorhebung.basis, .foregroundColor: Farbe.nt(0.85)]
        for p in gestaltung.punkte where NSMaxRange(p) <= s.length {
            guard let r = rect(p) else { continue }
            let g = ("•" as NSString).size(withAttributes: punkt)
            ("•" as NSString).draw(at: NSPoint(x: r.minX - 14, y: r.midY - g.height / 2), withAttributes: punkt)
        }
        for k in gestaltung.kaestchen where NSMaxRange(k) <= s.length {
            guard let b = kasten(k) else { continue }
            let erledigt = s.substring(with: k).lowercased().contains("x")
            let p = NSBezierPath(roundedRect: b.insetBy(dx: 0.75, dy: 0.75), xRadius: 4, yRadius: 4)
            if erledigt {
                Farbe.nt().setFill(); p.fill()
                let h = NSBezierPath()
                h.move(to: NSPoint(x: b.minX + 4, y: b.midY)); h.line(to: NSPoint(x: b.minX + 7, y: b.maxY - 4.5)); h.line(to: NSPoint(x: b.maxX - 4, y: b.minY + 4.5))
                h.lineWidth = 1.8; h.lineCapStyle = .round; h.lineJoinStyle = .round
                Farbe.ng().setStroke(); h.stroke()
            } else {
                Farbe.nt(0.5).setStroke(); p.lineWidth = 1.5; p.stroke()
            }
        }
    }

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let s = string as NSString
        for k in gestaltung.kaestchen where NSMaxRange(k) <= s.length {
            if let b = kasten(k), b.insetBy(dx: -4, dy: -4).contains(p) { umschalten(k); return }
        }
        if kopierKlick(p) { return }
        if griffDown(p) { return }
        if hinweisKlick(p) { return }
        if bildKlick(p) { return }
        if verweisKlick(p, cmd: e.modifierFlags.contains(.command)) { return }
        super.mouseDown(with: e)
    }

    func umschalten(_ k: NSRange) {
        let z = NSRange(location: k.location + 1, length: 1)
        let neu = (string as NSString).substring(with: z) == " " ? "x" : " "
        if shouldChangeText(in: z, replacementString: neu) { replaceCharacters(in: z, with: neu); didChangeText() }
    }
}

struct Editor: NSViewRepresentable {
    @ObservedObject var m: Heft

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
        tv.usesFindBar = true; tv.isIncrementalSearchingEnabled = true   // ⌘F: Suchen und Ersetzen in der Seite
        tv.isAutomaticQuoteSubstitutionEnabled = false; tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false; tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false; tv.isAutomaticDataDetectionEnabled = false
        tv.drawsBackground = false
        tv.insertionPointColor = Farbe.nt()
        tv.isVerticallyResizable = true; tv.autoresizingMask = NSView.AutoresizingMask.width
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.typingAttributes = Hervorhebung.grund
        tv.delegate = context.coordinator
        tv.modell = m
        tv.registerForDraggedTypes(tv.registeredDraggedTypes + [.fileURL])
        tv.neuGestalten = { [weak c = context.coordinator] in c?.gestalten() }
        let kopf = NSHostingView(rootView: Eigenschaftenzeile(m: m))
        kopf.autoresizingMask = []
        kopf.safeAreaRegions = []; kopf.sizingOptions = []   // sonst setzt jeder Rollschritt über den Randabstand das ganze Fenster neu
        tv.addSubview(kopf); tv.kopfansicht = kopf
        context.coordinator.ansicht = tv
        context.coordinator.beobachteAenderungen(tv)
        let s = NSScrollView()
        s.documentView = tv
        s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        s.automaticallyAdjustsContentInsets = false; s.contentInsets.top = 58; s.wantsLayer = true
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        let c = context.coordinator
        guard let tv = c.ansicht, c.ladeId != m.ladeId else { return }
        let wechsel = c.ladeId >= 0
        c.ladeId = m.ladeId
        if wechsel, let l = s.layer {
            // Neue Seite kommt von unten herein und federt an ihren Platz.
            let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = Bewegung.still ? 0.15 : 0.22
            l.add(o, forKey: "rein")
            if !Bewegung.still { let y = Bewegung.ca(Bewegung.aufF, "transform.translation.y"); y.fromValue = -28; y.toValue = 0; l.add(y, forKey: "hoch") }
        }
        Bilder.cache.removeAll(); tv.gewaehlt = nil
        tv.umleiten = false; defer { tv.umleiten = true }
        let alt = tv.selectedRange().location, oben = s.contentView.bounds.origin
        tv.string = m.text
        tv.undoManager?.removeAllActions()
        let len = (m.text as NSString).length
        tv.ladeRueckverweise(m.seite)
        if m.ladeBehalten {
            // Änderung von außen oder neuer Kopf: Cursor und Scrollstand halten
            c.gestalten()
            tv.setSelectedRange(NSRange(location: min(len, alt >= m.versatzAb ? max(0, alt + m.versatz) : alt), length: 0))
            s.contentView.scroll(to: oben); s.reflectScrolledClipView(s.contentView)
            m.ladeBehalten = false
        } else {
            c.gestalten()
            tv.setSelectedRange(NSRange(location: Kopf.bereich(m.text as NSString).map(NSMaxRange) ?? 0, length: 0))
            tv.scroll(.zero)
        }
    }

    final class Koordinator: NSObject, NSTextViewDelegate {
        let m: Heft
        weak var ansicht: Textansicht?
        var ladeId = -1
        init(_ m: Heft) { self.m = m }

        private var schluessel = ""
        private var altPara = NSRange(location: 0, length: 0)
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

        /// Alles neu gestalten.
        func gestalten() {
            guard let tv = ansicht, let ts = tv.textStorage else { return }
            Bilder.ordner = m.seite?.deletingLastPathComponent()
            let a = tv.selectedRange()
            tv.gestaltung = Hervorhebung.anwenden(ts, auswahl: a)
            gestaltet(tv)
        }

        private func gestaltet(_ tv: Textansicht) {
            let s = tv.string as NSString
            altPara = s.paragraphRange(for: NSRange(location: min(tv.selectedRange().location, s.length), length: 0))
            offen = nil; mehrere = false
            schluessel = Self.schluessel(tv)
            tv.needsDisplay = true
            tv.ordneTabellen()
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

        /// Ändert sich der Absatz der Auswahl (oder ob der Kopf offen ist), werden die Zeichen neu versteckt oder gezeigt.
        private static func schluessel(_ tv: Textansicht) -> String {
            let s = tv.string as NSString, a = tv.selectedRange()
            let p = s.paragraphRange(for: NSRange(location: min(a.location, s.length), length: 0))
            return "\(p.location),\(p.length),\(a.length),\(a.location < (Kopf.bereich(s).map(NSMaxRange) ?? 0))"
        }

        func textViewDidChangeSelection(_ n: Notification) {
            NotificationCenter.default.post(name: Notification.Name("HeftCursor"), object: n.object, userInfo: ["pos": (n.object as? NSTextView)?.selectedRange().location ?? 0])
            ansicht?.tabelleUmleiten()
            guard let tv = ansicht, Self.schluessel(tv) != schluessel else { return }
            if offen != nil { aktualisieren() } else { gestalten() }
        }

        func textDidChange(_ n: Notification) {
            guard let tv = ansicht, ladeId == m.ladeId else { return }   // Modell ist schon bei der nächsten Seite: sonst landet der alte Text in ihrer Datei
            Zeit.messe("gestalten") { if offen != nil || mehrere { aktualisieren() } }
            Zeit.messe("modell") { m.textGeaendert(tv.string) }
            Zeit.messe("slash") { Slash.pruefe(tv) }
        }
    }
}
