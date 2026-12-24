// heft://-Links und der Terminal-Befehl `heft`.
//   heft://open?seite=<Name oder Pfad>        öffnet die Seite
//   heft://neu?titel=<Titel>&text=<Text>       legt eine Seite an (Tresor-Wurzel) und öffnet sie
// Der Befehl `heft` ist das Skript bin/heft im Bündel; "Terminal-Befehl installieren…" legt dafür einen Link in ~/.local/bin an.
import AppKit

enum Verknuepfung {
    /// Nur nach Rückfrage. Tests setzen diese Funktion.
    static var frage: (String, String) -> Bool = { t, i in
        let a = NSAlert(); a.messageText = t; a.informativeText = i
        a.addButton(withTitle: T("Installieren", "Install")); a.addButton(withTitle: T("Abbrechen", "Cancel"))
        return a.runModal() == .alertFirstButtonReturn
    }

    /// true, wenn die URL ein heft://-Link war (auch bei Fehlern, die dann als Meldung erscheinen).
    @discardableResult
    static func verarbeite(_ url: URL, _ h: Heft) -> Bool {
        guard url.scheme == "heft", let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        func wert(_ k: String) -> String? { c.queryItems?.first { $0.name == k }?.value }
        switch c.host {
        case "open":
            guard let s = wert("seite")?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { h.meldung = T("Link ohne Seite.", "Link without a page."); return true }
            if let r = Verweise.loese(s) { h.oeffne(Tresor.wurzel.appendingPathComponent(r + ".md")); return true }
            let datei = Tresor.wurzel.appendingPathComponent(s.hasSuffix(".md") ? s : s + ".md")
            if !s.contains(".."), FileManager.default.fileExists(atPath: datei.path) { h.oeffne(datei) }
            else { h.meldung = T("Seite nicht gefunden: ", "Page not found: ") + s }
        case "neu":
            guard let u = neueSeite(titel: wert("titel") ?? "", text: wert("text") ?? "") else { h.meldung = T("Link ohne Titel.", "Link without a title."); return true }
            h.neuLesen(); h.oeffne(u)
        default: h.meldung = T("Unbekannter heft-Link.", "Unknown heft link.")
        }
        return true
    }

    /// Legt `<Titel>.md` an der Tresor-Wurzel an ("Titel 2.md", wenn es sie schon gibt). Pfadzeichen im Titel werden entschärft.
    static func neueSeite(titel: String, text: String) -> URL? {
        let name = titel.components(separatedBy: CharacterSet(charactersIn: "/:[]|")).joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        guard !name.isEmpty else { return nil }
        let fm = FileManager.default
        let inhalt = "# \(titel.trimmingCharacters(in: .whitespacesAndNewlines))\n" + (text.isEmpty ? "" : "\n" + text + "\n")
        do { try fm.createDirectory(at: Tresor.wurzel, withIntermediateDirectories: true) } catch { return nil }
        var n = 1
        while true {
            let u = Tresor.wurzel.appendingPathComponent(n == 1 ? "\(name).md" : "\(name) \(n).md")
            do { try Data(inhalt.utf8).write(to: u, options: .withoutOverwriting); return u }
            catch let e as CocoaError where e.code == .fileWriteFileExists { n += 1 }
            catch { return nil }
        }
    }

    static var skript: URL? { Bundle.main.resourceURL?.appendingPathComponent("bin/heft") }

    /// Zielordner des Links: ~/.local/bin, in Tests per HEFT_BIN umgeleitet.
    static var binOrdner: URL {
        if let e = ProcessInfo.processInfo.environment["HEFT_BIN"] { return URL(fileURLWithPath: e) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
    }

    /// Menüpunkt "Terminal-Befehl installieren…": Rückfrage, dann Link `heft` -> Skript im Bündel. Bestehende echte Dateien bleiben unberührt.
    static func installiere(_ h: Heft) {
        guard let s = skript, FileManager.default.fileExists(atPath: s.path) else { h.meldung = T("Skript fehlt im Programm.", "Script is missing from the app."); return }
        let ziel = binOrdner.appendingPathComponent("heft")
        guard frage(T("Terminal-Befehl \"heft\" installieren?", "Install the \"heft\" terminal command?"),
                    T("Legt einen Link an: \(ziel.path)\nDanach: heft <Seite>, heft neu \"Titel\", heft suche \"Text\". Liegt der Ordner nicht im PATH, muss er dort ergänzt werden.",
                      "Creates a link at \(ziel.path)\nThen: heft <page>, heft neu \"Title\", heft suche \"text\". If the folder is not in your PATH, add it.")) else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: ziel.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let a = try? fm.attributesOfItem(atPath: ziel.path) {
                guard a[.type] as? FileAttributeType == .typeSymbolicLink else { h.meldung = T("\(ziel.path) existiert schon und ist kein Link, nichts geändert.", "\(ziel.path) already exists and is not a link; nothing changed."); return }
                try fm.removeItem(at: ziel)
            }
            try fm.createSymbolicLink(at: ziel, withDestinationURL: s)
            h.meldung = T("Installiert: ", "Installed: ") + ziel.path
        } catch { h.meldung = error.localizedDescription }
    }
}
