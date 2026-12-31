// "/"-Menü: öffnet sich bei "/" am Zeilenanfang oder nach einem Leerzeichen, filtert beim Weitertippen.
// Einhängen: Slash.pruefe(textView) in textDidChange. Tasten über einen lokalen NSEvent-Monitor.
import AppKit
import QuartzCore

final class MenueAnsicht: NSView {
    var zeileVon: (NSPoint) -> Int? = { _ in nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { if let i = zeileVon(convert(e.locationInWindow, from: nil)), i != Slash.wahl { Slash.wahl = i; Slash.zeige() } }
    override func mouseDown(with e: NSEvent) { if let i = zeileVon(convert(e.locationInWindow, from: nil)) { Slash.klick(i) } }
}

/// Passt alles hinein, rollt die Seite darunter weiter wie bisher.
final class MenueRolle: NSScrollView {
    override func scrollWheel(with e: NSEvent) {
        if let d = documentView, d.frame.height > frame.height { super.scrollWheel(with: e) } else { nextResponder?.scrollWheel(with: e) }
    }
}

enum Slash {
    struct Eintrag { let name: String; let symbol: String?; let kuerzel: String; let md: String; let zeile: Bool; var suche = ""; var zurueck = 0 }
    static let englisch = ["Überschrift 1": "Heading 1", "Überschrift 2": "Heading 2", "Überschrift 3": "Heading 3", "Liste": "Bulleted List", "Nummerierte Liste": "Numbered List", "Aufgabe": "To-do", "Zitat": "Quote", "Tabelle": "Table", "Bild": "Image", "Code-Block": "Code Block", "Hinweis": "Callout", "Ausklapp-Block": "Toggle", "Trennlinie": "Divider", "Seitenumbruch": "Page Break", "Formel": "Math"]
    static func anzeige(_ e: Eintrag) -> String { UI.s.englisch ? (englisch[e.name] ?? e.name) : e.name }
    static let eintraege: [Eintrag] = [
        .init(name: "Text", symbol: "text.alignleft", kuerzel: "", md: "", zeile: false),
        .init(name: "Überschrift 1", symbol: nil, kuerzel: "H1", md: "# ", zeile: true),
        .init(name: "Überschrift 2", symbol: nil, kuerzel: "H2", md: "## ", zeile: true),
        .init(name: "Überschrift 3", symbol: nil, kuerzel: "H3", md: "### ", zeile: true),
        .init(name: "Liste", symbol: "list.bullet", kuerzel: "-", md: "- ", zeile: true),
        .init(name: "Nummerierte Liste", symbol: "list.number", kuerzel: "1.", md: "1. ", zeile: true),
        .init(name: "Aufgabe", symbol: "checkmark.square", kuerzel: "[ ]", md: "- [ ] ", zeile: true),
        .init(name: "Zitat", symbol: "text.quote", kuerzel: ">", md: "> ", zeile: true),
        .init(name: "Tabelle", symbol: "tablecells", kuerzel: "", md: "|  |  |  |\n| --- | --- | --- |\n|  |  |  |\n", zeile: true),
        .init(name: "Bild", symbol: "photo", kuerzel: "", md: "", zeile: true),
        .init(name: "Code-Block", symbol: "chevron.left.forwardslash.chevron.right", kuerzel: "```", md: "```\n\n```\n", zeile: true, suche: "code python snippet", zurueck: 5),
        .init(name: "Formel", symbol: "function", kuerzel: "$$", md: "$$\n\n$$\n", zeile: true, suche: "math latex formula equation mathe", zurueck: 4),
        .init(name: "Hinweis", symbol: "info.circle", kuerzel: "", md: "> [!hinweis] ", zeile: true, suche: "callout note info tip warning"),
        .init(name: "Ausklapp-Block", symbol: "chevron.right", kuerzel: "", md: "> [!info]- \n> ", zeile: true, suche: "toggle details collapse", zurueck: 3),
        .init(name: "Trennlinie", symbol: "minus", kuerzel: "---", md: "---\n\n", zeile: true, suche: "divider rule hr line"),
        .init(name: "Seitenumbruch", symbol: "arrow.down.to.line", kuerzel: "", md: "<!-- seitenumbruch -->\n\n", zeile: true),
    ]

    /// Blöcke plus Vorlagen aus dem Tresor.
    static var alle: [Eintrag] { eintraege + Vorlagen.eintraege(titel: Vorlagen.offenerTitel) }

    static weak var ansicht: NSTextView?
    static var start = -1                 // Position des "/"
    static var treffer: [Eintrag] = []
    static var wahl = 0
    static var gewaehlt = false           // mit ↑/↓/Tab selbst ausgesucht
    static var abgelehnt = -1             // mit Esc geschlossener "/"
    static var menue: NSView?
    private static var auf = 0.0   // seit wann das Menü offen ist
    static var monitor: Any?
    static var mausMonitor: Any?
    static var selBeobachter: Any?
    static var verweis = false            // Menü zeigt Seiten für "[[" statt Blöcke

    static var offen: Bool { menue != nil }

    /// Nach jeder Textänderung: "/filter" links vom Cursor suchen, Menü öffnen, aktualisieren oder schließen.
    static func pruefe(_ tv: NSTextView) {
        let s = tv.string as NSString, c = tv.selectedRange().location
        // "[[" in derselben Zeile links vom Cursor, ohne "]" dazwischen: Seitenvorschläge
        let zeile = s.lineRange(for: NSRange(location: c, length: 0)).location
        // in Code bleibt "/" und "[[" reiner Text: Zaun, oder ungerade Zahl Backticks links in der Zeile
        let ticks = s.substring(with: NSRange(location: zeile, length: c - zeile)).utf16.filter { $0 == 0x60 }.count
        if (tv as? Textansicht)?.imCode(c) == true || ticks % 2 == 1 { schliesse(); return }
        let kl = s.range(of: "[[", options: .backwards, range: NSRange(location: zeile, length: c - zeile))
        let vf = kl.length > 0 ? s.substring(with: NSRange(location: NSMaxRange(kl), length: c - NSMaxRange(kl))) : ""
        if kl.length > 0, kl.location != abgelehnt, !vf.contains("]"), !vf.contains("|") {
            let filter = vf
            let f = Verweise.falte(filter)
            let t = Verweise.alle.filter { f.isEmpty || Verweise.falte($0).contains(f) }.prefix(8).map {
                Eintrag(name: Verweise.kurz($0), symbol: "doc.text", kuerzel: Verweise.ordnerVon($0), md: "[[\(Verweise.kurz($0))]]", zeile: false)
            }
            guard !t.isEmpty else { schliesse(); return }
            if start != kl.location || !verweis { wahl = 0 }
            ansicht = tv; start = kl.location; treffer = Array(t); wahl = min(wahl, t.count - 1); verweis = true
            zeige(); return
        }
        verweis = false
        var i = c
        while i > 0, c - i < 24, !isSpace(s.character(at: i - 1)) { if s.character(at: i - 1) == 0x2F { break }; i -= 1 }
        guard i > 0, s.character(at: i - 1) == 0x2F, i - 1 != abgelehnt, i - 1 == 0 || isSpace(s.character(at: i - 2)) else { schliesse(); return }
        let filter = s.substring(with: NSRange(location: i, length: c - i))
        let o: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let passt = alle.filter { filter.isEmpty || $0.name.range(of: filter, options: o) != nil || anzeige($0).range(of: filter, options: o) != nil || $0.suche.range(of: filter, options: o) != nil }
        let t = passt.filter { anzeige($0).range(of: filter, options: o.union(.anchored)) != nil || $0.name.range(of: filter, options: o.union(.anchored)) != nil } + passt.filter { anzeige($0).range(of: filter, options: o.union(.anchored)) == nil && $0.name.range(of: filter, options: o.union(.anchored)) == nil }   // Wortanfang zuerst: "/Ta" -> Tabelle vor Zitat
        guard !t.isEmpty else { schliesse(); return }
        if start != i - 1 { wahl = 0 }
        ansicht = tv; start = i - 1; treffer = t; wahl = min(wahl, t.count - 1)
        zeige()
    }

    static func isSpace(_ u: unichar) -> Bool { u == 0x20 || u == 0x0A || u == 0x09 }

    /// Taste fürs offene Menü; true = verbraucht.
    static func taste(_ code: UInt16, shift: Bool = false) -> Bool {
        guard offen else { return false }
        // ohne Filtertext und ohne eigene Wahl ist Return ein Zeilenumbruch ("Pfad ist /" am Satzende)
        if code == 36 || code == 76, !gewaehlt, let tv = ansicht, tv.selectedRange().location == start + (verweis ? 2 : 1) { schliesse(); return false }
        if [125, 126, 48].contains(code) { gewaehlt = true }
        switch code {
        case 125: wahl = (wahl + 1) % treffer.count; zeige()
        case 48: wahl = (wahl + (shift ? treffer.count - 1 : 1)) % treffer.count; zeige()   // Tab / ⇧Tab
        case 126: wahl = (wahl + treffer.count - 1) % treffer.count; zeige()
        case 36, 76: waehle(treffer[wahl])
        case 53: abgelehnt = start; schliesse()
        default: return false
        }
        return true
    }

    /// Mausklick auf Eintrag i (wie Return).
    static func klick(_ i: Int) { if i >= 0, i < treffer.count { waehle(treffer[i]) } }

    static func waehle(_ e: Eintrag) {
        guard let tv = ansicht else { return }
        let c = tv.selectedRange().location, s = tv.string as NSString
        var r = NSRange(location: start, length: c - start)
        if verweis, c + 2 <= s.length, s.substring(with: NSRange(location: c, length: 2)) == "]]" { r.length += 2 }
        let zeilenanfang = start == 0 || s.character(at: start - 1) == 0x0A
        // Tabelle ganz oben: Leerzeile davor, TextKit ignoriert den Abstand vor dem ersten Absatz (sonst Raster über dem Titel)
        let neu = (e.zeile && !zeilenanfang || r.location == 0 && (e.name == "Tabelle" || e.name == "Code-Block") ? "\n" : "")
            + (UI.s.englisch ? e.md.replacingOccurrences(of: "[!hinweis]", with: "[!note]") : e.md)   // Obsidian kennt "hinweis" nicht
        schliesse()
        if e.name == "Bild", let t = tv as? Textansicht {
            if tv.shouldChangeText(in: r, replacementString: "") { tv.replaceCharacters(in: r, with: ""); tv.didChangeText() }
            t.bildWaehlen(); return
        }
        if tv.shouldChangeText(in: r, replacementString: neu) {
            tv.replaceCharacters(in: r, with: neu); tv.didChangeText()
            tv.setSelectedRange(NSRange(location: r.location + (neu as NSString).length - e.zurueck, length: 0))
            if e.name == "Tabelle" { (tv as? Textansicht)?.tabelleFokus(ab: r.location) }
        }
    }

    static func schliesse() {
        if let m = menue {
            if let l = m.layer, !Bewegung.still {   // schrumpft zurück zum Ankerpunkt (Notch-Schließfeder), ohne Nachfedern
                let sk = Bewegung.ca(Bewegung.zuF, "transform.scale"); sk.fromValue = 1; sk.toValue = 0.7; sk.isRemovedOnCompletion = false; sk.fillMode = .forwards
                let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 1; o.toValue = 0; o.duration = 0.16; o.isRemovedOnCompletion = false; o.fillMode = .forwards
                l.add(sk, forKey: "zu"); l.add(o, forKey: "zuo")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { m.removeFromSuperview() }
            } else { Bewegung.takte(0.12, { t in m.alphaValue = 1 - t / 0.12 }, fertig: { m.removeFromSuperview() }) }
        }
        menue = nil; start = -1; verweis = false; gewaehlt = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if let m = mausMonitor { NSEvent.removeMonitor(m); mausMonitor = nil }
        if let o = selBeobachter { NotificationCenter.default.removeObserver(o); selBeobachter = nil }
    }

    static func zeige() {
        guard let tv = ansicht, tv.window != nil else { return }
        lauf += 1
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in MainActor.assumeIsolated { taste(e.keyCode, shift: e.modifierFlags.contains(.shift)) ? nil : e } }
        }
        if mausMonitor == nil {
            mausMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in MainActor.assumeIsolated {
                if let m = menue, m.window != nil, !m.bounds.contains(m.convert(e.locationInWindow, from: nil)) { schliesse() }
                return e
            } }
            selBeobachter = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification, object: tv, queue: .main) { _ in
                MainActor.assumeIsolated { if offen, let t = ansicht { pruefe(t) } }
            }
        }
        // Schon offen: Glas und Inhalt behalten und nur die Zeilen tauschen. Neues Glas reißt die Öffnung ab, neuer Inhalt wird von macOS überblendet (Geisterzeilen)
        let alt = menue as? NSGlassEffectView
        let breite: CGFloat = 280, kopf: CGFloat = 26, zeile: CGFloat = 32, rand: CGFloat = 5
        let hoehe = rand * 2 + kopf + zeile * CGFloat(treffer.count)
        let halter = alt?.contentView ?? NSView()
        let rolle = halter.subviews.first as? MenueRolle ?? MenueRolle()
        let v = rolle.documentView as? MenueAnsicht ?? MenueAnsicht(frame: NSRect(x: 0, y: 0, width: breite, height: hoehe))
        v.subviews.forEach { $0.removeFromSuperview() }
        v.setFrameSize(NSSize(width: breite, height: hoehe))
        v.zeileVon = { p in let i = Int(floor((hoehe - rand - kopf - p.y) / zeile)); return p.x >= 0 && p.x <= breite && i >= 0 && i < treffer.count ? i : nil }
        func text(_ t: String, _ f: NSFont, _ c: NSColor, _ r: NSRect) {
            let l = NSTextField(labelWithString: t); l.font = f; l.textColor = c; l.frame = r; v.addSubview(l)
        }
        // von oben nach unten: Koordinaten mit y nach oben, deshalb von hoehe abziehen
        text(verweis ? T("Seiten", "Pages") : T("Blöcke", "Blocks"), .systemFont(ofSize: 11, weight: .semibold), Farbe.nt(0.4), NSRect(x: rand + 10, y: hoehe - rand - 22, width: 200, height: 16))
        for (i, e) in treffer.enumerated() {
            let y = hoehe - rand - kopf - zeile * CGFloat(i + 1)
            let an = i == wahl, farbe: NSColor = an ? Farbe.ng() : Farbe.nt(0.88)
            if an {
                let h = NSView(frame: NSRect(x: rand, y: y, width: breite - 2 * rand, height: zeile)); h.wantsLayer = true
                h.layer?.backgroundColor = Farbe.cg(Farbe.nt()); h.layer?.cornerRadius = 7; v.addSubview(h)
            }
            if let sy = e.symbol {
                let iv = NSImageView(image: Zeichen.bild(sy)); iv.contentTintColor = farbe; iv.frame = NSRect(x: rand + 10, y: y + 7, width: 18, height: 18); v.addSubview(iv)
            } else {
                let l = NSTextField(labelWithString: e.kuerzel); l.font = .systemFont(ofSize: 11.5, weight: .bold); l.textColor = farbe; l.alignment = .center
                l.frame = NSRect(x: rand + 7, y: y + 8, width: 24, height: 16); v.addSubview(l)
            }
            text(verweis ? e.name : anzeige(e), .systemFont(ofSize: 13), farbe, NSRect(x: rand + 38, y: y + 8, width: 170, height: 17))
            if !e.kuerzel.isEmpty, e.symbol != nil { let l = NSTextField(labelWithString: e.kuerzel); l.font = .systemFont(ofSize: 12); l.textColor = farbe.withAlphaComponent(0.45); l.alignment = .right; l.lineBreakMode = .byTruncatingHead
                l.frame = NSRect(x: breite - rand - 70, y: y + 8, width: 60, height: 16); v.addSubview(l) }
        }
        // Mehr Einträge als Platz: das Menü rollt, und die halbe Zeile am Rand zeigt, dass es weitergeht
        func platz() -> (NSRect, Bool) { ort(tv, breite: breite, hoehe: hoehe) { ((($0 - rand - kopf) / zeile - 0.5).rounded(.down) + 0.5) * zeile + rand + kopf } }
        let (rahmen, unten) = platz()
        let g = alt ?? NSGlassEffectView(frame: rahmen)
        func lege(_ r: NSRect) {
            g.frame = r; halter.setFrameSize(r.size); rolle.frame = halter.bounds
            let y = hoehe - rand - kopf - zeile * CGFloat(wahl + 1)
            v.scrollToVisible(NSRect(x: 0, y: y - rand, width: 1, height: zeile + rand + (wahl == 0 ? kopf + rand : 0)))
        }
        g.cornerRadius = 12
        if alt == nil {
            rolle.drawsBackground = false; rolle.hasVerticalScroller = false; rolle.documentView = v
            halter.addSubview(rolle); g.contentView = halter; auf = CACurrentMediaTime()
        }
        lege(rahmen)
        if alt == nil { Glas.veredle(g, inhalt: halter); tv.addSubview(g) }
        menue = g
        if !Bewegung.still {
            if alt == nil { oeffnen(g, ankerOben: unten) }
            if CACurrentMediaTime() - auf < 0.5 { staffle(v) }
        }
        // Die Hervorhebung gestaltet den neuen Text erst danach; dann sitzen die Zeilen anders
        let stand = lauf
        DispatchQueue.main.async { if menue === g, stand == lauf { lege(platz().0) } }
    }
    private static var lauf = 0   // zählt zeige(): ein überholter Nachlauf legt nichts mehr

    /// Platz unter der Cursorzeile, sonst darüber; nie unter die schwebende Werkzeugleiste. Reicht er nirgends, die größere Seite, gekürzt mit `stufe`.
    private static func ort(_ tv: NSTextView, breite: CGFloat, hoehe: CGFloat, stufe: (CGFloat) -> CGFloat) -> (NSRect, Bool) {
        let marke = tv.subviews.first { $0 is NSTextInsertionIndicator }.map(\.frame).flatMap { $0.height > 0 ? $0 : nil }   // die gezeichnete Schreibmarke
        let p = marke ?? (tv as? Textansicht)?.rect(NSRange(location: start, length: 1)) ?? NSRect(x: tv.textContainerOrigin.x, y: tv.visibleRect.midY, width: 0, height: 18)
        tv.scrollToVisible(p.insetBy(dx: 0, dy: -(hoehe + 12)))
        let sicht = tv.visibleRect
        let drunter = sicht.maxY - 8 - p.maxY - 6, drueber = p.minY - 6 - sicht.minY - 58
        let unten = hoehe <= drunter || (hoehe > drueber && drunter >= drueber)
        let raum = max(unten ? drunter : drueber, 120), h = hoehe <= raum ? hoehe : stufe(raum)
        // tv ist flipped, das Menü wird über seinen Rahmen platziert
        return (NSRect(x: min(max(sicht.minX + 8, p.minX), sicht.maxX - breite - 8), y: unten ? p.maxY + 6 : p.minY - 6 - h, width: breite, height: h), unten)
    }

    /// Quillt federnd von 0,6 aus dem Ankerpunkt (Ecke zur Cursorzeile hin).
    private static func oeffnen(_ g: NSView, ankerOben: Bool) {
        g.wantsLayer = true
        guard let l = g.layer else { return }
        let f = g.frame, fy: CGFloat = (ankerOben == tvFlipped(g)) ? 0 : 1
        l.anchorPoint = CGPoint(x: 0, y: fy)
        l.position = CGPoint(x: f.minX, y: f.minY + fy * f.height)
        let s = Bewegung.ca(Bewegung.aufF, "transform.scale"); s.fromValue = 0.6; s.toValue = 1
        let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.14
        l.add(s, forKey: "auf"); l.add(o, forKey: "ein")
    }
    /// Einträge gestaffelt, gerechnet ab dem Öffnen: Zeilen, die eine Taste mittendrin tauscht, machen dort weiter.
    private static func staffle(_ v: NSView) {
        for (i, sv) in v.subviews.enumerated() {
            sv.wantsLayer = true
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = 0.18; a.beginTime = auf + 0.05 + Double(min(i, 14)) * 0.018; a.fillMode = .backwards
            sv.layer?.add(a, forKey: "stagger")
        }
    }
    private static func tvFlipped(_ g: NSView) -> Bool { g.superview?.isFlipped ?? false }
}
