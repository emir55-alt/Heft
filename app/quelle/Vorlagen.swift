// Vorlagen (Ordner Vorlagen/ oder Templates/ im Tresor) und Tagesnotiz (⌘D).
// Jede .md in Vorlagen/ ist ein Eintrag im /-Menü und in der Palette ("Vorlage: Name"). Platzhalter: {{datum}} {{zeit}} {{titel}}.
import AppKit

enum Vorlagen {
    static let ordnerNamen = ["Vorlagen", "Templates"]
    static var tagesOrdner: String { UI.s.englisch ? "Daily Notes" : "Tagesnotizen" }

    static func formatiere(_ d: Date, _ f: String) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = f; return df.string(from: d)
    }

    /// Alle Vorlagen-Dateien (Name ohne .md, sortiert), nur oberste Ebene des Vorlagen-Ordners.
    static func liste() -> [(name: String, url: URL)] {
        var out: [(String, URL)] = []
        for o in ordnerNamen {
            let d = Tresor.wurzel.appendingPathComponent(o)
            let u = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            out += u.filter { $0.pathExtension.lowercased() == "md" }.map { ($0.deletingPathExtension().lastPathComponent, $0) }
        }
        return out.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    static func fuelle(_ t: String, titel: String, datum: Date = Date()) -> String {
        t.replacingOccurrences(of: "{{datum}}", with: formatiere(datum, "yyyy-MM-dd"))
         .replacingOccurrences(of: "{{zeit}}", with: formatiere(datum, "HH:mm"))
         .replacingOccurrences(of: "{{titel}}", with: titel)
    }

    /// Einträge fürs Slash-Menü; der Inhalt ist schon ausgefüllt. Titel = Name der offenen Seite.
    static func eintraege(titel: String) -> [Slash.Eintrag] {
        liste().compactMap { v in
            guard let t = try? String(contentsOf: v.url, encoding: .utf8) else { return nil }
            return Slash.Eintrag(name: "Vorlage: " + v.name, symbol: "doc.badge.plus", kuerzel: "", md: fuelle(t, titel: titel), zeile: true, suche: "template vorlage")
        }
    }

    static var offenerTitel: String { ((NSApp.delegate as? App)?.heft.seite?.deletingPathExtension().lastPathComponent) ?? "" }

    /// ⌘D: Tagesnotizen/JJJJ-MM-TT.md öffnen, beim ersten Mal aus Vorlage "Tagesnotiz" (oder "Daily Note") anlegen.
    @discardableResult
    static func tagesnotiz(_ h: Heft, datum: Date = Date()) -> URL? {
        let fm = FileManager.default, tag = formatiere(datum, "yyyy-MM-dd")
        let ordner = Tresor.wurzel.appendingPathComponent(tagesOrdner)
        let u = ordner.appendingPathComponent(tag + ".md")
        if !fm.fileExists(atPath: u.path) {
            let v = liste().first { ["tagesnotiz", "daily note"].contains($0.name.lowercased()) }
            let inhalt = (v.flatMap { try? String(contentsOf: $0.url, encoding: .utf8) }).map { fuelle($0, titel: tag, datum: datum) } ?? "# \(tag)\n"
            do { try fm.createDirectory(at: ordner, withIntermediateDirectories: true); try Data(inhalt.utf8).write(to: u, options: .withoutOverwriting) }
            catch let e as CocoaError where e.code == .fileWriteFileExists {}   // gerade von außen angelegt: nur öffnen
            catch { h.meldung = error.localizedDescription; return nil }
            h.neuLesen()
        }
        h.oeffne(u)
        return u
    }
}
