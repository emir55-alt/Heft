// Formatvorlage-Panel (Chip "Vorlage"): liest und schreibt die formatvorlage.toml, die für die Seite gilt.
// Schreiben ersetzt nur die betroffenen Zeilen (Kommentare, unbekannte Schlüssel bleiben), Safe-save über Sichern.
// shortcut: einfacher Zeilen-Parser (`[abschnitt]`, `schluessel = wert # kommentar`, `abschnitt.schluessel = wert`), keine mehrzeiligen Werte.
import SwiftUI
import AppKit

struct VorlageWerte: Equatable {
    var schrift = "Calibri", groesse = 12.0, zeilenabstand = 1.5, absatz = "leerzeile"
    var blocksatz = true, silbentrennung = true
    var oben = 2.0, unten = 2.5, links = 2.5, rechts = 4.5   // cm
    var einzug = 0.0                                          // cm
    var kopf = ""
}

enum Formatvorlage {
    struct Fehler: Error { let text: String }

    /// Gefundene formatvorlage.toml (Seitenordner aufwärts bis zum Tresor), sonst nil.
    static func finde(fuer md: URL) -> URL? {
        let w = Tresor.wurzel.resolvingSymlinksInPath().path
        var d = md.deletingLastPathComponent().resolvingSymlinksInPath()
        while d.path.hasPrefix(w) {
            let f = d.appendingPathComponent("formatvorlage.toml")
            if FileManager.default.fileExists(atPath: f.path) { return f }
            if d.path == w { break }
            d = d.deletingLastPathComponent()
        }
        return nil
    }

    /// Fach = oberster Ordner unter dem Tresor (liegt die Seite direkt im Tresor: der Tresor selbst).
    static func fach(fuer md: URL) -> URL {
        if Heft.rel(md).isEmpty { return md.deletingLastPathComponent() }   // Seite außerhalb des Tresors: ihr eigener Ordner
        let w = Tresor.wurzel.resolvingSymlinksInPath()
        let teile = md.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents.dropFirst(w.pathComponents.count)
        return teile.first.map { w.appendingPathComponent($0) } ?? w
    }

    /// Ordner, für den die Vorlage gilt (Hinweis im Panel).
    static func geltung(fuer md: URL) -> (ordner: String, neu: Bool) {
        if let f = finde(fuer: md) { return (f.deletingLastPathComponent().lastPathComponent, false) }
        return (fach(fuer: md).lastPathComponent, true)
    }

    static var standardText: String? {
        Bundle.main.resourceURL.flatMap { try? String(contentsOf: $0.appendingPathComponent("standard.toml"), encoding: .utf8) }
    }

    // MARK: Lesen

    private static func roh(_ t: String, _ sek: String, _ key: String) -> String? {
        var cur = ""
        for z in t.components(separatedBy: "\n") {
            let s = z.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("["), let e = s.firstIndex(of: "]") { cur = String(s[s.index(after: s.startIndex)..<e]); continue }
            guard let (k, a, b) = teile(z), trifft(cur, k, sek, key) else { continue }
            let v = String(z[a..<b])
            guard v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") else { return v }
            return String(v.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
        }
        return nil
    }

    /// `key` unter `[sek]` oder ganz oben als `sek.key`.
    private static func trifft(_ cur: String, _ k: String, _ sek: String, _ key: String) -> Bool {
        cur == sek ? k == key : cur.isEmpty && k.replacingOccurrences(of: " ", with: "") == "\(sek).\(key)"
    }

    /// Schlüssel und Bereich des Wertes (ohne Kommentar) einer `key = wert`-Zeile.
    private static func teile(_ z: String) -> (String, String.Index, String.Index)? {
        guard let eq = z.firstIndex(of: "="), !z.trimmingCharacters(in: .whitespaces).hasPrefix("#") else { return nil }
        let key = z[z.startIndex..<eq].trimmingCharacters(in: .whitespaces)
        var a = z.index(after: eq)
        while a < z.endIndex, z[a] == " " { a = z.index(after: a) }
        var b = a
        if b < z.endIndex, z[b] == "\"" {
            b = z.index(after: b)
            while b < z.endIndex, z[b] != "\"" { b = z.index(after: z[b] == "\\" && z.index(after: b) < z.endIndex ? z.index(after: b) : b) }
            if b < z.endIndex { b = z.index(after: b) }
        } else {
            while b < z.endIndex, z[b] != " ", z[b] != "#", z[b] != "\t", z[b] != "\r" { b = z.index(after: b) }
        }
        return (key, a, b)
    }

    private static func zahl(_ s: String?, cm: Bool) -> Double? {
        guard let s, let n = Double(s.prefix { "-0123456789.".contains($0) }) else { return nil }
        if s.hasSuffix("pt") { return cm ? n / 28.3465 : n }
        if s.hasSuffix("mm") { return cm ? n / 10 : n * 2.83465 }
        return cm ? n : n * 28.3465
    }

    static func lese(_ t: String) -> VorlageWerte {
        var w = VorlageWerte()
        if let s = standardText, s != t { w = lese1(s, w) }
        return lese1(t, w)
    }

    private static func lese1(_ t: String, _ vor: VorlageWerte) -> VorlageWerte {
        var w = vor
        if let v = roh(t, "text", "schrift") { w.schrift = v }
        if let v = zahl(roh(t, "text", "groesse"), cm: false) { w.groesse = v }
        if let v = roh(t, "text", "zeilenabstand").flatMap(Double.init) { w.zeilenabstand = v }
        if let v = roh(t, "text", "absatzabstand") { w.absatz = v }
        if let v = roh(t, "text", "blocksatz") { w.blocksatz = v == "true" }
        if let v = roh(t, "text", "silbentrennung") { w.silbentrennung = v == "true" }
        if let v = zahl(roh(t, "text", "erstzeileneinzug"), cm: true) { w.einzug = v }
        if let v = zahl(roh(t, "seite", "rand_oben"), cm: true) { w.oben = v }
        if let v = zahl(roh(t, "seite", "rand_unten"), cm: true) { w.unten = v }
        if let v = zahl(roh(t, "seite", "rand_links"), cm: true) { w.links = v }
        if let v = zahl(roh(t, "seite", "rand_rechts"), cm: true) { w.rechts = v }
        if let v = roh(t, "kopf", "text") { w.kopf = v }
        return w
    }

    // MARK: Schreiben

    static func zahlText(_ x: Double) -> String { String(format: "%g", (x * 100).rounded() / 100) }

    /// Ersetzt den Wert von `key` im Abschnitt `sek`, Rest der Zeile (Kommentar) bleibt. Fehlt die Zeile, wird sie angelegt.
    static func setze(_ t: String, _ sek: String, _ key: String, _ literal: String) -> String {
        var zeilen = t.components(separatedBy: "\n")
        var cur = "", kopf: Int?, punkt: Int?
        for (i, z) in zeilen.enumerated() {
            let s = z.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("["), let e = s.firstIndex(of: "]") { cur = String(s[s.index(after: s.startIndex)..<e]); if cur == sek { kopf = i }; continue }
            guard let (k, a, b) = teile(z) else { continue }
            if trifft(cur, k, sek, key) { zeilen[i] = String(z[z.startIndex..<a]) + literal + String(z[b...]); return zeilen.joined(separator: "\n") }
            if cur.isEmpty, k.hasPrefix(sek + ".") { punkt = i }
        }
        // Mit `sek.x` angelegte Abschnitte verträgt TOML nicht noch einmal als `[sek]`
        if let p = punkt { zeilen.insert("\(sek).\(key) = \(literal)", at: p + 1); return zeilen.joined(separator: "\n") }
        if let k = kopf { zeilen.insert("\(key) = \(literal)", at: k + 1); return zeilen.joined(separator: "\n") }
        return t + (t.hasSuffix("\n") || t.isEmpty ? "" : "\n") + "\n[\(sek)]\n\(key) = \(literal)\n"
    }

    private static func str(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }

    /// "leerzeile" oder Länge für Typst: "6" -> "6pt", "6,5 pt" -> "6.5pt", Unsinn -> nil.
    static func absatzWert(_ s: String) -> String? {
        let t = s.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        if t == "leerzeile" { return t }
        guard t.range(of: "^[0-9]+(\\.[0-9]+)?(pt|mm|cm|em)?$", options: .regularExpression) != nil else { return nil }
        return t.last!.isNumber ? t + "pt" : t
    }

    /// Geänderte Zahlen auf das begrenzen, was auf ein Blatt passt.
    static func begrenze(_ n: VorlageWerte, vorher a: VorlageWerte) -> VorlageWerte {
        var r = n
        for (k, b) in [(\VorlageWerte.groesse, 4.0...72), (\.zeilenabstand, 0.5...5), (\.einzug, 0...5), (\.oben, 0...9), (\.unten, 0...9), (\.links, 0...9), (\.rechts, 0...9)] as [(WritableKeyPath<VorlageWerte, Double>, ClosedRange<Double>)]
        where n[keyPath: k] != a[keyPath: k] { r[keyPath: k] = min(max(n[keyPath: k], b.lowerBound), b.upperBound) }
        return r
    }

    /// Nur geänderte Felder in den Text schreiben.
    static func aendere(_ t: String, auf neu: VorlageWerte) -> String {
        let a = lese(t), n = begrenze(neu, vorher: a)
        var r = t
        func f(_ geaendert: Bool, _ s: String, _ k: String, _ lit: @autoclosure () -> String) { if geaendert { r = setze(r, s, k, lit()) } }
        f(a.schrift != n.schrift, "text", "schrift", str(n.schrift))
        f(a.groesse != n.groesse, "text", "groesse", str(zahlText(n.groesse) + "pt"))
        f(a.zeilenabstand != n.zeilenabstand, "text", "zeilenabstand", zahlText(n.zeilenabstand))
        if let ab = absatzWert(n.absatz) { f(a.absatz != ab, "text", "absatzabstand", str(ab)) }   // ungültig (noch beim Tippen): nicht schreiben, sonst scheitert der Kern
        f(a.blocksatz != n.blocksatz, "text", "blocksatz", n.blocksatz ? "true" : "false")
        f(a.silbentrennung != n.silbentrennung, "text", "silbentrennung", n.silbentrennung ? "true" : "false")
        f(a.einzug != n.einzug, "text", "erstzeileneinzug", str(zahlText(n.einzug) + "cm"))
        f(a.oben != n.oben, "seite", "rand_oben", str(zahlText(n.oben) + "cm"))
        f(a.unten != n.unten, "seite", "rand_unten", str(zahlText(n.unten) + "cm"))
        f(a.links != n.links, "seite", "rand_links", str(zahlText(n.links) + "cm"))
        f(a.rechts != n.rechts, "seite", "rand_rechts", str(zahlText(n.rechts) + "cm"))
        f(a.kopf != n.kopf, "kopf", "text", str(n.kopf))
        return r
    }

    /// Werte der Vorlage, die für `md` gilt (Datei oder Standard).
    static func werte(fuer md: URL) -> VorlageWerte {
        lese(finde(fuer: md).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? standardText ?? "")
    }

    /// Schreibt die Werte in die gültige Datei (oder legt sie im Fach an). Gibt die Datei zurück.
    @discardableResult
    static func speichere(_ w: VorlageWerte, fuer md: URL) throws -> URL {
        let ziel = finde(fuer: md) ?? fach(fuer: md).appendingPathComponent("formatvorlage.toml")
        let alt: String
        if let t = try? String(contentsOf: ziel, encoding: .utf8) { alt = t }
        else if let s = standardText { alt = s }
        else { throw Fehler(text: T("Standardvorlage fehlt im Programm.", "Default template is missing from the app.")) }
        // `seite = { … }` kann der Zeilen-Parser nicht ändern: ein zweites [seite] machte die Datei ungültig
        let obenDrin = alt.components(separatedBy: "\n").prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") }.compactMap { teile($0)?.0 }
        if ["seite", "text", "kopf"].contains(where: obenDrin.contains) { throw Fehler(text: T("Die formatvorlage.toml nutzt { … }, das kann nur von Hand geändert werden.", "The formatvorlage.toml uses { … }, which can only be edited by hand.")) }
        try Sichern.schreibe(aendere(alt, auf: w), nach: ziel)
        return ziel
    }

    /// Panel-Logik: speichern, Chip aktualisieren, Vorschau sofort neu.
    static func anwende(_ w: VorlageWerte, _ m: Heft) throws {
        guard let s = m.seite else { return }
        try speichere(w, fuer: s)
        m.vorlageName = Kopf.vorlageName(fuer: s)
        m.vorschauPlanen(sofort: true)
    }
}

struct FormatvorlagePanel: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @State var w: VorlageWerte
    @State private var fehler: String?
    @State private var fehlerZahl = 0
    let geltung: (ordner: String, neu: Bool)
    static let schriften: [String] = NSFontManager.shared.availableFontFamilies

    init(m: Heft) {
        self.m = m
        let s = m.seite
        _w = State(initialValue: s.map { Formatvorlage.werte(fuer: $0) } ?? VorlageWerte())
        geltung = s.map { Formatvorlage.geltung(fuer: $0) } ?? ("", true)
    }

    private let zahl = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(T("Formatvorlage", "Format Template")).font(.system(size: 13, weight: .semibold))
            gruppe(T("Text", "Text")) {
                zeile(T("Schrift", "Font")) {
                    Menu {
                        ForEach(Self.schriften.contains(w.schrift) ? Self.schriften : [w.schrift] + Self.schriften, id: \.self) { f in Button(f) { w.schrift = f } }
                    } label: { Text(w.schrift).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).feld(breit: 150)
                }
                zeile(T("Größe", "Size")) { zahlFeld($w.groesse); einheit("pt") }
                VStack(alignment: .leading, spacing: 6) {
                    Text(T("Zeilenabstand", "Line spacing")).font(.system(size: 12)).foregroundColor(Farbe.t(0.5))
                    HStack(spacing: 6) {
                        ForEach([1.0, 1.15, 1.5, 2.0], id: \.self) { v in
                            Button(v.formatted(zahl)) { w.zeilenabstand = v }.buttonStyle(Druck())
                                .font(.system(size: 12, weight: w.zeilenabstand == v ? .semibold : .regular))
                                .foregroundColor(w.zeilenabstand == v ? Farbe.g() : Farbe.t(0.86))
                                .frame(width: 42, height: 24)
                                .background(RoundedRectangle(cornerRadius: 6).fill(w.zeilenabstand == v ? Farbe.t() : Farbe.t(0.07)))
                        }
                        // Freies Feld bleibt leer, solange eine Vorgabe gewählt ist; sonst stünde der Wert doppelt da.
                        TextField(T("Frei", "Custom"), value: Binding<Double?>(
                            get: { [1.0, 1.15, 1.5, 2.0].contains(w.zeilenabstand) ? nil : w.zeilenabstand },
                            set: { if let v = $0, v > 0 { w.zeilenabstand = v } }), format: zahl)
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing).feld(breit: 52)
                    }
                }
                zeile(T("Absatzabstand", "Paragraph spacing")) {
                    TextField(T("Leerzeile", "Blank line"), text: Binding(get: { w.absatz == "leerzeile" ? "" : w.absatz }, set: { w.absatz = $0.trimmingCharacters(in: .whitespaces).isEmpty ? "leerzeile" : $0 }))
                        .textFieldStyle(.plain).multilineTextAlignment(.trailing).feld(breit: 90)
                }
                zeile(T("Blocksatz", "Justified")) { Toggle("", isOn: $w.blocksatz).labelsHidden().toggleStyle(.switch).tint(Farbe.t()) }
                zeile(T("Silbentrennung", "Hyphenation")) { Toggle("", isOn: $w.silbentrennung).labelsHidden().toggleStyle(.switch).tint(Farbe.t()) }
                zeile(T("Erstzeileneinzug", "First-line indent")) { zahlFeld($w.einzug); einheit("cm") }
            }
            gruppe(T("Ränder", "Margins")) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) { rand(T("Oben", "Top"), $w.oben); rand(T("Links", "Left"), $w.links) }
                    VStack(alignment: .leading, spacing: 8) { rand(T("Unten", "Bottom"), $w.unten); rand(T("Rechts", "Right"), $w.rechts) }
                }
            }
            gruppe(T("Kopfzeile", "Header")) {
                TextField(T("Kein Text", "No text"), text: $w.kopf).textFieldStyle(.plain).feld(breit: nil)
            }
            Text(fehler ?? (geltung.neu ? T("Neue formatvorlage.toml: gilt für alle Seiten in \(geltung.ordner)", "New formatvorlage.toml: applies to all pages in \(geltung.ordner)") : T("Gilt für alle Seiten in \(geltung.ordner)", "Applies to all pages in \(geltung.ordner)")))
                .font(.system(size: 11)).foregroundColor(Farbe.t(fehler == nil ? 0.4 : 0.8)).fixedSize(horizontal: false, vertical: true).schuettel(fehler == nil ? 0 : fehlerZahl)
        }
        .padding(16).frame(width: 320)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16)).tiefe(RoundedRectangle(cornerRadius: 16))
        .foregroundColor(Farbe.t(0.86)).aufquellen()
        .onChange(of: w) { a, n in
            let g = Formatvorlage.begrenze(n, vorher: a)
            if g != n { w = g; return }   // löst onChange noch einmal aus
            do { try Formatvorlage.anwende(n, m); fehler = nil } catch { fehlerZahl += 1; fehler = T("Speichern fehlgeschlagen: ", "Saving failed: ") + "\((error as? Formatvorlage.Fehler)?.text ?? error.localizedDescription)" }
        }
    }

    private func gruppe<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.system(size: 11, weight: .semibold)).foregroundColor(Farbe.t(0.4))
            c()
        }
    }
    private func zeile<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 6) { Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.5)); Spacer(minLength: 8); c() }
    }
    private func zahlFeld(_ b: Binding<Double>) -> some View {
        TextField("", value: b, format: zahl).textFieldStyle(.plain).multilineTextAlignment(.trailing).feld(breit: 52)
    }
    private func einheit(_ t: String) -> some View { Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.4)).frame(width: 22, alignment: .leading) }
    private func rand(_ t: String, _ b: Binding<Double>) -> some View {
        HStack(spacing: 6) { Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.5)).frame(width: 40, alignment: .leading); zahlFeld(b); einheit("cm") }
    }
}

private extension View {
    func feld(breit: CGFloat?) -> some View {
        self.font(.system(size: 12)).padding(.horizontal, 8).frame(width: breit, height: 24)
            .frame(maxWidth: breit == nil ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 6).fill(Farbe.t(0.07)))
    }
}
