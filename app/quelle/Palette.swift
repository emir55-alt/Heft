// Befehlspalette (⌘⇧P): alle Menüpunkte und Slash-Blöcke, unscharf gesucht. Nutzt das Overlay der Suche (Suche.palette).
import AppKit

enum Palette {
    /// Kürzel wie im Menü: ⌘⇧P.
    static func kuerzel(_ i: NSMenuItem) -> String {
        let k = i.keyEquivalent
        guard !k.isEmpty else { return "" }
        var m = i.keyEquivalentModifierMask
        if k != k.lowercased() { m.insert(.shift) }
        let pfeile: [UInt32: String] = [UInt32(NSUpArrowFunctionKey): "↑", UInt32(NSDownArrowFunctionKey): "↓"]
        let t = k == "\r" ? "↩" : (k.unicodeScalars.first.flatMap { pfeile[$0.value] } ?? k.uppercased())
        return (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "") + t
    }

    /// Für die Hinweise unter der Maus. Aus dem Menü gelesen: macOS verlegt manche Kürzel je nach Tastatur, ⌘[ ist auf einer deutschen ⌘Ö.
    static func kuerzel(_ a: Selector) -> String {
        NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first { $0.action == a }.map(kuerzel) ?? ""
    }

    static func befehle(_ h: Heft?) -> [Fund] {
        var out: [Fund] = []
        func gehe(_ m: NSMenu) {
            for i in m.items {
                if let s = i.submenu { gehe(s); continue }
                guard let a = i.action, !i.isSeparatorItem, a != #selector(App.befehle) else { continue }
                out.append(Fund(url: URL(fileURLWithPath: "/"), name: i.title, pfad: kuerzel(i), ausschnitt: nil, stelle: nil, symbol: "command", aktion: { NSApp.sendAction(a, to: i.target, from: i) }))
            }
        }
        if let m = NSApp.mainMenu { gehe(m) }
        for e in Slash.alle where e.name != "Text" && h?.modus != .graph && Suche.fenster?.contentView.flatMap(Suche.textansicht) != nil {   // Blöcke nur, wo es Text gibt, in den sie passen
            out.append(Fund(url: URL(fileURLWithPath: "/"), name: (e.name.hasPrefix("Vorlage: ") ? "" : "Block: ") + Slash.anzeige(e), pfad: e.kuerzel, ausschnitt: nil, stelle: nil, symbol: e.symbol ?? "text.alignleft", aktion: {
                guard let cv = Suche.fenster?.contentView, let tv = Suche.textansicht(cv) else { return }
                Slash.ansicht = tv; Slash.start = tv.selectedRange().location; Slash.waehle(e)
            }))
        }
        return out
    }

    static func falte(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Treffer in der Mitte, Wortanfang besser, Anfangsbuchstaben gut, sonst Buchstaben in Reihenfolge.
    static func punkte(_ q: String, _ titel: String) -> Int? {
        let t = Array(falte(titel)), q = Array(falte(q))
        guard !q.isEmpty else { return 0 }
        func wortAnfang(_ i: Int) -> Bool { i == 0 || !t[i - 1].isLetter && !t[i - 1].isNumber }
        for i in 0...max(0, t.count - q.count) where t.count >= q.count && Array(t[i..<i + q.count]) == q { return (wortAnfang(i) ? 4000 : 1200) - i - t.count }
        var j = 0, luecken = 0, zuletzt = -1, anfaenge = 0
        for (i, c) in t.enumerated() where j < q.count && c == q[j] {
            if zuletzt >= 0 && i != zuletzt + 1 { luecken += 1 }
            if wortAnfang(i) { anfaenge += 1 }
            zuletzt = i; j += 1
        }
        return j == q.count ? 1000 + anfaenge * 300 - luecken * 20 - t.count : nil
    }

    static func finde(_ q: String, _ alle: [Fund], max: Int = 60) -> [Fund] {
        let q = q.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return Array(alle.prefix(max)) }
        let p = alle.enumerated().compactMap { i, f in punkte(q, f.name).map { (f, $0, i) } }
        return p.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }.prefix(max).map(\.0)
    }
}
