// Suche über alle Seiten (⌘K / ⌘P): Overlay oben mittig, Namen zuerst, dann Volltext mit Ausschnitt.
// Einhängen: Suche.beobachte(heft) beim Start, Suche.zeige(app) aus dem Menü.
import AppKit
import Combine
import SwiftUI

struct Fund {
    let url: URL
    let name: String
    let pfad: String          // Ordner relativ zum Tresor
    let ausschnitt: NSAttributedString?
    let stelle: NSRange?      // im ganzen Dateitext (inkl. Kopf)
    var symbol: String? = nil // nur Befehlspalette
    var aktion: (() -> Void)? = nil
}

/// Die Trefferzeilen zeichnen sich selbst (flipped, y nach unten).
final class Trefferliste: NSView {
    override var isFlipped: Bool { true }
    static let zeile: CGFloat = 34
    var funde: [Fund] = [] { didSet { frame.size.height = Self.zeile * CGFloat(funde.count); needsDisplay = true } }
    var wahl = 0 { didSet { needsDisplay = true } }
    var klick: (Int) -> Void = { _ in }
    var zeit: Double?   // nur während der Öffnungsbewegung: Treffer fallen gestaffelt herein

    override func mouseDown(with e: NSEvent) {
        let i = Int(convert(e.locationInWindow, from: nil).y / Self.zeile)
        if i >= 0, i < funde.count { klick(i) }
    }

    override func draw(_ dirty: NSRect) {
        for (i, f) in funde.enumerated() {
            let y = CGFloat(i) * Self.zeile
            guard y + Self.zeile >= dirty.minY, y <= dirty.maxY else { continue }
            let an = i == wahl
            let ein = zeit.map { min(1, max(0, ($0 - 0.1 - Double(i) * 0.03) / 0.2)) } ?? 1
            NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
            if ein < 1 { let t = NSAffineTransform(); t.translateX(by: 0, yBy: (1 - ein) * -8); t.concat(); NSGraphicsContext.current?.cgContext.setAlpha(ein) }
            if an { Farbe.nt().setFill(); NSBezierPath(roundedRect: NSRect(x: 5, y: y + 1, width: bounds.width - 10, height: Self.zeile - 2), xRadius: 7, yRadius: 7).fill() }
            let haupt: NSColor = an ? Farbe.ng() : Farbe.nt(0.9), grau: NSColor = an ? Farbe.ng(0.5) : Farbe.nt(0.45)
            let sy = f.symbol ?? (f.stelle == nil ? "doc.text" : "text.alignleft")
            if let b = NSImage(systemSymbolName: sy, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) {
                let t = b.tinted(haupt.withAlphaComponent(0.75)); t.draw(in: NSRect(x: 16, y: y + 8, width: 18, height: 18))
            }
            let pfad = NSAttributedString(string: f.pfad, attributes: [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: grau])
            let pw = min(pfad.size().width, 130)
            pfad.draw(in: NSRect(x: bounds.width - 16 - pw, y: y + 9, width: pw, height: 16))
            let links = NSRect(x: 44, y: y + 8, width: bounds.width - 44 - 16 - pw - 12, height: 18)
            let text = NSMutableAttributedString()
            if let a = f.ausschnitt {
                let m = NSMutableAttributedString(attributedString: a)
                m.enumerateAttribute(.font, in: NSRange(location: 0, length: m.length)) { v, r, _ in
                    let fett = (v as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) == true
                    m.addAttribute(.foregroundColor, value: fett ? (an ? Farbe.ng() : Farbe.nt()) : grau, range: r)
                }
                text.append(NSAttributedString(string: f.name + "  ", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: haupt]))
                text.append(m)
            } else {
                text.append(NSAttributedString(string: f.name, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: haupt]))
            }
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            text.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: text.length))
            text.draw(in: links)
        }
    }
}

private extension NSImage {
    func tinted(_ c: NSColor) -> NSImage {
        let n = NSImage(size: size, flipped: false) { r in self.draw(in: r); c.set(); r.fill(using: .sourceAtop); return true }
        return n
    }
}

final class Eingabe: NSObject, NSTextFieldDelegate {
    func controlTextDidChange(_ n: Notification) { Suche.anfrage = (n.object as? NSTextField)?.stringValue ?? ""; Suche.aktualisiere() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.moveDown(_:)): Suche.bewege(1)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): Suche.bewege(-1)
        case #selector(NSResponder.insertTab(_:)): Suche.bewege(1)
        case #selector(NSResponder.insertNewline(_:)): Task { await Suche.bestaetige() }
        case #selector(NSResponder.cancelOperation(_:)): Suche.schliesse()
        default: return false
        }
        return true
    }
}

enum Suche {
    struct Seite { let url: URL; let name: String; let pfad: String; let text: String; let kopfEnde: Int }

    static weak var heft: Heft?
    static weak var fenster: NSWindow?
    static var seiten: [Seite] = []
    static var zuletzt: [URL] = []
    static var anfrage = ""
    static var funde: [Fund] = []
    static var wahl: Int { get { liste.wahl } set { liste.wahl = newValue } }
    static var overlay: NSView?   // NSGlassEffectView
    static let liste = Trefferliste()
    static var feld = NSTextField()
    static var scroll = NSScrollView()
    static var monitor: Any?
    static let eingabe = Eingabe()
    static var abo: AnyCancellable?
    static var ladeId = 0
    static var laedt = false                 // Skelett, solange der Tresor zum ersten Mal eingelesen wird (mind. 250 ms)
    static var skelett: NSHostingView<Skelett>?
    static var offen: Bool { overlay != nil }
    static var palette = false               // dasselbe Overlay als Befehlspalette (⌘⇧P)

    static func beobachte(_ h: Heft) {
        heft = h
        // Zuletzt bleibt über Neustarts; Tests, Demo und fremde Tresore rühren die Einstellung nicht an
        let merken = !testbetrieb && !demoModus && ProcessInfo.processInfo.environment["HEFT_ROOT"] == nil
        if merken { zuletzt = (UserDefaults.standard.stringArray(forKey: "zuletzt") ?? []).map { URL(fileURLWithPath: $0) } }
        abo = h.$seite.sink { u in
            guard let u else { return }
            zuletzt.removeAll { $0 == u }; zuletzt.insert(u, at: 0); if zuletzt.count > 8 { zuletzt.removeLast() }
            if merken { UserDefaults.standard.set(zuletzt.map(\.path), forKey: "zuletzt") }
        }
    }

    // MARK: Daten

    /// Liest alle .md des Tresors im Hintergrund ein (PDF/ und bilder/ fallen schon in Tresor.lies weg).
    static func laden() {
        ladeId += 1; let id = ladeId
        let t0 = CACurrentMediaTime()
        if seiten.isEmpty { laedt = true }
        var urls: [URL] = []
        func sammle(_ ks: [Knoten]) { for k in ks { if k.ordner { sammle(k.kinder) } else { urls.append(k.url) } } }
        sammle(Tresor.lies())
        let wurzel = Tresor.wurzel.standardizedFileURL.path
        Task.detached {
            let rohe: [(URL, String)] = urls.compactMap { u in (try? String(contentsOf: u, encoding: .utf8)).map { (u, Sichern.lf($0).text) } }
            let rest = 0.25 - (CACurrentMediaTime() - t0)
            if await MainActor.run(body: { laedt }) && rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1e9)) }
            await MainActor.run {
                guard id == ladeId else { return }
                laedt = false
                seiten = rohe.map { u, t in
                    let ordner = u.deletingLastPathComponent().standardizedFileURL.path
                    let pfad = ordner == wurzel ? "" : String(ordner.dropFirst(wurzel.count + 1))
                    return Seite(url: u, name: u.deletingPathExtension().lastPathComponent, pfad: pfad, text: t, kopfEnde: Kopf.bereich(t as NSString).map(NSMaxRange) ?? 0)
                }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }   // einmal hier statt je Tastendruck in finde()
                if offen { aktualisiere() }
            }
        }
    }

    // MARK: Suchen (rein, ohne UI)

    static let opt: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func finde(_ q: String, in seiten: [Seite], zuletzt: [URL], max: Int = 30) -> [Fund] {
        let q = q.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return zuletzt.compactMap { u in seiten.first { $0.url == u } }.prefix(8).map { Fund(url: $0.url, name: $0.name, pfad: $0.pfad, ausschnitt: nil, stelle: nil) } }
        var namen = seiten.compactMap { s -> (Seite, Bool)? in
            let r = (s.name as NSString).range(of: q, options: opt)
            return r.location == NSNotFound ? nil : (s, r.location == 0)
        }
        namen.sort { $0.1 != $1.1 ? $0.1 : $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
        var out = namen.map { Fund(url: $0.0.url, name: $0.0.name, pfad: $0.0.pfad, ausschnitt: nil, stelle: nil) }
        let schon = Set(out.map(\.url))
        for s in seiten where !schon.contains(s.url) {   // seiten kommt nach Namen sortiert aus laden()
            if out.count >= max { break }   // mehr wird nicht gezeigt, also auch kein Ausschnitt dafür
            let t = s.text as NSString
            let r = t.range(of: q, options: opt, range: NSRange(location: s.kopfEnde, length: t.length - s.kopfEnde))
            if r.location == NSNotFound { continue }
            out.append(Fund(url: s.url, name: s.name, pfad: s.pfad, ausschnitt: ausschnitt(t, r), stelle: r))
        }
        return Array(out.prefix(max))
    }

    /// Eine Zeile um den Treffer, Markdown-Zeichen weg, Treffer fett.
    static func ausschnitt(_ t: NSString, _ r: NSRange) -> NSAttributedString {
        let z = t.lineRange(for: r)
        func reinige(_ s: String) -> String { String(s.filter { !"#*_`>|[]!~".contains($0) }).replacingOccurrences(of: "\n", with: " ") }
        func ersetzt(_ s: String, _ muster: String, _ durch: String) -> String { s.replacingOccurrences(of: muster, with: durch, options: .regularExpression) }
        // [[Ziel|Text]] zeigt nur den Text; steht der Treffer im Ziel, nur das Ziel
        let ziel = "\\[\\[[^\\]|\\n]*"
        let vorRoh = t.substring(with: NSRange(location: z.location, length: r.location - z.location))
        var nachRoh = t.substring(with: NSRange(location: NSMaxRange(r), length: NSMaxRange(z) - NSMaxRange(r)))
        if vorRoh.range(of: ziel + "$", options: .regularExpression) != nil { nachRoh = ersetzt(nachRoh, "^([^\\]|\\n]*)\\|[^\\]\\n]*", "$1") }
        var vor = reinige(ersetzt(vorRoh, ziel + "\\|", ""))
        vor = vor.replacingOccurrences(of: "^\\s*([-+]|\\d+\\.)\\s", with: "", options: .regularExpression)
        let nach = reinige(ersetzt(nachRoh, ziel + "\\|", ""))
        let tr = ersetzt(vor, "^\\s+", "")
        let a = NSMutableAttributedString(string: (tr.count > 24 ? "…" + tr.suffix(24) : tr), attributes: [.font: NSFont.systemFont(ofSize: 13)])
        a.append(NSAttributedString(string: t.substring(with: r), attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold)]))
        a.append(NSAttributedString(string: nach.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression), attributes: [.font: NSFont.systemFont(ofSize: 13)]))
        return a
    }

    // MARK: Overlay

    static var inhalt = NSView()          // feste Größe, oben bündig: so bleibt der Inhalt beim Wachsen unverzerrt
    static var ziel = NSRect.zero
    static var animiert = false
    static let breite: CGFloat = 580
    private static var hoehe: CGFloat = 0, wuchs = 0   // gerade gezeigte Höhe, federt der Zielhöhe nach, wenn sich die Zahl der Treffer ändert

    /// Zielrahmen mit der gerade gezeigten Höhe, die Oberkante bleibt stehen.
    private static func rahmen(_ o: NSView) -> NSRect {
        NSRect(x: ziel.minX, y: o.superview?.isFlipped == false ? ziel.maxY - hoehe : ziel.minY, width: ziel.width, height: hoehe)
    }

    /// Rechteck der Lupe in Koordinaten von cv.
    private static func lupe(_ cv: NSView) -> NSRect {
        let l = UI.s.lupe
        if l.isEmpty { return NSRect(x: cv.bounds.maxX - 100, y: cv.isFlipped ? 10 : cv.bounds.maxY - 42, width: 32, height: 32) }
        return NSRect(x: l.minX, y: cv.isFlipped ? l.minY : cv.bounds.height - l.maxY, width: l.width, height: l.height)
    }

    private static func setzeRahmen(_ o: NSGlassEffectView, _ r: NSRect, _ alpha: CGFloat) {
        o.frame = r
        o.cornerRadius = min(14 + (1 - min(1, r.height / 56)) * 4, r.height / 2)
        if let k = Glas.kante(in: inhalt) { k.frame = inhalt.bounds; k.radius = o.cornerRadius }
        inhalt.frame = NSRect(x: 0, y: 0, width: r.width, height: r.height)
        pin.frame.origin = NSPoint(x: (r.width - ziel.width) / 2, y: r.height - ziel.height)
        pin.alphaValue = alpha
    }
    static var pin = NSView()

    static func zeigePalette(_ a: App) {
        if offen { schliesse(); return }
        palette = true
        zeige(a)
    }

    static func zeige(_ a: App) {
        if offen { schliesse(); return }
        guard let cv = a.fenster.contentView else { return }
        fenster = a.fenster
        if !palette { laden() }
        anfrage = ""
        pin = NSView(frame: NSRect(x: 0, y: 0, width: breite, height: 56))
        let v = pin
        feld = NSTextField(frame: NSRect(x: 46, y: 0, width: breite - 62, height: 24))
        feld.isBordered = false; feld.drawsBackground = false; feld.focusRingType = .none
        feld.font = .systemFont(ofSize: 17); feld.textColor = Farbe.nt()
        feld.placeholderAttributedString = NSAttributedString(string: palette ? T("Befehl suchen", "Search commands") : T("Seite oder Text suchen", "Search pages or text"), attributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: Farbe.nt(0.35)])
        feld.delegate = eingabe
        let bild = NSImage(systemSymbolName: palette ? "command" : "magnifyingglass", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 15, weight: .regular))!
        let lupeBild = NSImageView(image: bild)
        lupeBild.imageScaling = .scaleNone; lupeBild.imageAlignment = .alignCenter   // sonst verzerrt in 20x20
        lupeBild.contentTintColor = Farbe.nt(0.5); lupeBild.frame = NSRect(x: 16, y: 0, width: 22, height: 22)
        liste.frame = NSRect(x: 0, y: 0, width: breite, height: 0)
        liste.klick = { i in wahl = i; Task { await bestaetige() } }
        scroll = NSScrollView(frame: .zero)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = false; scroll.documentView = liste
        [feld, lupeBild, scroll].forEach { v.addSubview($0) }
        inhalt = NSView(frame: .zero)
        inhalt.wantsLayer = true; inhalt.layer?.masksToBounds = true; inhalt.autoresizesSubviews = false
        inhalt.addSubview(v)
        let g = NSGlassEffectView(frame: .zero)
        g.contentView = inhalt
        Glas.veredle(g, inhalt: inhalt)
        Ebene.von(cv).addSubview(g)   // SwiftUI zeichnet über eigene AppKit-Unteransichten, darum eine Ebene darüber
        overlay = g
        UI.s.sucheOffen = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in MainActor.assumeIsolated {
            if let o = overlay, o.window != nil, !o.bounds.contains(o.convert(e.locationInWindow, from: nil)) { schliesse() }
            return e
        } }
        animiert = true; hoehe = 0
        aktualisiere()
        let start = lupe(cv), still = Bewegung.still
        setzeRahmen(g, still ? ziel : start, still ? 0 : 0)
        a.fenster.makeFirstResponder(feld)
        Bewegung.takte(still ? 0.15 : 0.7, { t in
            guard overlay === g else { return }
            let p = still ? 1 : Bewegung.wert(Bewegung.aufF, t), ziel = rahmen(g)
            let r = NSRect(x: start.minX + (ziel.minX - start.minX) * p, y: start.minY + (ziel.minY - start.minY) * p,
                           width: max(1, start.width + (ziel.width - start.width) * p), height: max(1, start.height + (ziel.height - start.height) * p))
            setzeRahmen(g, r, still ? min(1, t / 0.15) : min(1, max(0, (t - 0.06) / 0.16)))
            liste.zeit = still ? nil : t; liste.needsDisplay = true
        }, fertig: { if overlay === g { animiert = false; liste.zeit = nil; liste.needsDisplay = true; setzeRahmen(g, rahmen(g), 1) } })
    }

    static func schliesse() {
        let o = overlay as? NSGlassEffectView
        overlay = nil; skelett = nil; laedt = false; palette = false
        UI.s.sucheOffen = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        ladeId += 1
        if let cv = fenster?.contentView, let tv = textansicht(cv) { fenster?.makeFirstResponder(tv) }
        guard let o, let cv = o.superview else { return }
        animiert = false
        let von = o.frame, nach = lupe(cv), st = pin, still = Bewegung.still
        // Eine Seite zu öffnen hält den Hauptthread kurz an: dann wartet die Bewegung (höchstens 0,15 s), statt halb fertig einzusteigen
        let dauer = still ? 0.12 : 0.3; var alt = 0.0, pause = 0.0
        Bewegung.takte(dauer + 0.15, { roh in
            pause = min(0.15, pause + max(0, roh - alt - 1.0 / 60)); alt = roh
            let t = roh - pause
            if t >= dauer { o.removeFromSuperview(); return }
            let p = still ? 0 : Bewegung.wert(Bewegung.zuF, t)
            let r = NSRect(x: von.minX + (nach.minX - von.minX) * p, y: von.minY + (nach.minY - von.minY) * p,
                           width: max(1, von.width + (nach.width - von.width) * p), height: max(1, von.height + (nach.height - von.height) * p))
            if still { o.alphaValue = 1 - t / 0.12 } else {
                o.frame = r; o.cornerRadius = min(14, r.height / 2)
                st.alphaValue = max(0, 1 - t / 0.09)
            }
        }, fertig: { o.removeFromSuperview() })
    }

    static func textansicht(_ v: NSView) -> Textansicht? {
        if let t = v as? Textansicht { return t }
        for s in v.subviews { if let t = textansicht(s) { return t } }
        return nil
    }

    static func setze(_ q: String) { feld.stringValue = q; anfrage = q; aktualisiere() }

    static func aktualisiere() {
        funde = palette ? Palette.finde(anfrage, Palette.befehle(heft)) : finde(anfrage, in: seiten, zuletzt: zuletzt)
        liste.funde = funde; wahl = 0
        layout()
    }

    static func layout() {
        guard let o = overlay as? NSGlassEffectView, let cv = o.superview else { return }
        let sichtbar = funde.isEmpty && laedt ? 3 : min(funde.count, 9)
        let lh = CGFloat(sichtbar) * Trefferliste.zeile + (sichtbar > 0 ? 8 : 0)
        let h = 56 + lh, b = breite
        let y: CGFloat = cv.isFlipped ? 90 : cv.bounds.height - 90 - h, vorher = ziel.height
        ziel = NSRect(x: (cv.bounds.width - b) / 2, y: y, width: b, height: h)
        o.autoresizingMask = [.minXMargin, .maxXMargin, cv.isFlipped ? .maxYMargin : .minYMargin]
        pin.frame.size = NSSize(width: b, height: h)
        // Unterkante des Inhalts ist unten (nicht flipped): Feld oben, Liste darunter
        feld.frame.origin.y = h - 40
        pin.subviews.first { $0 is NSImageView }!.frame.origin.y = h - 40
        scroll.frame = NSRect(x: 0, y: 4, width: b, height: lh - (lh > 0 ? 8 : 0))
        liste.frame.size.width = b
        scroll.isHidden = funde.isEmpty
        let zeigen = funde.isEmpty && laedt
        if zeigen && skelett == nil { let h = NSHostingView(rootView: Skelett(zeilen: 3)); h.alphaValue = 0; pin.addSubview(h); skelett = h; NSAnimationContext.runAnimationGroup { $0.duration = 0.2; h.animator().alphaValue = 1 } }
        if let h = skelett { h.frame = NSRect(x: 18, y: 8, width: b - 36, height: max(0, lh - 16)); if !zeigen { skelett = nil; NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; h.animator().alphaValue = 0 }, completionHandler: { h.removeFromSuperview() }) } }
        if !funde.isEmpty { liste.scrollToVisible(NSRect(x: 0, y: CGFloat(wahl) * Trefferliste.zeile, width: 1, height: Trefferliste.zeile)) }
        if hoehe == 0 || Bewegung.still { hoehe = h } else if h != vorher {
            wuchs += 1
            let lauf = wuchs, von = hoehe, feder = h > von ? Bewegung.gleitF : Bewegung.zuF
            Bewegung.takte(0.6, { t in
                guard lauf == wuchs, overlay === o else { return }
                hoehe = t >= 0.6 ? h : von + (h - von) * Bewegung.wert(feder, t)
                if !animiert { setzeRahmen(o, rahmen(o), 1) }
            })
        }
        setzeRahmen(o, animiert ? o.frame : rahmen(o), animiert ? pin.alphaValue : 1)   // auch beim Öffnen sofort, sonst steht der neue Inhalt ein Bild lang versetzt
    }

    static func bewege(_ d: Int) {
        guard !funde.isEmpty else { return }
        wahl = (wahl + d + funde.count) % funde.count
        liste.scrollToVisible(NSRect(x: 0, y: CGFloat(wahl) * Trefferliste.zeile, width: 1, height: Trefferliste.zeile))
    }

    /// Öffnet den gewählten Treffer: Seite laden, Cursor an die Fundstelle, kurz markieren.
    static func bestaetige() async {
        guard wahl < funde.count, let h = heft else { return }
        let f = funde[wahl], q = anfrage.trimmingCharacters(in: .whitespaces)
        schliesse()
        if let a = f.aktion { a(); return }
        let ziel = f.url.resolvingSymlinksInPath()
        if h.code != nil || h.seite?.resolvingSymlinksInPath() != ziel { h.oeffne(f.url) }   // die offene Seite nicht neu laden
        guard f.stelle != nil, h.seite?.resolvingSymlinksInPath() == ziel, let cv = fenster?.contentView else { return }
        // im Editorstand suchen: er kann von der gelesenen Datei abweichen
        let t = h.text as NSString, k = Kopf.bereich(t).map(NSMaxRange) ?? 0
        let st = t.range(of: q, options: opt, range: NSRange(location: k, length: t.length - k))
        guard st.location != NSNotFound else { return }
        for _ in 0..<60 {
            if let tv = textansicht(cv), tv.string == h.text, (tv.string as NSString).length >= NSMaxRange(st) {
                tv.setSelectedRange(st)
                tv.scrollRangeToVisible(st)
                tv.showFindIndicator(for: st)
                return
            }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
    }
}

/// Durchsichtige Ebene über der SwiftUI-Wurzel, gleiche (gekippte) Koordinaten wie die contentView.
final class Ebene: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === self ? nil : v }
    static func von(_ cv: NSView) -> NSView {
        guard let rahmen = cv.superview else { return cv }
        if let e = rahmen.subviews.first(where: { $0 is Ebene }) { return e }
        let e = Ebene(frame: cv.frame); e.autoresizingMask = [.width, .height]
        rahmen.addSubview(e, positioned: .above, relativeTo: cv); return e
    }
}
