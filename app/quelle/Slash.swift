// "/"-Menü: öffnet sich bei "/" am Zeilenanfang oder nach einem Leerzeichen, filtert beim Weitertippen.
// Einhängen: Slash.pruefe(textView) in textDidChange. Tasten über einen lokalen NSEvent-Monitor.
import AppKit
import QuartzCore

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
    private(set) static var fahrt: Slashmenue?
    static var menue: NSView? { fahrt?.glas }
    private static var filter = ""        // neuer Filtertext: der beste Treffer oben ist wieder gewählt
    static var monitor: Any?
    static var mausMonitor: Any?
    static var selBeobachter: Any?
    static var verweis = false            // Menü zeigt Seiten für "[[" statt Blöcke

    static var offen: Bool { menue != nil }

    /// Nach jeder Textänderung: "/filter" links vom Cursor suchen, Menü öffnen, aktualisieren oder schließen.
    static func pruefe(_ tv: NSTextView) {
        let s = tv.string as NSString, c = tv.selectedRange().location
        if abgelehnt >= 0, abgelehnt >= s.length || ![0x2F, 0x5B].contains(s.character(at: abgelehnt)) { abgelehnt = -1 }   // gelöscht: ein neues "/" an derselben Stelle öffnet wieder
        // "[[" in derselben Zeile links vom Cursor, ohne "]" dazwischen: Seitenvorschläge
        let zeile = s.lineRange(for: NSRange(location: c, length: 0)).location
        // in Code bleibt "/" und "[[" reiner Text: Zaun, oder ungerade Zahl Backticks links in der Zeile
        let ticks = s.substring(with: NSRange(location: zeile, length: c - zeile)).utf16.filter { $0 == 0x60 }.count
        if (tv as? Textansicht)?.imCode(c) == true || ticks % 2 == 1 { schliesse(); return }
        let kl = s.range(of: "[[", options: .backwards, range: NSRange(location: zeile, length: c - zeile))
        let vf = kl.length > 0 ? s.substring(with: NSRange(location: NSMaxRange(kl), length: c - NSMaxRange(kl))) : ""
        if kl.length > 0, kl.location != abgelehnt, !vf.contains("]"), !vf.contains("|") {
            let f = Verweise.falte(vf)
            let t = Verweise.alle.filter { f.isEmpty || Verweise.falte($0).contains(f) }.prefix(8).map {
                Eintrag(name: Verweise.kurz($0), symbol: "doc.text", kuerzel: Verweise.ordnerVon($0), md: "[[\(Verweise.kurz($0))]]", zeile: false)
            }
            guard !t.isEmpty else { schliesse(); return }
            if start != kl.location || !verweis || vf != filter { wahl = 0; gewaehlt = false }
            filter = vf
            ansicht = tv; start = kl.location; treffer = Array(t); wahl = min(wahl, t.count - 1); verweis = true
            zeige(); return
        }
        verweis = false
        var i = c
        while i > 0, c - i < 24, !isSpace(s.character(at: i - 1)) { if s.character(at: i - 1) == 0x2F { break }; i -= 1 }
        guard i > 0, s.character(at: i - 1) == 0x2F, i - 1 != abgelehnt, i - 1 == 0 || isSpace(s.character(at: i - 2)) else { schliesse(); return }
        let f = s.substring(with: NSRange(location: i, length: c - i))
        let o: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let passt = alle.filter { f.isEmpty || $0.name.range(of: f, options: o) != nil || anzeige($0).range(of: f, options: o) != nil || $0.suche.range(of: f, options: o) != nil }
        let t = passt.filter { anzeige($0).range(of: f, options: o.union(.anchored)) != nil || $0.name.range(of: f, options: o.union(.anchored)) != nil } + passt.filter { anzeige($0).range(of: f, options: o.union(.anchored)) == nil && $0.name.range(of: f, options: o.union(.anchored)) == nil }   // Wortanfang zuerst: "/Ta" -> Tabelle vor Zitat
        guard !t.isEmpty else { schliesse(); return }
        if start != i - 1 || f != filter { wahl = 0; gewaehlt = false }
        filter = f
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
        fahrt?.schliesse(); fahrt = nil; start = -1; verweis = false; gewaehlt = false; filter = ""
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if let m = mausMonitor { NSEvent.removeMonitor(m); mausMonitor = nil }
        if let o = selBeobachter { NotificationCenter.default.removeObserver(o); selBeobachter = nil }
    }

    static func zeige(rollen: Bool = true) {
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
        let neu = fahrt == nil, m = fahrt ?? Slashmenue()
        fahrt = m
        m.setze(treffer, name: { verweis ? $0.name : anzeige($0) }, titel: verweis ? T("Seiten", "Pages") : T("Blöcke", "Blocks"), wahl: wahl)
        if neu { ankerX = nil; unten = nil }
        func lege() { let (r, u) = ort(tv, hoehe: Slashmenue.hoehe(treffer.count)); m.lege(r, unten: u, rollen: rollen) }
        lege()
        if neu { tv.addSubview(m.glas) }
        // Die Hervorhebung gestaltet den neuen Text erst danach; dann sitzen die Zeilen anders
        let stand = lauf
        DispatchQueue.main.async { if fahrt === m, stand == lauf { if neu { ankerX = nil; unten = nil }; lege() } }
    }
    private static var lauf = 0   // zählt zeige(): ein überholter Nachlauf legt nichts mehr

    // Seite und linke Kante bleiben, solange das Menü offen ist: es wandert beim Tippen nicht mit und klappt nicht um
    private static var ankerX: CGFloat?, unten: Bool?

    /// Platz unter der Cursorzeile, sonst darüber; nie unter die schwebende Werkzeugleiste. Reicht er nirgends, die größere Seite, gekürzt.
    private static func ort(_ tv: NSTextView, hoehe: CGFloat) -> (NSRect, Bool) {
        let marke = tv.subviews.first { $0 is NSTextInsertionIndicator }.map(\.frame).flatMap { $0.height > 0 ? $0 : nil }   // die gezeichnete Schreibmarke
        let p = marke ?? (tv as? Textansicht)?.rect(NSRange(location: start, length: 1)) ?? NSRect(x: tv.textContainerOrigin.x, y: tv.visibleRect.midY, width: 0, height: 18)
        let sicht = tv.visibleRect, breite = Slashmenue.breite
        let drunter = sicht.maxY - 8 - p.maxY - 6, drueber = p.minY - 6 - sicht.minY - 58
        let u = unten ?? (hoehe <= drunter || (hoehe > drueber && drunter >= drueber)), x = ankerX ?? p.minX
        unten = u; ankerX = x
        // Mehr Einträge als Platz: das Menü rollt, und die halbe Zeile am Rand zeigt, dass es weitergeht
        let raum = max(u ? drunter : drueber, 120), fest = Slashmenue.rand + Slashmenue.kopf, z = Slashmenue.zeile
        let h = hoehe <= raum ? hoehe : (((raum - fest) / z - 0.5).rounded(.down) + 0.5) * z + fest
        // tv ist flipped, das Menü wird über seinen Rahmen platziert
        return (NSRect(x: min(max(sicht.minX + 8, x), sicht.maxX - breite - 8), y: u ? p.maxY + 6 : p.minY - 6 - h, width: breite, height: h), u)
    }
}
