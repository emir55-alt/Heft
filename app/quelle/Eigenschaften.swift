// YAML-Kopf (`---` ... `---`) als Eigenschaften: Parser für den Kopf und die Zeile über dem Text (Titel, Fach, Abgabe, Formatvorlage).
// shortcut: nur einfache `schluessel: wert`-Zeilen, kein verschachteltes YAML.
import SwiftUI
import AppKit

enum Kopf {
    /// Bereich des Kopfes inklusive Abschlusszeile und deren Zeilenumbruch. Sonst ist `---` eine Trennlinie:
    /// keine Leerzeile nach dem ersten `---`, und nur `schluessel: wert`, Listen, Einrückungen, Kommentare.
    /// Gleiche Regel in kern/src/md.rs (kopf).
    static func bereich(_ t: NSString) -> NSRange? {
        guard t.hasPrefix("---\n") else { return nil }
        var pos = 4, schluessel = false, inhalt = false
        while pos < t.length {
            let zeile = t.lineRange(for: NSRange(location: pos, length: 0))
            let z = t.substring(with: zeile).trimmingCharacters(in: .newlines), k = z.drop { $0 == " " || $0 == "\t" }
            if z == "---" { return schluessel || !inhalt ? NSRange(location: 0, length: NSMaxRange(zeile)) : nil }
            if k.isEmpty { if pos == 4 { return nil } }
            else if k.count != z.count || k == "-" || k.hasPrefix("- ") { if !schluessel { return nil } }
            else if !z.hasPrefix("#") {
                guard z.range(of: ".:([ \t]|$)", options: .regularExpression) != nil else { return nil }
                schluessel = true
            }
            inhalt = inhalt || !k.isEmpty
            pos = NSMaxRange(zeile)
        }
        return nil
    }

    static func feld(_ key: String, in text: String) -> String? {
        let ns = text as NSString
        guard let b = bereich(ns) else { return nil }
        for z in ns.substring(with: b).components(separatedBy: "\n").dropFirst() {
            if z.hasPrefix("---") { break }
            if z.hasPrefix(key + ":") { return z.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        return nil
    }

    /// Setzt `key: wert` im Kopf (legt Zeile oder Kopf an). `ab` = Länge des alten Kopfes (Cursor dahinter verschiebt sich).
    static func setze(_ t: String, _ key: String, _ wert: String) -> (text: String, ab: Int) {
        let ns = t as NSString
        guard let b = bereich(ns) else { return ("---\n\(key): \(wert)\n---\n" + t, 0) }
        var z = ns.substring(with: b).components(separatedBy: "\n")
        let ende = z.lastIndex { $0.hasPrefix("---") } ?? z.count - 1
        if let i = z[1..<ende].firstIndex(where: { $0.hasPrefix(key + ":") }) { z[i] = "\(key): \(wert)" } else { z.insert("\(key): \(wert)", at: ende) }
        return (z.joined(separator: "\n") + ns.substring(from: NSMaxRange(b)), b.length)
    }

    /// Entfernt die Zeile `key:` aus dem Kopf.
    static func entferne(_ t: String, _ key: String) -> String {
        let ns = t as NSString
        guard let b = bereich(ns) else { return t }
        var z = ns.substring(with: b).components(separatedBy: "\n")
        let ende = z.lastIndex { $0.hasPrefix("---") } ?? z.count - 1
        guard let i = z[1..<ende].firstIndex(where: { $0.hasPrefix(key + ":") }) else { return t }
        z.remove(at: i)
        return z.joined(separator: "\n") + ns.substring(from: NSMaxRange(b))
    }

    static let datum: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()

    /// Name der Formatvorlage: `name = "..."` in der gefundenen formatvorlage.toml, sonst deren Ordnername, sonst "Standard".
    static func vorlageName(fuer md: URL) -> String {
        let w = Tresor.wurzel.resolvingSymlinksInPath().path
        var d = md.deletingLastPathComponent().resolvingSymlinksInPath()
        while d.path.hasPrefix(w) {
            let f = d.appendingPathComponent("formatvorlage.toml")
            if let t = try? String(contentsOf: f, encoding: .utf8) {
                for z in t.components(separatedBy: "\n") where z.hasPrefix("name") {
                    if let a = z.firstIndex(of: "\""), let e = z.lastIndex(of: "\""), a < e { return String(z[z.index(after: a)..<e]) }
                }
                return d.lastPathComponent
            }
            if d.path == w { break }
            d = d.deletingLastPathComponent()
        }
        return "Standard"   // Anzeige: Kopfzeile übersetzt
    }
}

struct Eigenschaftenzeile: View {
    @ObservedObject var m: Heft
    var body: some View {
        if let s = m.seite { Kopfzeile(m: m, name: s.deletingPathExtension().lastPathComponent).id(s) }
    }
}

struct Kopfzeile: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @State var name: String
    let seite: URL?   // für diese Seite gilt, was im Feld steht
    @State private var offen = false
    @State private var vorlageOffen = false
    @State private var datum = Date()
    @FocusState private var fokus: Bool

    /// Return/↓ im Titel: Cursor an den Anfang des Seitentexts (hinter den Kopf).
    static func zumText() {
        guard let w = NSApp.keyWindow ?? NSApp.windows.first, let v = w.contentView, let tv = Suche.textansicht(v) else { return }
        w.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: min(max(tv.gestaltung.kopfEnde, 0), (tv.string as NSString).length), length: 0)); tv.scrollRangeToVisible(tv.selectedRange())
    }

    init(m: Heft, name: String) { self.m = m; seite = m.seite; _name = State(initialValue: name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField(T("Titel", "Title"), text: $name).textFieldStyle(.plain).font(.system(size: 38, weight: .bold)).focused($fokus)
                .onSubmit { if m.seite == seite { name = m.umbenennen(name) }; Self.zumText() }
                .onChange(of: name) { _, n in if fokus && m.seite == seite { m.titelEntwurf = n } }
                .onKeyPress(.downArrow) { Self.zumText(); return .handled }
                .onReceive(NotificationCenter.default.publisher(for: Textansicht.zumTitel)) { _ in fokus = true }
                .onChange(of: fokus) { _, f in if !f && m.seite == seite { name = m.umbenennen(name) } }
                .onExitCommand { name = m.seite?.deletingPathExtension().lastPathComponent ?? name; m.titelEntwurf = nil; fokus = false }
            HStack(spacing: 8) {
                chip("folder") { Text(m.seite?.deletingLastPathComponent().lastPathComponent ?? "") }
                Button { if let a = m.abgabe, let d = Kopf.datum.date(from: a) { datum = d }; offen = true } label: {
                    chip("calendar") {
                        // Nur Symbol und Wert: mit offener Seitenansicht ist zu wenig Platz für Beschriftungen
                        Text(m.abgabe.flatMap { Kopf.datum.date(from: $0) }.map(Self.lang) ?? T("Abgabe", "Due")).foregroundColor(Farbe.t(m.abgabe == nil ? 0.5 : 0.86))
                        if m.abgabe != nil {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundColor(Farbe.t(0.5))
                                .highPriorityGesture(TapGesture().onEnded { m.entferneAbgabe() })   // Vorrang vor dem Chip-Button: kein Popover
                        }
                    }
                }.buttonStyle(Druck()).help(T("Abgabedatum", "Due date"))
                .popover(isPresented: $offen, arrowEdge: .bottom) {
                    DatePicker("", selection: $datum, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().padding(12).aufquellen()
                        .onChange(of: datum) { _, d in m.setzeAbgabe(d) }
                }
                Button { vorlageOffen = true } label: {
                    chip("doc.text") { Text(m.vorlageName == "Standard" ? T("Standard", "Default") : m.vorlageName) }
                }.buttonStyle(Druck()).help(T("Formatvorlage", "Format template"))
                .popover(isPresented: $vorlageOffen, arrowEdge: .bottom) { FormatvorlagePanel(m: m) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func lang(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: UI.s.englisch ? "en_US" : "de_AT"); f.dateFormat = UI.s.englisch ? "MMMM d" : "d. MMMM"; return f.string(from: d) }

    private func chip<C: View>(_ symbol: String, @ViewBuilder _ inhalt: () -> C) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundColor(Farbe.t(0.6))
            inhalt()
        }.lineLimit(1).fixedSize()
        .font(.system(size: 13)).foregroundColor(Farbe.t(0.86))
        .padding(.horizontal, 12).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8).fill(Farbe.t(0.07)))
        .contentShape(Rectangle())
    }
}
