// Verweise [[Seite]], [[Ordner/Seite]], [[Seite|Text]] im Editor: Auflösung, Klick, Seite anlegen.
// shortcut: Auflösung spiegelt kern/src/links.rs (`loese`); ß wird nur hier zu ss. Umbenennen zieht Verweise nach (Heft.verweiseNachziehen).
import AppKit

enum Verweise {
    static let schluessel = NSAttributedString.Key("heftVerweis")
    private static var namen: [Name] = [] { didSet { nachEnde = Dictionary(grouping: namen) { ende($0.falte) } } }
    private static var nachEnde: [String: [Name]] = [:]   // nach letztem Pfadteil: sonst ginge jeder Verweis alle Seiten durch
    private static func ende(_ s: String) -> String { s.lastIndex(of: "/").map { String(s[s.index(after: $0)...]) } ?? s }

    nonisolated static func falte(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "ß", with: "ss") }
    static func ordnerVon(_ rel: String) -> String { rel.contains("/") ? String(rel[..<rel.lastIndex(of: "/")!]) : "" }

    private static var wurzelEcht = ("", "")   // realpath der Wurzel nur einmal, nicht pro Seite
    // realpath: /var und /private/var (Temp-Tresor) sollen gleich sein
    nonisolated private static func echt(_ u: URL) -> String { var b = [CChar](repeating: 0, count: Int(PATH_MAX)); return realpath(u.path, &b) != nil ? String(cString: b) : u.path }
    nonisolated private static func rel(_ u: URL, ab w: String) -> String {
        let p = String(echt(u).dropLast(u.pathExtension.isEmpty ? 0 : u.pathExtension.count + 1))
        return p.hasPrefix(w + "/") ? String(p.dropFirst(w.count + 1)) : p
    }
    static func rel(_ u: URL) -> String {
        if wurzelEcht.0 != Tresor.wurzel.path { wurzelEcht = (Tresor.wurzel.path, echt(Tresor.wurzel)) }
        return rel(u, ab: wurzelEcht.1)
    }

    typealias Name = (rel: String, falte: String)
    /// Alle Seiten des Tresors (relativ, ohne .md), sortiert. Läuft auch im Hintergrund.
    nonisolated static func liste(_ baum: [Knoten], _ wurzel: URL) -> [Name] {
        let w = echt(wurzel)
        var o: [Name] = []
        func lauf(_ ks: [Knoten]) { for k in ks { if k.ordner { lauf(k.kinder) } else if !k.code { let r = rel(k.url, ab: w); o.append((r, falte(r))) } } }
        lauf(baum)
        return o.sorted { $0.rel < $1.rel }
    }

    /// true, wenn sich die Menge geändert hat.
    static func setze(_ neu: [Name]) -> Bool {
        defer { namen = neu }
        return neu.map(\.rel) != namen.map(\.rel)
    }

    static var alle: [String] { namen.map(\.rel) }

    /// Ordner der geöffneten Seite, relativ zum Tresor.
    static var ordner: String { Bilder.ordner.map { rel($0.appendingPathComponent("x")) }.map(ordnerVon) ?? "" }

    static func loese(_ ziel: String) -> String? {
        var z = falte(ziel.trimmingCharacters(in: .whitespaces)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if z.hasSuffix(".md") { z.removeLast(3) }
        let t = (nachEnde[ende(z)] ?? []).filter { $0.falte == z || $0.falte.hasSuffix("/" + z) }
        guard t.count > 1 else { return t.first?.rel }
        let hier = ordner
        return (t.first { ordnerVon($0.rel) == hier } ?? t.first)?.rel
    }

    /// Kürzester eindeutiger Name für `[[...]]`.
    static func kurz(_ rel: String) -> String {
        let n = rel.split(separator: "/").last.map(String.init) ?? rel
        return namen.filter { $0.falte.hasSuffix("/" + falte(n)) || $0.falte == falte(n) }.count > 1 ? rel : n
    }
}

extension Textansicht {
    /// Klick auf einen Verweis: öffnet die Seite oder legt sie an. In der Zeile mit dem Cursor (Klammern sichtbar) nur mit ⌘.
    func verweisKlick(_ p: NSPoint, cmd: Bool) -> Bool {
        guard let ts = textStorage, ts.length > 0 else { return false }
        let i = characterIndexForInsertion(at: p)
        for k in [i, i - 1] where k >= 0 && k < ts.length {
            var r = NSRange()
            guard let z = ts.attribute(Verweise.schluessel, at: k, longestEffectiveRange: &r, in: NSRange(location: 0, length: ts.length)) as? String,
                  let rc = rect(r), rc.insetBy(dx: -2, dy: -2).contains(p) else { continue }
            let s = string as NSString
            if !cmd, NSLocationInRange(r.location, s.paragraphRange(for: NSRange(location: min(selectedRange().location, s.length), length: 0))) { return false }
            modell?.oeffneVerweis(z)
            return true
        }
        return false
    }
}
