// Editierverhalten wie in Notion: Return/Tab/Backspace in Listen, Zitaten und Code. Alles normale Textänderungen (Undo).
import AppKit

extension Textansicht {
    private static let listeRe = try! NSRegularExpression(pattern: "^(\\s*)([-*+]|\\d+[.)]) (\\[[ xX]\\] )?")
    private static let zitatRe = try! NSRegularExpression(pattern: "^> ?")

    private struct Zeilenlage { var anfang: Int; var text: String; var col: Int }

    /// Zeile am Cursor, nur bei leerer Auswahl.
    private func lage() -> Zeilenlage? {
        let a = selectedRange(), s = string as NSString
        guard a.length == 0, a.location <= s.length else { return nil }
        var z = s.lineRange(for: NSRange(location: a.location, length: 0))
        while z.length > 0, [10, 13].contains(s.character(at: NSMaxRange(z) - 1)) { z.length -= 1 }
        return Zeilenlage(anfang: z.location, text: s.substring(with: z), col: a.location - z.location)
    }

    func imCode(_ ort: Int) -> Bool {
        let len = (string as NSString).length
        return gestaltung.codebloecke.contains { $0.location <= ort && (ort < NSMaxRange($0) || (NSMaxRange($0) == len && ort == len && !string.hasSuffix("\n"))) }
    }

    private struct Liste { var einzug: Int; var marker: String; var aufgabe: Bool; var laenge: Int; var rest: String }
    private func liste(_ t: String) -> Liste? {
        let ns = t as NSString
        guard let m = Self.listeRe.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Liste(einzug: m.range(at: 1).length, marker: ns.substring(with: m.range(at: 2)), aufgabe: m.range(at: 3).length > 0, laenge: m.range.length, rest: ns.substring(from: m.range.length))
    }
    private func schritt(_ l: Liste) -> Int { l.marker.first!.isNumber ? 3 : 2 }

    /// Ersetzt `r` durch `t` (eine Änderung, ein Undo) und setzt den Cursor.
    private func tausche(_ r: NSRange, _ t: String, cursor: Int) {
        guard shouldChangeText(in: r, replacementString: t) else { return }
        replaceCharacters(in: r, with: t); didChangeText()
        setSelectedRange(NSRange(location: cursor, length: 0))
    }

    private func rueckeAus(_ z: Zeilenlage, _ l: Liste) {
        let n = min(schritt(l), l.einzug)
        tausche(NSRange(location: z.anfang, length: n), "", cursor: max(z.anfang, selectedRange().location - n))
    }

    /// ⌘Return: Aufgabe in der Cursorzeile abhaken bzw. wieder öffnen.
    @objc func aufgabeUmschalten(_ sender: Any?) {
        guard let z = lage(), let l = liste(z.text), l.aufgabe else { NSSound.beep(); return }
        let ort = z.anfang + l.einzug + l.marker.utf16.count + 2, a = selectedRange()   // Zeichen in "[ ]"
        let zu = (string as NSString).substring(with: NSRange(location: ort, length: 1)) == " "
        tausche(NSRange(location: ort, length: 1), zu ? "x" : " ", cursor: a.location)
        poppe(ort - 1)
    }

    /// Gehört die Zeile zu einer Hinweis-Box? (Zitatzeilen darüber bis zur Kopfzeile "> [!typ]")
    private func imHinweis(_ anfang: Int) -> Bool {
        let s = string as NSString
        var a = anfang
        while true {
            let z = s.lineRange(for: NSRange(location: a, length: 0)), t = s.substring(with: z)
            guard t.hasPrefix(">") else { return false }
            if Hinweise.kopf.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil { return true }
            if z.location == 0 { return false }
            a = z.location - 1
        }
    }

    /// `"` + Leertaste am Zeilenanfang macht ein Zitat (wie in Notion).
    override func insertText(_ text: Any, replacementRange: NSRange) {
        if ohneSeite?((text as? String) ?? (text as? NSAttributedString)?.string ?? "") == true {
            if hasMarkedText() { inputContext?.discardMarkedText(); string = ""; unmarkText() }   // Totzeichen (´ + e) war schon halb im Text
            return
        }
        if (text as? String) == " ", replacementRange.location == NSNotFound, let z = lage(), z.col == 1, z.text.hasPrefix("\""), !imCode(z.anfang) {
            tausche(NSRange(location: z.anfang, length: 1), "> ", cursor: z.anfang + 2); return
        }
        super.insertText(text, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        let e = NSApp.currentEvent
        zeilenende(weich: e?.type == .keyDown && e!.modifierFlags.contains(.shift), sender)
    }

    /// Return (weich = ⇧Return). Zitat wie in Notion: Return am Ende verlässt es, ⇧Return bleibt drin.
    func zeilenende(weich: Bool, _ sender: Any? = nil) {
        guard let z = lage() else { super.insertNewline(sender); return }
        let c = selectedRange().location
        if imCode(c) {
            let ein = String(z.text.prefix { $0 == " " || $0 == "\t" })
            tausche(NSRange(location: c, length: 0), "\n" + ein, cursor: c + 1 + ein.count); return
        }
        if let l = liste(z.text), z.col >= l.laenge {
            if l.rest.isEmpty {
                if l.einzug > 0 { rueckeAus(z, l) } else { tausche(NSRange(location: z.anfang, length: (z.text as NSString).length), "", cursor: z.anfang) }
                return
            }
            var m = l.marker
            if let n = Int(m.dropLast()) { m = "\(n + 1)\(m.last!)" }
            let neu = "\n" + String(repeating: " ", count: l.einzug) + m + " " + (l.aufgabe ? "[ ] " : "")
            tausche(NSRange(location: c, length: 0), neu, cursor: c + (neu as NSString).length); return
        }
        if let m = Self.zitatRe.firstMatch(in: z.text, range: NSRange(location: 0, length: (z.text as NSString).length)), z.col >= m.range.length {
            let hinweis = imHinweis(z.anfang)
            if (z.text as NSString).length == m.range.length {   // leere Zitatzeile: raus, Leerzeile trennt vom Zitat
                tausche(NSRange(location: z.anfang, length: m.range.length), hinweis ? "" : "\n", cursor: z.anfang + (hinweis ? 0 : 1)); return
            }
            if weich || hinweis || z.col < (z.text as NSString).length { tausche(NSRange(location: c, length: 0), "\n> ", cursor: c + 3); return }
            tausche(NSRange(location: c, length: 0), "\n\n", cursor: c + 2); return
        }
        super.insertNewline(sender)
    }

    override func insertTab(_ sender: Any?) {
        guard let z = lage() else { super.insertTab(sender); return }
        if imCode(selectedRange().location) { tausche(selectedRange(), "    ", cursor: selectedRange().location + 4); return }
        guard let l = liste(z.text) else { super.insertTab(sender); return }
        let n = schritt(l)
        tausche(NSRange(location: z.anfang, length: 0), String(repeating: " ", count: n), cursor: selectedRange().location + n)
    }

    override func insertBacktab(_ sender: Any?) {
        guard let z = lage() else { super.insertBacktab(sender); return }
        if imCode(selectedRange().location) {
            let n = min(4, z.text.prefix { $0 == " " }.count)
            if n > 0 { tausche(NSRange(location: z.anfang, length: n), "", cursor: max(z.anfang, selectedRange().location - n)) }
            return
        }
        if let l = liste(z.text), l.einzug > 0 { rueckeAus(z, l) } else { super.insertBacktab(sender) }
    }

    /// Backspace direkt hinter dem Marker: erst ausrücken, auf Ebene 0 den Marker entfernen (Text bleibt). false = normal löschen.
    func listeRueckwaerts() -> Bool {
        guard let z = lage(), !imCode(selectedRange().location) else { return false }
        if let m = Self.zitatRe.firstMatch(in: z.text, range: NSRange(location: 0, length: (z.text as NSString).length)), m.range.length > 0, z.col == m.range.length, !imHinweis(z.anfang) {
            // Zitat wird Text; Zeile darüber noch im Zitat: Leerzeile, sonst zöge Markdown den Text ins Zitat
            let davor = z.anfang > 0 && (string as NSString).substring(with: (string as NSString).lineRange(for: NSRange(location: z.anfang - 1, length: 0))).hasPrefix(">")
            tausche(NSRange(location: z.anfang, length: m.range.length), davor ? "\n" : "", cursor: z.anfang + (davor ? 1 : 0)); return true
        }
        guard let l = liste(z.text), z.col == l.laenge else { return false }
        if l.einzug > 0 { rueckeAus(z, l) } else { tausche(NSRange(location: z.anfang, length: l.laenge), "", cursor: z.anfang) }
        return true
    }
}
