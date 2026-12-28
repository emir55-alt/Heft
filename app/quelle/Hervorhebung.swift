// Markdown-Hervorhebung: nur Attribute, der Text selbst wird nie angefasst.
// Tippen und Zeilenwechsel gestalten nur die betroffenen Zeilen (`anwendenTeil`, `anwendenAuswahl`), sonst den ganzen Text.
import AppKit

struct Gestaltung {
    var kaestchen: [NSRange] = []     // "[ ]" / "[x]"
    var zitate: [NSRange] = []        // Zeilen mit ">"
    var codebloecke: [NSRange] = []   // ganze Code-Zäune, Hintergrund malt die Textansicht
    var bildreihen: [BildReihe] = []  // Bildzeilen, direkt untereinander = eine Reihe
    var punkte: [NSRange] = []        // versteckte Listenzeichen, die als "•" gezeichnet werden
    var tabellen: [NSRange] = []      // Blöcke aus Zeilen mit "|", Raster liegt darüber (Tabelle.swift)
    var hinweise: [Callout] = []      // Callouts und Ausklapp-Blöcke (Bloecke.swift)
    var linien: [NSRange] = []        // Trennlinien "---", als dünne Linie gezeichnet
    var kopfEnde = 0                  // Ende des Kopfes (0 = keiner)
    var bis = Int.max                 // so weit ist gestaltet (.max = alles), den Rest holt `Hervorhebung.weiter` nach
}

enum Hervorhebung {
    static let breite: CGFloat = 16
    static var teilErfolge = 0   // nur für den Tempo-Test
    static var basis: NSFont { .systemFont(ofSize: breite) }
    static func mono(_ g: CGFloat) -> NSFont { .monospacedSystemFont(ofSize: g, weight: .regular) }

    static func absatz(_ ein: CGFloat = 0, erste: CGFloat = 0, vor: CGFloat = 0, nach: CGFloat = 6, zeile: CGFloat = 6) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = zeile; p.paragraphSpacing = nach; p.paragraphSpacingBefore = vor
        p.headIndent = ein; p.firstLineHeadIndent = erste
        return p
    }

    static var grund: [NSAttributedString.Key: Any] { [.font: basis, .foregroundColor: Farbe.schrift, .paragraphStyle: absatz()] }

    static func fett(_ f: NSFont) -> NSFont { NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
    static func kursiv(_ f: NSFont) -> NSFont { NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }

    private static let kopf = try! NSRegularExpression(pattern: "^(#{1,3})( |$)")
    private static let aufgabe = try! NSRegularExpression(pattern: "^(\\s*)([-*+]) (\\[[ xX]\\])( |$)")
    private static let liste = try! NSRegularExpression(pattern: "^(\\s*)([-*+]|\\d+[.)]) ")
    private static let fett2 = try! NSRegularExpression(pattern: "\\*\\*[^*\\n]+\\*\\*")
    private static let kursiv1 = try! NSRegularExpression(pattern: "(?<![*\\w])\\*[^*\\n]+\\*(?![*\\w])")
    private static let code1 = try! NSRegularExpression(pattern: "`[^`\\n]+`")
    private static let mathe = try! NSRegularExpression(pattern: "\\$\\$[^$\\n]+\\$\\$|\\$[^\\s$]([^$\\n]*[^\\s$])?\\$(?!\\d)")   // "5 $ und 3 $" bleibt Text: nach $ kein Leerzeichen
    private static let durch = try! NSRegularExpression(pattern: "~~[^~\\n]+~~")

    static let versteckt: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 0.01), .foregroundColor: NSColor.clear]
    private static let verweis = try! NSRegularExpression(pattern: "\\[\\[([^\\[\\]\\n]+)\\]\\]")
    private static let link = try! NSRegularExpression(pattern: "(?<!!)\\[([^\\]\\n]+)\\]\\(([^)\\n]+)\\)")

    private static func istBild(_ s: NSString, _ ort: Int) -> Bool {
        guard ort < s.length else { return false }
        var z = s.lineRange(for: NSRange(location: ort, length: 0))
        while z.length > 0, [10, 13].contains(s.character(at: NSMaxRange(z) - 1)) { z.length -= 1 }
        return Bilder.element(s.substring(with: z), voll: z, zeile: z, aktiv: false) != nil
    }

    /// Gestaltet nur Attribute. Markdown-Zeichen sind unsichtbar (winzige durchsichtige Schrift), außer im Absatz der Auswahl.
    /// `zuerst`: nur etwa so viele Zeichen, `Gestaltung.bis` sagt, wie weit es kam.
    @discardableResult
    static func anwenden(_ ts: NSTextStorage, auswahl: NSRange = NSRange(location: 0, length: 0), zuerst: Int? = nil) -> Gestaltung {
        var g = Gestaltung()
        let s = ts.string as NSString
        ts.beginEditing()
        ts.setAttributes(grund, range: NSRange(location: 0, length: s.length))
        var pos = 0
        let para = s.paragraphRange(for: NSRange(location: min(auswahl.location, s.length), length: 0))
        if let kb = Kopf.bereich(s) {
            pos = NSMaxRange(kb)
            if auswahl.location < pos {
                ts.addAttributes([.font: mono(13), .foregroundColor: Farbe.leise], range: kb)
            } else {
                let p = NSMutableParagraphStyle(); p.minimumLineHeight = 0.01; p.maximumLineHeight = 0.01; p.lineSpacing = 0; p.paragraphSpacing = 0
                ts.addAttributes(versteckt.merging([.paragraphStyle: p]) { a, _ in a }, range: kb)
            }
        }
        g.kopfEnde = pos
        if let zuerst, pos + zuerst < s.length {
            g.bis = lauf(ts, s, &g, von: pos, auswahl: auswahl, para: para, mindestens: pos + zuerst, stopp: { s.character(at: $0) != 0x3E }, jeZeile: false)
            if g.bis >= s.length { g.bis = .max }
        } else { lauf(ts, s, &g, von: pos, auswahl: auswahl, para: para, mindestens: s.length, stopp: nil, jeZeile: false) }
        ts.endEditing()
        return g
    }

    /// Gestaltet hinter `g.bis` weiter, mindestens bis `ziel` oder bis `frist` (Sekunden) um ist. Nie mitten in Code, Zitat, Tabelle oder Bildreihe aufhören.
    static func weiter(_ ts: NSTextStorage, _ g: inout Gestaltung, auswahl: NSRange, ziel: Int, frist: Double) {
        let s = ts.string as NSString, schluss = CACurrentMediaTime() + frist
        let para = s.paragraphRange(for: NSRange(location: min(auswahl.location, s.length), length: 0))
        ts.beginEditing()
        while g.bis < min(ziel, s.length), CACurrentMediaTime() < schluss {
            var n = Gestaltung()
            let e = lauf(ts, s, &n, von: g.bis, auswahl: auswahl, para: para, mindestens: min(s.length, g.bis + 1000), stopp: { s.character(at: $0) != 0x3E }, jeZeile: false)
            g.kaestchen += n.kaestchen; g.zitate += n.zitate; g.codebloecke += n.codebloecke; g.bildreihen += n.bildreihen
            g.punkte += n.punkte; g.tabellen += n.tabellen; g.hinweise += n.hinweise; g.linien += n.linien
            g.bis = e
        }
        if g.bis >= s.length { g.bis = .max }
        ts.endEditing()
    }

    /// Nach einer Textänderung nur den betroffenen Block neu gestalten. `aend` = geänderter Bereich im neuen Text, `delta` = Längenänderung.
    /// nil = nicht sicher genug, der Aufrufer gestaltet alles neu. Cursor ohne Auswahl, Kopf und alter/neuer aktiver Absatz müssen im Block liegen.
    static func anwendenTeil(_ ts: NSTextStorage, alt: Gestaltung, altPara: NSRange, auswahl: NSRange, aend: NSRange, delta: Int) -> (Gestaltung, NSRange)? {
        let s = ts.string as NSString
        guard auswahl.length == 0, aend.location >= 0, NSMaxRange(aend) <= s.length else { return nil }
        guard aend.location > max(alt.kopfEnde, Kopf.bereich(s).map(NSMaxRange) ?? 0) else { return nil }
        let para = s.paragraphRange(for: NSRange(location: min(auswahl.location, s.length), length: 0))
        ts.beginEditing()
        let (r, von, ende) = block(ts, s, alt: alt, aend: aend, delta: delta, auswahl: auswahl, para: para)
        // alter aktiver Absatz (in neuen Koordinaten) und neuer müssen im neu gestalteten Block liegen, sonst bleiben Reste
        let editAltEnde = NSMaxRange(aend) - delta
        let altOk: Bool
        if NSMaxRange(altPara) <= aend.location { altOk = altPara.location >= von && NSMaxRange(altPara) <= ende }
        else if altPara.location >= editAltEnde { altOk = altPara.location + delta >= von && NSMaxRange(altPara) + delta <= ende }
        else { altOk = true }
        ts.endEditing()
        guard altOk && para.location >= von && NSMaxRange(para) <= ende && ende <= r.bis else { return nil }
        teilErfolge += 1
        return (r, para)
    }

    /// Textbreite geändert: nur der reservierte Platz über den Bildern hängt daran, alles andere bricht TextKit selbst um.
    static func bildplatz(_ ts: NSTextStorage, _ g: Gestaltung) {
        ts.beginEditing()
        for r in g.bildreihen {
            guard let e = r.elemente.first, NSMaxRange(e.voll) <= ts.length,
                  let p = (ts.attribute(.paragraphStyle, at: e.voll.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { continue }
            let platz = Bilder.mass(r).reserviert
            if p.paragraphSpacingBefore != platz { p.paragraphSpacingBefore = platz; ts.addAttribute(.paragraphStyle, value: p, range: e.voll) }
        }
        ts.endEditing()
    }

    /// Nur Cursor oder Auswahl gewandert: die vorher und die jetzt aktiven Zeilen neu gestalten. nil = der Kopf ist betroffen, alles neu.
    static func anwendenAuswahl(_ ts: NSTextStorage, alt: Gestaltung, altAktiv: NSRange, auswahl: NSRange) -> Gestaltung? {
        let s = ts.string as NSString
        let kopfEnde = max(alt.kopfEnde, Kopf.bereich(s).map(NSMaxRange) ?? 0)
        let neu = s.paragraphRange(for: auswahl)
        guard altAktiv.location >= kopfEnde, neu.location >= kopfEnde, NSMaxRange(altAktiv) <= s.length else { return nil }
        let para = s.paragraphRange(for: NSRange(location: auswahl.location, length: 0))
        var g = alt
        guard max(NSMaxRange(altAktiv), NSMaxRange(neu)) <= alt.bis else { return nil }
        ts.beginEditing(); defer { ts.endEditing() }
        for r in [altAktiv, neu] {
            let (b, _, ende) = block(ts, s, alt: g, aend: r, delta: 0, auswahl: auswahl, para: para)
            guard ende <= b.bis else { return nil }
            g = b
        }
        return g
    }

    /// Gestaltet den Block um `aend` neu (innerhalb von beginEditing) und setzt seine Listen in `alt` ein. Gibt auch Anfang und Ende des Blocks zurück.
    private static func block(_ ts: NSTextStorage, _ s: NSString, alt: Gestaltung, aend: NSRange, delta: Int, auswahl: NSRange, para: NSRange) -> (Gestaltung, Int, Int) {
        func imZaun(_ p: Int) -> Bool { alt.codebloecke.contains { $0.location < p && p < NSMaxRange($0) } }
        var von = s.lineRange(for: NSRange(location: aend.location, length: 0)).location
        if let c = alt.codebloecke.first(where: { $0.location < von && von < NSMaxRange($0) }) { von = c.location }
        while von > 0, istBild(s, von - 1) || s.character(at: s.lineRange(for: NSRange(location: von - 1, length: 0)).location) == 0x7C { von = s.lineRange(for: NSRange(location: von - 1, length: 0)).location }
        var ende0 = NSMaxRange(aend) >= s.length ? s.length : NSMaxRange(s.lineRange(for: NSRange(location: NSMaxRange(aend), length: 0)))
        Bloecke.zitatGruppe(s, &von, &ende0)
        var g = Gestaltung()
        let ende = lauf(ts, s, &g, von: von, auswahl: auswahl, para: para, mindestens: ende0, stopp: { !imZaun($0 - delta) }, jeZeile: true)
        let altEnde = ende - delta
        func mische(_ a: [NSRange], _ n: [NSRange]) -> [NSRange] {
            a.filter { NSMaxRange($0) <= von } + n + a.filter { $0.location >= altEnde }.map { NSRange(location: $0.location + delta, length: $0.length) }
        }
        func schieb(_ e: BildElement) -> BildElement {
            var e = e; e.voll.location += delta; e.zeile.location += delta; e.alt.location += delta; return e
        }
        var r = Gestaltung()
        r.kaestchen = mische(alt.kaestchen, g.kaestchen); r.zitate = mische(alt.zitate, g.zitate)
        r.codebloecke = mische(alt.codebloecke, g.codebloecke); r.punkte = mische(alt.punkte, g.punkte)
        r.bildreihen = alt.bildreihen.filter { NSMaxRange($0.elemente.last!.voll) <= von } + g.bildreihen
            + alt.bildreihen.filter { $0.elemente.first!.voll.location >= altEnde }.map { BildReihe(elemente: $0.elemente.map(schieb)) }
        r.tabellen = mische(alt.tabellen, g.tabellen); r.linien = mische(alt.linien, g.linien)
        r.hinweise = alt.hinweise.filter { NSMaxRange($0.ganz) <= von } + g.hinweise + alt.hinweise.filter { $0.ganz.location >= altEnde }.map { $0.verschoben(delta) }
        r.kopfEnde = alt.kopfEnde
        r.bis = alt.bis == .max ? .max : alt.bis + delta
        return (r, von, ende)
    }

    /// Die Zeilenschleife. Läuft ab `von` mindestens bis `mindestens`, danach bis `stopp` ja sagt (nil = bis zum Ende). Gibt das Ende zurück.
    @discardableResult
    private static func lauf(_ ts: NSTextStorage, _ s: NSString, _ g: inout Gestaltung, von: Int, auswahl: NSRange, para: NSRange, mindestens: Int, stopp: ((Int) -> Bool)?, jeZeile: Bool) -> Int {
        var pos = von, zaun = false, zaunStart = 0
        let codeAbsatz = absatz(12, erste: 12, nach: 0, zeile: 2); codeAbsatz.tailIndent = -12
        let auswahlEnde = NSMaxRange(auswahl)
        var letzteBild = false, letzteTab = false
        var sprache: Syntax.Sprache?
        var imZitat = false, co = -1, coKopf = NSRange(location: 0, length: 0), coLetzte = (voll: NSRange(location: 0, length: 0), kopf: true, sichtbar: true)
        func endeGruppe() {
            if co >= 0 {
                let h = g.hinweise[co]
                ts.addAttribute(.paragraphStyle, value: Hinweise.stil(kopf: coLetzte.kopf, toggle: h.toggle, ende: true), range: coLetzte.sichtbar ? coLetzte.voll : coKopf)
            }
            imZitat = false; co = -1
        }
        while pos < s.length {
            if pos >= mindestens, !zaun, !(letzteBild && istBild(s, pos)), s.character(at: pos) != 0x7C, stopp?(pos) ?? true { break }
            letzteBild = false; letzteTab = false
            let voll = s.lineRange(for: NSRange(location: pos, length: 0))
            pos = NSMaxRange(voll)
            var zeile = voll
            while zeile.length > 0, [10, 13].contains(s.character(at: NSMaxRange(zeile) - 1)) { zeile.length -= 1 }
            let t = s.substring(with: zeile)
            if imZitat && !t.hasPrefix(">") { endeGruppe() }
            if jeZeile { ts.setAttributes(grund, range: voll) }
            let r0 = NSRange(location: 0, length: (t as NSString).length)
            let aktiv = NSLocationInRange(voll.location, para) || voll.location == para.location || (auswahl.length > 0 && voll.location < auswahlEnde && NSMaxRange(voll) > auswahl.location)
            func hide(_ r: NSRange) { if !aktiv && r.length > 0 { ts.addAttributes(versteckt, range: r) } }
            func ab(_ r: NSRange) -> NSRange { NSRange(location: zeile.location + r.location, length: r.length) }

            if t.hasPrefix("```") {
                zaun.toggle()
                if zaun {
                    zaunStart = voll.location
                    let angabe = t.dropFirst(3).split(whereSeparator: { $0 == " " || $0 == "`" }).first.map(String.init) ?? ""
                    if angabe.isEmpty {   // ohne Sprache: raten, nur zum Einfärben
                        let ende = s.range(of: "\n```", range: NSRange(location: pos, length: s.length - pos))
                        let inhalt = s.substring(with: NSRange(location: pos, length: (ende.location == NSNotFound ? s.length : ende.location) - pos))
                        sprache = Syntax.erkenne(inhalt).flatMap(Syntax.sprache)
                    } else { sprache = Syntax.sprache(angabe) }
                } else { g.codebloecke.append(NSRange(location: zaunStart, length: NSMaxRange(voll) - zaunStart)) }
                ts.addAttributes([.font: mono(14), .foregroundColor: Farbe.leise, .paragraphStyle: codeAbsatz], range: voll)
                if !aktiv {
                    let p = NSMutableParagraphStyle(); p.minimumLineHeight = 0.01; p.maximumLineHeight = 0.01; p.lineSpacing = 0; p.paragraphSpacing = 0
                    ts.addAttributes(versteckt.merging([.paragraphStyle: p]) { a, _ in a }, range: voll)
                }
                continue
            }
            if zaun {
                ts.addAttributes([.font: mono(14), .foregroundColor: Farbe.nt(sprache == nil ? 0.7 : 0.9), .paragraphStyle: codeAbsatz], range: voll)
                if let sp = sprache { Syntax.faerbe(ts, t, zeile.location, sp) }
                continue
            }

            if let b = Bilder.element(t, voll: voll, zeile: zeile, aktiv: aktiv) {
                letzteBild = true
                if let l = g.bildreihen.last?.elemente.last, NSMaxRange(l.voll) == voll.location { g.bildreihen[g.bildreihen.count - 1].elemente.append(b) } else { g.bildreihen.append(BildReihe(elemente: [b])) }
                continue
            }
            if Hinweise.istLinie(t) {
                let p = absatz(nach: 0, zeile: 0); p.minimumLineHeight = 22; p.maximumLineHeight = 22
                ts.addAttributes([.paragraphStyle: p, .foregroundColor: Farbe.leise], range: voll)
                hide(zeile); g.linien.append(zeile)
                continue
            }
            if let m = kopf.firstMatch(in: t, range: r0) {
                let (gr, wg): (CGFloat, NSFont.Weight) = [1: (30, .bold), 2: (23, .semibold), 3: (18, .semibold)][m.range(at: 1).length]!
                ts.addAttributes([.font: NSFont.systemFont(ofSize: gr, weight: wg), .foregroundColor: Farbe.nt(), .paragraphStyle: absatz(vor: m.range(at: 1).length == 1 ? 8 : 14, nach: 4, zeile: 2)], range: voll)
                ts.addAttribute(.foregroundColor, value: Farbe.leise, range: ab(m.range(at: 1)))
                hide(ab(m.range(at: 0)))
            } else if let m = aufgabe.firstMatch(in: t, range: r0) {
                let kasten = ab(m.range(at: 3))
                let erledigt = (t as NSString).substring(with: m.range(at: 3)).lowercased().contains("x")
                ts.addAttributes([.paragraphStyle: absatz(34, erste: 0, nach: 2)], range: voll)
                ts.addAttributes([.foregroundColor: Farbe.leise], range: ab(m.range(at: 2)))
                ts.addAttributes([.foregroundColor: NSColor.clear, .font: mono(14)], range: kasten)
                if erledigt {
                    let rest = NSRange(location: NSMaxRange(kasten), length: max(0, NSMaxRange(zeile) - NSMaxRange(kasten)))
                    ts.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: Farbe.leise], range: rest)
                }
                hide(ab(NSRange(location: m.range(at: 2).location, length: m.range(at: 3).location - m.range(at: 2).location)))
                g.kaestchen.append(kasten)
            } else if let m = liste.firstMatch(in: t, range: r0) {
                let ein = CGFloat(22 + 12 * (m.range(at: 1).length / 2))
                let punkt = !(t as NSString).substring(with: m.range(at: 2)).first!.isNumber
                ts.addAttribute(.paragraphStyle, value: absatz(ein, erste: punkt && !aktiv ? ein : CGFloat(12 * (m.range(at: 1).length / 2)), nach: 2), range: voll)
                ts.addAttribute(.foregroundColor, value: Farbe.leise, range: ab(m.range(at: 2)))
                if punkt && !aktiv { hide(ab(NSRange(location: m.range(at: 2).location, length: m.range(at: 2).length + 1))); g.punkte.append(ab(m.range(at: 2))) }
            } else if t.hasPrefix(">"), let m = imZitat ? nil : Hinweise.kopf.firstMatch(in: t, range: r0) {
                let ns = t as NSString
                let zeichen = m.range(at: 2), toggle = zeichen.length > 0
                let titel = ns.length > m.range.length
                g.hinweise.append(Callout(kopf: zeile, ganz: zeile, typ: ns.substring(with: m.range(at: 1)).lowercased(), toggle: toggle, offen: !toggle || ns.substring(with: zeichen) == "+", zeichen: toggle ? ab(zeichen) : NSRange(location: zeile.location, length: 0)))
                co = g.hinweise.count - 1; coKopf = voll; coLetzte = (voll, true, true); imZitat = true
                ts.addAttributes([.font: fett(basis), .foregroundColor: Farbe.nt(), .paragraphStyle: Hinweise.stil(kopf: true, toggle: toggle)], range: voll)
                ts.addAttribute(.foregroundColor, value: Farbe.leise, range: ab(NSRange(location: 0, length: m.range.length)))
                hide(titel ? ab(m.range) : NSRange(location: zeile.location, length: t.hasPrefix("> ") ? 2 : 1))
                inline(ts, t, zeile.location, aktiv ? nil : versteckt)
                continue
            } else if t.hasPrefix(">"), co >= 0 {
                imZitat = true
                var h = g.hinweise[co]; h.ganz.length = NSMaxRange(zeile) - h.ganz.location; g.hinweise[co] = h
                let o = aktiv ? 1 : Hinweise.offenheit(h.kopf.location, offen: h.offen)
                ts.addAttributes([.foregroundColor: Farbe.nt(0.88), .paragraphStyle: Hinweise.stil(kopf: false, toggle: h.toggle, hoehe: o < 1 ? max(0.01, 19 * o) : nil)], range: voll)
                ts.addAttribute(.foregroundColor, value: Farbe.leise, range: NSRange(location: zeile.location, length: 1))
                hide(NSRange(location: zeile.location, length: t.hasPrefix("> ") ? 2 : 1))
                coLetzte = (voll, false, o >= 1)
                if o <= 0 { ts.addAttributes(versteckt, range: voll); continue }
                if o < 1 { ts.addAttribute(.foregroundColor, value: Farbe.nt(0.88 * o), range: voll); continue }
            } else if t.hasPrefix(">") {
                imZitat = true
                ts.addAttributes([.foregroundColor: Farbe.nt(0.6), .paragraphStyle: absatz(16, erste: 16, nach: 0)], range: voll)
                ts.addAttribute(.foregroundColor, value: Farbe.leise, range: NSRange(location: zeile.location, length: 1))
                hide(NSRange(location: zeile.location, length: t.hasPrefix("> ") ? 2 : 1))
                g.zitate.append(zeile)
            } else if t.hasPrefix("|") {
                letzteTab = true
                if let l = g.tabellen.last, NSMaxRange(l) == voll.location { g.tabellen[g.tabellen.count - 1].length += voll.length } else { g.tabellen.append(voll) }
                continue
            }
            inline(ts, t, zeile.location, aktiv ? nil : versteckt)
        }
        endeGruppe()
        if zaun { g.codebloecke.append(NSRange(location: zaunStart, length: s.length - zaunStart)) }
        for r in g.bildreihen {
            let platz = Bilder.mass(r).reserviert
            for (i, e) in r.elemente.enumerated() {
                let p = NSMutableParagraphStyle()
                if e.aktiv { p.paragraphSpacing = 2 } else { p.minimumLineHeight = 0.01; p.maximumLineHeight = 0.01; p.lineSpacing = 0; p.paragraphSpacing = 0 }
                p.paragraphSpacingBefore = i == 0 ? platz : 0
                ts.addAttribute(.paragraphStyle, value: p, range: e.voll)
                ts.addAttributes(e.aktiv ? [.font: mono(13), .foregroundColor: Farbe.leise] : versteckt, range: e.voll)
            }
        }
        for b in g.tabellen {
            let platz = Tab.reserviert(Tab.anzeigezeilen(s, b))
            var z = b.location
            while z < NSMaxRange(b) {
                let l = s.lineRange(for: NSRange(location: z, length: 0))
                let p = NSMutableParagraphStyle(); p.minimumLineHeight = 0.01; p.maximumLineHeight = 0.01; p.lineSpacing = 0; p.paragraphSpacing = 0
                p.paragraphSpacingBefore = z == b.location ? platz : 0
                ts.addAttribute(.paragraphStyle, value: p, range: l); ts.addAttributes(versteckt, range: l)
                z = NSMaxRange(l)
            }
        }
        return pos
    }

    private static func inline(_ ts: NSTextStorage, _ t: String, _ off: Int, _ weg: [NSAttributedString.Key: Any]?) {
        let r = NSRange(location: 0, length: (t as NSString).length)
        func je(_ re: NSRegularExpression, _ f: (NSRange) -> Void) { re.matches(in: t, range: r).forEach { f(NSRange(location: off + $0.range.location, length: $0.range.length)) } }
        func schrift(_ a: NSRange, _ f: (NSFont) -> NSFont) {
            ts.enumerateAttribute(.font, in: a) { v, rr, _ in ts.addAttribute(.font, value: f(v as? NSFont ?? basis), range: rr) }
        }
        func raender(_ a: NSRange, _ n: Int) { if let weg { ts.addAttributes(weg, range: NSRange(location: a.location, length: n)); ts.addAttributes(weg, range: NSRange(location: NSMaxRange(a) - n, length: n)) } }
        je(fett2) { schrift($0, fett) }
        je(kursiv1) { schrift($0, kursiv) }
        je(durch) { ts.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: $0) }
        je(code1) { ts.addAttributes([.font: mono(14), .backgroundColor: Farbe.nt(0.08)], range: $0) }
        je(mathe) { ts.addAttributes([.font: NSFont(descriptor: NSFont.systemFont(ofSize: 16).fontDescriptor.withDesign(.serif) ?? NSFont.systemFont(ofSize: 16).fontDescriptor, size: 16) ?? NSFont.systemFont(ofSize: 16), .foregroundColor: Farbe.nt(0.55)], range: $0) }   // shortcut: nur einzeilige Formeln, mehrzeilige $$-Blöcke bleiben normaler Text
        link.matches(in: t, range: r).forEach { m in
            let g = NSRange(location: off + m.range(at: 1).location, length: m.range(at: 1).length)
            ts.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue], range: g)
            guard let weg else { return }
            ts.addAttributes(weg, range: NSRange(location: off + m.range.location, length: 1))
            ts.addAttributes(weg, range: NSRange(location: NSMaxRange(g), length: off + NSMaxRange(m.range) - NSMaxRange(g)))
        }
        let codes = code1.matches(in: t, range: r).map(\.range)
        let ns = t as NSString
        verweis.matches(in: t, range: r).forEach { m in
            guard !codes.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) else { return }
            let inner = m.range(at: 1)
            let bar = ns.range(of: "|", range: inner)
            var anzeige = inner, ziel = ns.substring(with: inner)
            if bar.length > 0 {
                ziel = ns.substring(with: NSRange(location: inner.location, length: bar.location - inner.location))
                let a = NSRange(location: NSMaxRange(bar), length: NSMaxRange(inner) - NSMaxRange(bar))
                if ns.substring(with: a).trimmingCharacters(in: .whitespaces).isEmpty == false { anzeige = a }
            }
            ziel = ziel.trimmingCharacters(in: .whitespaces)
            guard !ziel.isEmpty else { return }
            let da = Verweise.loese(ziel) != nil
            let a = NSRange(location: off + anzeige.location, length: anzeige.length)
            ts.addAttributes([Verweise.schluessel: ziel, .underlineStyle: NSUnderlineStyle.single.rawValue | (da ? 0 : NSUnderlineStyle.patternDash.rawValue), .foregroundColor: da ? Farbe.nt() : Farbe.leise,
                              .underlineColor: da ? Farbe.nt(0.6) : Farbe.leise], range: a)
            guard let weg else { return }
            ts.addAttributes(weg, range: NSRange(location: off + m.range.location, length: a.location - off - m.range.location))
            ts.addAttributes(weg, range: NSRange(location: NSMaxRange(a), length: off + NSMaxRange(m.range) - NSMaxRange(a)))
        }
        // Rand-Zeichen zuletzt, damit die Schrift der Auszeichnung sie nicht überschreibt
        je(fett2) { raender($0, 2) }
        je(kursiv1) { raender($0, 1) }
        je(durch) { raender($0, 2) }
        je(code1) { raender($0, 1) }
    }
}
