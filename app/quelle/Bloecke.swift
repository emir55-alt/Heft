// Notion-Blöcke über reinem Markdown: Hinweis-Boxen (Obsidian-Callouts), Ausklapp-Blöcke, Trennlinie, Ziehgriff, Blockverschieben,
// "Wird verlinkt von". Die Datei bleibt Markdown, gestaltet werden nur Attribute und die Zeichnung der Textansicht.
import AppKit
import QuartzCore

struct Callout {
    var kopf: NSRange          // Kopfzeile ohne Zeilenende
    var ganz: NSRange          // alle Zeilen des Zitats ohne letztes Zeilenende
    var typ: String
    var toggle: Bool           // "[!typ]-" oder "[!typ]+"
    var offen: Bool
    var zeichen: NSRange       // das "+"/"-" (Länge 1) oder Länge 0
    func verschoben(_ d: Int) -> Callout { var h = self; h.kopf.location += d; h.ganz.location += d; h.zeichen.location += d; return h }
}

enum Hinweise {
    static let kopf = try! NSRegularExpression(pattern: "^> ?\\[!([^\\]\\s]+)\\]([+-]?)[ \\t]*")
    /// Laufende Klapp-Animationen je Kopfzeile: Öffnung von -> bis, Startzeit.
    static var anim: [Int: (von: Double, bis: Double, t0: Double, feder: Bewegung.Feder)] = [:]

    static func offenheit(_ ort: Int, offen: Bool) -> Double {
        guard let a = anim[ort] else { return offen ? 1 : 0 }
        return min(1, max(0, a.von + (a.bis - a.von) * Bewegung.wert(a.feder, CACurrentMediaTime() - a.t0)))
    }

    static func stil(kopf: Bool, toggle: Bool, ende: Bool = false, hoehe: CGFloat? = nil) -> NSMutableParagraphStyle {
        let ein: CGFloat = toggle ? 56 : 36
        let p = Hervorhebung.absatz(ein, erste: ein, vor: kopf ? 10 : 0, nach: ende ? 14 : 2, zeile: 3)
        p.tailIndent = -12
        if let h = hoehe { p.minimumLineHeight = h; p.maximumLineHeight = h; p.lineSpacing = 0; p.paragraphSpacing = 0 }
        return p
    }

    static func istLinie(_ t: String) -> Bool {
        guard let f = t.first, "-*_".contains(f) else { return false }
        let x = t.trimmingCharacters(in: .whitespaces)
        return x.count >= 3 && x.allSatisfy { $0 == f }
    }

    static func symbol(_ typ: String) -> String {
        switch typ {
        case "hinweis", "info": return "info.circle"
        case "note", "notiz": return "pencil"
        case "tip", "tipp": return "lightbulb"
        case "warning", "warnung", "achtung", "caution": return "exclamationmark.triangle"
        default: return "text.quote"
        }
    }
}

enum Bloecke {
    private static let listeRe = try! NSRegularExpression(pattern: "^(\\s*)([-*+]|\\d+[.)]) ")

    /// Reicht der Bereich an Zitatzeilen heran, wird er auf die ganze Gruppe erweitert (Callout-Zustand läuft über Zeilen).
    static func zitatGruppe(_ s: NSString, _ von: inout Int, _ ende: inout Int) {
        while von > 0 {
            let l = s.lineRange(for: NSRange(location: von - 1, length: 0))
            guard s.character(at: l.location) == 0x3E else { break }
            von = l.location
        }
        while ende < s.length {
            let l = s.lineRange(for: NSRange(location: ende, length: 0))
            guard s.character(at: l.location) == 0x3E else { break }
            ende = NSMaxRange(l)
        }
    }

    /// Alle Blöcke (ohne Zeilenende) nach dem Kopf, in Textreihenfolge. Leerzeilen trennen und sind keine Blöcke.
    static func zerlege(_ s: NSString, _ g: Gestaltung) -> [NSRange] {
        var o: [NSRange] = [], p = g.kopfEnde
        func zeile(_ p: Int) -> (voll: NSRange, z: NSRange, t: String) {
            let voll = s.lineRange(for: NSRange(location: p, length: 0))
            var z = voll
            while z.length > 0, [10, 13].contains(s.character(at: NSMaxRange(z) - 1)) { z.length -= 1 }
            return (voll, z, s.substring(with: z))
        }
        func leer(_ t: String) -> Bool { t.trimmingCharacters(in: .whitespaces).isEmpty }
        func liste(_ t: String) -> Int? { listeRe.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)).map { $0.range(at: 1).length } }
        func kopfzeile(_ t: String) -> Bool { let n = t.prefix { $0 == "#" }.count; return n > 0 && n <= 6 && t.dropFirst(n).first == " " }
        func sonder(_ t: String) -> Bool { t.hasPrefix(">") || t.hasPrefix("```") || t.hasPrefix("|") || kopfzeile(t) || liste(t) != nil || Hinweise.istLinie(t) }
        while p < s.length {
            let a = zeile(p)
            if leer(a.t) { p = NSMaxRange(a.voll); continue }
            var ende = NSMaxRange(a.z), n = a.voll
            func weiter(_ f: (String) -> Bool) {
                while NSMaxRange(n) < s.length {
                    let b = zeile(NSMaxRange(n))
                    if leer(b.t) || !f(b.t) { break }
                    ende = NSMaxRange(b.z); n = b.voll
                }
            }
            if let c = g.codebloecke.first(where: { $0.location == a.voll.location }) ?? g.tabellen.first(where: { $0.location == a.voll.location }) {
                var e = NSMaxRange(c)
                while e > a.z.location, [10, 13].contains(s.character(at: e - 1)) { e -= 1 }
                ende = max(e, NSMaxRange(a.z))
            } else if a.t.hasPrefix(">") { weiter { $0.hasPrefix(">") }
            } else if let ein = liste(a.t) { weiter { t in t.prefix { $0 == " " }.count > ein }
            } else if kopfzeile(a.t) || Hinweise.istLinie(a.t) {
            } else { weiter { !sonder($0) } }
            o.append(NSRange(location: a.z.location, length: ende - a.z.location))
            p = max(NSMaxRange(s.lineRange(for: NSRange(location: ende - 1, length: 0))), NSMaxRange(a.voll))
        }
        return o
    }
}

/// Zustand für Ziehgriff, Ziehen und "Wird verlinkt von".
final class BlockZustand {
    var hover: Int?
    var quelle: Int?
    var slot: Int?
    var hash = 0, kopfEnde = -1
    var frisch = false, laenge = -1        // `liste` passt noch zu Text und Gestaltung: ohne neuen Hash über den ganzen Text
    var liste: [NSRange] = []
    var rueck: Rueckverweise?
    var flug: NSView?
    var spur: NSTrackingArea?
    var codeHover: Int?                    // Anfang des Code-Blocks unter der Maus
    var kopiert: (ort: Int, wann: Date)?   // für "Kopiert" neben dem Knopf
}

extension Textansicht {
    // MARK: Blöcke

    func bloecke() -> [NSRange] {
        let len = (string as NSString).length
        if bz.frisch, bz.laenge == len { return bz.liste }
        bz.frisch = true; bz.laenge = len
        var hs = Hasher(); hs.combine(string); hs.combine(gestaltung.codebloecke.map { $0.location ^ $0.length }); hs.combine(gestaltung.tabellen.map { $0.location ^ $0.length }); hs.combine(gestaltung.kopfEnde)
        let h = hs.finalize()
        if h != bz.hash || bz.kopfEnde != gestaltung.kopfEnde { bz.liste = Bloecke.zerlege(string as NSString, gestaltung); bz.hash = h; bz.kopfEnde = gestaltung.kopfEnde }
        return bz.liste
    }

    func blockRect(_ i: Int) -> NSRect? {
        let bl = bloecke()
        guard bl.indices.contains(i) else { return nil }
        if let t = tabellenAnsichten.first(where: { $0.bereich.location == bl[i].location }) { return t.convert(NSRect(x: 0, y: 0, width: t.tabellenbreite, height: t.tabellenhoehe), to: self) }
        guard let r = rect(bl[i]) else { return nil }
        return NSRect(x: textContainerOrigin.x - 4, y: r.minY - 4, width: bounds.width - 2 * textContainerOrigin.x + 8, height: r.height + 8)
    }

    func blockIndex(bei y: CGFloat) -> Int? {
        let bl = bloecke()
        guard !bl.isEmpty else { return nil }
        let ort = characterIndexForInsertion(at: NSPoint(x: textContainerOrigin.x + 20, y: y))
        var lo = 0, hi = bl.count - 1
        while lo < hi { let m = (lo + hi) / 2; if NSMaxRange(bl[m]) < ort { lo = m + 1 } else { hi = m } }
        for i in [lo, lo - 1, lo + 1] where bl.indices.contains(i) { if let r = blockRect(i), y >= r.minY - 6, y <= r.maxY + 6 { return i } }
        return nil
    }

    func blockAmCursor() -> Int? {
        let l = selectedRange().location
        return bloecke().firstIndex { $0.location <= l && l <= NSMaxRange($0) }
    }

    /// Block i an die Stelle j der Reihenfolge setzen. Eine Textänderung = ein Undo-Schritt.
    @discardableResult
    func verschiebeBlock(_ i: Int, nach j: Int) -> Bool {
        let bl = bloecke(), s = string as NSString
        guard i != j, bl.indices.contains(i), bl.indices.contains(j) else { return false }
        bz.flug?.removeFromSuperview(); bz.flug = nil
        let lo = min(i, j), hi = max(i, j)
        var ord = Array(lo...hi)
        ord.insert(ord.remove(at: i - lo), at: j - lo)
        func gap(_ k: Int) -> String { s.substring(with: NSRange(location: NSMaxRange(bl[k]), length: bl[k + 1].location - NSMaxRange(bl[k]))) }
        var neu = "", versatz = 0
        for (n, k) in ord.enumerated() {
            if k == i { versatz = (neu as NSString).length }
            neu += s.substring(with: bl[k])
            if n < ord.count - 1 { neu += gap(lo + n) }
        }
        let bereich = NSRange(location: bl[lo].location, length: NSMaxRange(bl[hi]) - bl[lo].location)
        let sel = selectedRange()
        let rel = NSLocationInRange(sel.location, NSRange(location: bl[i].location, length: bl[i].length + 1)) ? sel.location - bl[i].location : 0
        let tabelle = tabellenAnsichten.contains { $0.bereich.location == bl[i].location }
        let alt = tabelle ? nil : blockRect(i)
        let bild = alt.flatMap { r -> NSBitmapImageRep? in
            guard let rep = bitmapImageRepForCachingDisplay(in: r) else { return nil }
            cacheDisplay(in: r, to: rep); return rep
        }
        guard shouldChangeText(in: bereich, replacementString: neu) else { return false }
        replaceCharacters(in: bereich, with: neu); didChangeText()
        setSelectedRange(NSRange(location: bereich.location + versatz + min(rel, bl[i].length), length: 0))
        if let alt, let bild, let nr = blockRect(j) { fliege(bild, von: alt, nach: nr) }
        return true
    }

    /// Der Block fliegt als Abbild mit Feder an seinen neuen Platz.
    private func fliege(_ bild: NSBitmapImageRep, von alt: NSRect, nach neu: NSRect) {
        guard !Bewegung.still, abs(alt.minY - neu.minY) > 1 else { return }
        bz.flug?.removeFromSuperview()
        let v = NSView(frame: NSRect(origin: NSPoint(x: alt.minX, y: alt.minY), size: alt.size))
        v.wantsLayer = true
        v.layer?.contents = bild.cgImage; v.layer?.backgroundColor = Farbe.cg(Farbe.grund); v.layer?.cornerRadius = 6
        v.layer?.shadowOpacity = 0.35; v.layer?.shadowRadius = 10; v.layer?.shadowOffset = CGSize(width: 0, height: -3)
        addSubview(v, positioned: .above, relativeTo: nil)
        bz.flug = v
        Bewegung.takte(Bewegung.aufF.dauer * 2, { [weak v] t in
            let f = Bewegung.wert(Bewegung.aufF, t)
            v?.frame.origin.y = alt.minY + (neu.minY - alt.minY) * f
        }, fertig: { [weak self, weak v] in v?.removeFromSuperview(); if self?.bz.flug === v { self?.bz.flug = nil } })
    }

    @discardableResult
    func blockVerschieben(_ d: Int) -> Bool {
        guard let i = blockAmCursor() else { return false }
        let j = i + d
        if bloecke().indices.contains(j) { verschiebeBlock(i, nach: j) }
        return true
    }

    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) { if !blockVerschieben(-1) { super.moveParagraphBackwardAndModifySelection(sender) } }
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) { if !blockVerschieben(1) { super.moveParagraphForwardAndModifySelection(sender) } }

    // MARK: Ziehgriff

    func griffRect(_ i: Int) -> NSRect? {
        guard let r = blockRect(i) else { return nil }
        let b = bloecke()[i], s = string as NSString
        let tabelle = tabellenAnsichten.contains { $0.bereich.location == b.location }
        var z = s.lineRange(for: NSRange(location: b.location, length: 0))
        while z.length > 1, [10, 13].contains(s.character(at: NSMaxRange(z) - 1)) { z.length -= 1 }
        let h = tabelle ? 0 : (rect(z)?.height ?? 0)
        let y = tabelle ? r.minY + 14 : r.minY + 4 + max(min(h / 2, 12), 8)
        return NSRect(x: textContainerOrigin.x - 26, y: y - 11, width: 16, height: 22)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = bz.spur { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(a); bz.spur = a
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.acceptsMouseMovedEvents = true }

    func setzeHover(_ n: Int?) {
        guard n != bz.hover else { return }
        for i in [bz.hover, n] { if let i, let g = griffRect(i) { setNeedsDisplay(g.insetBy(dx: -4, dy: -4)) } }
        bz.hover = n
        guard n != nil, !Bewegung.still else { return }
        leben.griffZeit = CACurrentMediaTime()
        Bewegung.takte(0.35, { [weak self] _ in if let self, let h = self.bz.hover, let g = self.griffRect(h) { self.setNeedsDisplay(g.insetBy(dx: -6, dy: -6)) } })
    }

    override func mouseMoved(with e: NSEvent) {
        super.mouseMoved(with: e)
        guard bz.quelle == nil, gestaltung.bis == .max else { return }
        let p = convert(e.locationInWindow, from: nil)
        setzeCodeHover(codeBlock(bei: p)?.location)
        setzeHover(p.x < textContainerOrigin.x - 40 || p.x > bounds.width - textContainerOrigin.x + 20 ? nil : blockIndex(bei: p.y))
    }

    override func mouseExited(with e: NSEvent) { super.mouseExited(with: e); setzeCodeHover(nil); if bz.quelle == nil { setzeHover(nil) } }

    // MARK: Code kopieren

    static var kopierBrett = NSPasteboard.general   // Tests: ein benanntes Brett, nie die echte Zwischenablage
    static let codeEtikett: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: Farbe.nt(0.4)]

    func codeSprache(_ c: NSRange) -> String {
        let s = string as NSString
        return s.substring(with: s.lineRange(for: NSRange(location: c.location, length: 0))).trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "`" }.trimmingCharacters(in: .whitespaces)
    }

    /// Inhalt ohne die Zaunzeilen.
    func codeInhalt(_ c: NSRange) -> String {
        var z = (string as NSString).substring(with: c).trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        if !z.isEmpty { z.removeFirst() }
        if let l = z.last, l.hasPrefix("```") { z.removeLast() }
        return z.joined(separator: "\n")
    }

    func codeBlock(bei p: NSPoint) -> NSRange? {
        let s = string as NSString, x0 = textContainerOrigin.x
        guard p.x >= x0, p.x <= bounds.width - x0 else { return nil }
        let nah = sichtnah
        return gestaltung.codebloecke.first { NSMaxRange($0) <= s.length && nah.trifft($0) && (rect($0).map { p.y >= $0.minY - 4 && p.y <= $0.maxY + 4 } ?? false) }
    }

    /// Knopf oben rechts im Block, links neben dem Sprachetikett.
    func kopierRect(_ c: NSRange) -> NSRect? {
        guard NSMaxRange(c) <= (string as NSString).length, let r = rect(c) else { return nil }
        var rechts = bounds.width - textContainerOrigin.x - 12
        let l = codeSprache(c)
        if !l.isEmpty { rechts -= (l as NSString).size(withAttributes: Self.codeEtikett).width + 10 }
        return NSRect(x: rechts - 16, y: r.minY - 4 + 3, width: 16, height: 16)
    }

    func kopierSichtbar(_ c: NSRange) -> Bool {
        let o = selectedRange().location
        return bz.codeHover == c.location || (o >= c.location && o <= NSMaxRange(c))
    }

    func setzeCodeHover(_ n: Int?) {
        guard n != bz.codeHover else { return }
        for o in [bz.codeHover, n] { if let o, let c = gestaltung.codebloecke.first(where: { $0.location == o }), let k = kopierRect(c) { setNeedsDisplay(k.insetBy(dx: -70, dy: -4)) } }
        bz.codeHover = n
    }

    func kopierKlick(_ p: NSPoint) -> Bool {
        let nah = sichtnah
        guard let c = gestaltung.codebloecke.first(where: { nah.trifft($0) && kopierSichtbar($0) && (kopierRect($0)?.insetBy(dx: -4, dy: -4).contains(p) ?? false) }) else { return false }
        kopiere(c)
        return true
    }

    func kopiere(_ c: NSRange) {
        Self.kopierBrett.clearContents(); Self.kopierBrett.setString(codeInhalt(c), forType: .string)
        bz.kopiert = (c.location, Date())
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in self?.needsDisplay = true }
    }

    private func zeichneKopieren(_ c: NSRange) {
        guard kopierSichtbar(c), let k = kopierRect(c) else { return }
        if let q = bz.kopiert, q.ort == c.location, Date().timeIntervalSince(q.wann) < 1.2 {
            let t = T("Kopiert", "Copied") as NSString
            let g = t.size(withAttributes: Self.codeEtikett)
            t.draw(at: NSPoint(x: k.maxX - g.width, y: k.midY - g.height / 2), withAttributes: Self.codeEtikett)
        } else {
            bild(symbol("doc.on.doc", Farbe.nt(bz.codeHover == c.location ? 0.6 : 0.4), 12), mitte: NSPoint(x: k.midX, y: k.midY))
        }
    }

    func griffDown(_ p: NSPoint) -> Bool {
        guard let h = bz.hover, let g = griffRect(h), g.insetBy(dx: -6, dy: -6).contains(p) else { return false }
        window?.makeFirstResponder(self)
        bz.quelle = h; bz.slot = nil; needsDisplay = true
        return true
    }

    func slotY(_ s: Int) -> CGFloat? {
        let n = bloecke().count
        guard n > 0 else { return nil }
        if s < n { return blockRect(s).map { $0.minY - 3 } }
        return blockRect(n - 1).map { $0.maxY + 3 }
    }

    override func mouseDragged(with e: NSEvent) {
        guard bz.quelle != nil else { super.mouseDragged(with: e); return }
        autoscroll(with: e)
        let p = convert(e.locationInWindow, from: nil), n = bloecke().count
        var s = 0
        if let b = blockIndex(bei: p.y), let r = blockRect(b) { s = p.y < r.midY ? b : b + 1 } else if let r = blockRect(0), p.y < r.minY { s = 0 } else { s = n }
        if s != bz.slot { bz.slot = s; needsDisplay = true }
    }

    override func mouseUp(with e: NSEvent) {
        guard let q = bz.quelle else { super.mouseUp(with: e); return }
        let slot = bz.slot
        bz.quelle = nil; bz.slot = nil; needsDisplay = true
        if let s = slot { verschiebeBlock(q, nach: s > q ? s - 1 : s) }
    }

    // MARK: Hinweise und Ausklappen

    func hinweisKlick(_ p: NSPoint) -> Bool {
        let s = string as NSString, nah = sichtnah
        for h in gestaltung.hinweise where h.toggle && NSMaxRange(h.ganz) <= s.length && nah.trifft(h.kopf) {
            guard let r = rect(h.kopf) else { continue }
            if p.x >= textContainerOrigin.x, p.x <= textContainerOrigin.x + 60, p.y >= r.minY - 4, p.y <= r.maxY + 4 { klappe(h); return true }
        }
        return false
    }

    /// Schreibt "-" oder "+" in die Datei (Undo) und lässt den Inhalt mit Feder ein- oder ausfahren.
    func klappe(_ h: Callout) {
        guard h.toggle else { return }
        let von: Double = h.offen ? 1 : 0, f = h.offen ? Bewegung.zuF : Bewegung.aufF
        let ort = h.kopf.location, dauer = f.dauer * 2
        if !Bewegung.still { Hinweise.anim[ort] = (von, 1 - von, CACurrentMediaTime(), f) }
        if shouldChangeText(in: h.zeichen, replacementString: h.offen ? "-" : "+") { replaceCharacters(in: h.zeichen, with: h.offen ? "-" : "+"); didChangeText() }
        guard !Bewegung.still else { return }
        let laenge = (string as NSString).length
        Bewegung.takte(dauer, { [weak self] _ in self?.neuGestaltenUm?(ort) }, fertig: { [weak self] in
            guard let self else { return }
            Hinweise.anim[ort] = nil
            if (self.string as NSString).length == laenge { self.neuGestaltenUm?(ort) } else { self.neuGestalten?() }   // währenddessen getippt: `ort` stimmt vielleicht nicht mehr
        })
    }

    // MARK: Zeichnen

    private func symbol(_ name: String, _ farbe: NSColor, _ pt: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pt, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [farbe])))
    }

    private func bild(_ i: NSImage?, mitte: NSPoint) {
        guard let i else { return }
        i.draw(in: NSRect(x: mitte.x - i.size.width / 2, y: mitte.y - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// Vor dem Text: Flächen der Hinweise und des gezogenen Blocks.
    func zeichneBloeckeUnten() {
        let s = string as NSString, nah = sichtnah
        for h in gestaltung.hinweise where NSMaxRange(h.ganz) <= s.length && nah.trifft(h.ganz) {
            guard let r = rect(h.ganz) else { continue }
            let p = NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x + 0.5, y: r.minY - 6, width: bounds.width - 2 * textContainerOrigin.x - 1, height: r.height + 12), xRadius: 8, yRadius: 8)
            Farbe.nt(0.05).setFill(); p.fill()
            Farbe.nt(0.2).setStroke(); p.lineWidth = 1; p.stroke()
        }
        if let q = bz.quelle, let r = blockRect(q) { Farbe.nt(0.07).setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill() }
    }

    /// Nach dem Text: Symbole, Pfeile, Trennlinien, Code-Etikett, Griff, Einfügelinie.
    func zeichneBloeckeOben() {
        let s = string as NSString, x0 = textContainerOrigin.x, breite = bounds.width - 2 * x0, nah = sichtnah
        for h in gestaltung.hinweise where NSMaxRange(h.ganz) <= s.length && nah.trifft(h.kopf) {
            guard let r = rect(h.kopf) else { continue }
            if h.toggle {
                let o = Hinweise.offenheit(h.kopf.location, offen: h.offen)
                NSGraphicsContext.saveGraphicsState()
                let t = NSAffineTransform(); t.translateX(by: x0 + 15, yBy: r.midY); t.rotate(byDegrees: 90 * o); t.concat()
                bild(symbol("chevron.right", Farbe.nt(0.7), 11), mitte: .zero)
                NSGraphicsContext.restoreGraphicsState()
            }
            bild(symbol(Hinweise.symbol(h.typ), Farbe.nt(0.8), 14), mitte: NSPoint(x: x0 + (h.toggle ? 38 : 20), y: r.midY))
        }
        let para = s.paragraphRange(for: NSRange(location: min(selectedRange().location, s.length), length: 0))
        for l in gestaltung.linien where NSMaxRange(l) <= s.length && nah.trifft(l) && !NSLocationInRange(l.location, para) {
            guard let r = rect(l) else { continue }
            Farbe.nt(0.25).setFill(); NSRect(x: x0 + 5, y: r.midY - 0.5, width: breite - 10, height: 1).fill()
        }
        let etikett = Self.codeEtikett
        for c in gestaltung.codebloecke where NSMaxRange(c) <= s.length && nah.trifft(c) {
            zeichneKopieren(c)
            let sprache = codeSprache(c)
            guard !sprache.isEmpty, let r = rect(c) else { continue }
            let g = (sprache as NSString).size(withAttributes: etikett)
            (sprache as NSString).draw(at: NSPoint(x: x0 + breite - 12 - g.width, y: r.minY - 4 + 5), withAttributes: etikett)
        }
        if let q = bz.quelle, let sl = bz.slot, let y = slotY(sl) {
            Farbe.nt(0.9).setFill()
            NSBezierPath(roundedRect: NSRect(x: x0, y: y - 1, width: breite, height: 2), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(ovalIn: NSRect(x: x0 - 3, y: y - 3, width: 6, height: 6)).fill()
            _ = q
        }
        if let h = bz.hover, let g = griffRect(h) {
            Farbe.nt(bz.quelle == nil ? 0.45 : 0.9).setFill()
            let t = CACurrentMediaTime() - leben.griffZeit
            skaliert(Bewegung.still || t > 0.35 ? 1 : Bewegung.wert(Bewegung.druckF, t), um: NSPoint(x: g.midX, y: g.midY)) {
                for sp in 0..<2 { for z in 0..<3 { NSBezierPath(ovalIn: NSRect(x: g.midX - 4.5 + CGFloat(sp) * 6, y: g.midY - 7.5 + CGFloat(z) * 6, width: 3, height: 3)).fill() } }
            }
        }
    }

    // MARK: Wird verlinkt von

    func rueckPosition() {
        guard let r = bz.rueck, !r.isHidden else { return }
        let u = textLayoutManager?.usageBoundsForTextContainer.maxY ?? 0, rand = textContainerOrigin.x
        let f = NSRect(x: rand + 5, y: textContainerOrigin.y + u + 12, width: max(100, bounds.width - 2 * rand - 10), height: r.hoehe)
        if r.frame != f { r.frame = f }
    }

    func ladeRueckverweise(_ url: URL?) {
        if bz.rueck == nil {
            let r = Rueckverweise()
            r.oeffne = { [weak self] u in self?.modell?.oeffne(u) }
            addSubview(r); bz.rueck = r
        }
        bz.rueck?.eintraege = []
        guard let url else { return }
        let w = Tresor.wurzel, rel = Verweise.rel(url)
        Task.detached {
            let j = Kern.rufe(["verweise", w.path, rel])
            let ein = (j["ein"] as? [String]) ?? []
            await MainActor.run { [weak self] in
                guard let self, self.modell?.seite == url else { return }
                self.bz.rueck?.eintraege = ein.map { (name: ($0 as NSString).deletingPathExtension.components(separatedBy: "/").last ?? $0, url: w.appendingPathComponent($0)) }
                self.needsLayout = true
            }
        }
    }
}

/// Ruhige Liste unter dem Seitentext: Seiten, die auf diese verweisen.
final class Rueckverweise: NSView {
    var eintraege: [(name: String, url: URL)] = [] {
        didSet {
            let neu = !eintraege.isEmpty && oldValue.isEmpty
            isHidden = eintraege.isEmpty; needsDisplay = true
            if neu, !Bewegung.still { wantsLayer = true; let o = CABasicAnimation(keyPath: "opacity"); o.fromValue = 0; o.toValue = 1; o.duration = 0.45; layer?.add(o, forKey: "ein") }
        }
    }
    var oeffne: (URL) -> Void = { _ in }
    private var hover = -1
    private static let zeile: CGFloat = 22, kopf: CGFloat = 34, maxZeilen = 5

    override var isFlipped: Bool { true }
    private var gezeigt: Int { eintraege.count > Self.maxZeilen ? Self.maxZeilen - 1 : eintraege.count }
    var hoehe: CGFloat { eintraege.isEmpty ? 0 : Self.kopf + CGFloat(min(eintraege.count, Self.maxZeilen)) * Self.zeile }

    override init(frame: NSRect) { super.init(frame: frame); isHidden = true }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private func zeile(_ p: NSPoint) -> Int { let i = Int((p.y - Self.kopf) / Self.zeile); return p.y >= Self.kopf && i < gezeigt ? i : -1 }
    override func mouseMoved(with e: NSEvent) { let i = zeile(convert(e.locationInWindow, from: nil)); if i != hover { hover = i; needsDisplay = true; (i >= 0 ? NSCursor.pointingHand : NSCursor.arrow).set() } }
    override func mouseExited(with e: NSEvent) { hover = -1; needsDisplay = true }
    override func mouseDown(with e: NSEvent) { let i = zeile(convert(e.locationInWindow, from: nil)); if i >= 0 { oeffne(eintraege[i].url) } }

    override func draw(_ r: NSRect) {
        Farbe.nt(0.12).setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        (T("Wird verlinkt von", "Linked from") as NSString).draw(at: NSPoint(x: 0, y: 12), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: Farbe.nt(0.4)])
        for i in 0..<gezeigt {
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: Farbe.nt(i == hover ? 1 : 0.7), .underlineStyle: i == hover ? NSUnderlineStyle.single.rawValue : 0]
            (eintraege[i].name as NSString).draw(at: NSPoint(x: 0, y: Self.kopf + CGFloat(i) * Self.zeile + 1), withAttributes: a)
        }
        if eintraege.count > Self.maxZeilen {
            ("und \(eintraege.count - gezeigt) weitere" as NSString).draw(at: NSPoint(x: 0, y: Self.kopf + CGFloat(gezeigt) * Self.zeile + 1), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Farbe.nt(0.35)])
        }
    }
}
