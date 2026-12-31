// HEFT_TEST=links: heft://-Links, Terminal-Skript (zsh -n, suche, URL), Link-Installation in einen Wegwerf-Ordner.
import AppKit

enum TestlaufLinks {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "links" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); fflush(stdout); if !b { ok = false } }
        let m = a.heft, t = Testlauf(a), fm = FileManager.default, w = Tresor.wurzel
        try? fm.createDirectory(at: w.appendingPathComponent("Fach"), withIntermediateDirectories: true)
        try? "# Alpha\nHallo Welt\n".write(to: w.appendingPathComponent("Fach/Alpha.md"), atomically: true, encoding: .utf8)
        m.neuLesen(); await t.warte(0.5)

        pruefe("fremdes Schema wird nicht verarbeitet", !Verknuepfung.verarbeite(URL(string: "https://example.com")!, m))
        Verknuepfung.verarbeite(URL(string: "heft://open?seite=Alpha")!, m); await t.warte(0.3)
        pruefe("open: Seite per Name", m.seite?.lastPathComponent == "Alpha.md")
        Verknuepfung.verarbeite(URL(string: "heft://open?seite=Beispielseite")!, m); await t.warte(0.3)
        pruefe("open: andere Seite", m.seite?.lastPathComponent == "Beispielseite.md")
        Verknuepfung.verarbeite(URL(string: "heft://open?seite=Fach%2FAlpha")!, m); await t.warte(0.3)
        pruefe("open: Pfad", m.seite?.lastPathComponent == "Alpha.md")
        let vor = m.seite
        Verknuepfung.verarbeite(URL(string: "heft://open?seite=Gibtsnicht")!, m)
        pruefe("open: unbekannt -> Meldung, nichts angelegt", m.seite == vor && m.meldung != nil && !fm.fileExists(atPath: w.appendingPathComponent("Gibtsnicht.md").path))
        m.meldung = nil
        Verknuepfung.verarbeite(URL(string: "heft://neu?titel=Mein%20Test&text=Hallo%20%26%20Welt")!, m); await t.warte(0.3)
        let neu = w.appendingPathComponent("Mein Test.md")
        pruefe("neu: Datei mit Titel und Text", (try? String(contentsOf: neu, encoding: .utf8)) == "# Mein Test\n\nHallo & Welt\n")
        pruefe("neu: Seite offen", m.seite?.lastPathComponent == "Mein Test.md")
        Verknuepfung.verarbeite(URL(string: "heft://neu?titel=Mein%20Test")!, m); await t.warte(0.2)
        pruefe("neu: zweite Seite mit Zähler, erste unberührt", fm.fileExists(atPath: w.appendingPathComponent("Mein Test 2.md").path) && (try? String(contentsOf: neu, encoding: .utf8))?.contains("Hallo & Welt") == true)
        Verknuepfung.verarbeite(URL(string: "heft://neu?titel=..%2F..%2Fboese")!, m); await t.warte(0.2)
        pruefe("neu: Pfadzeichen entschärft, bleibt im Tresor", fm.fileExists(atPath: w.appendingPathComponent("..-..-boese.md").path) || fm.fileExists(atPath: w.appendingPathComponent("..-..-boese.md".trimmingCharacters(in: CharacterSet(charactersIn: ". "))).path))
        Verknuepfung.verarbeite(URL(string: "heft://neu?titel=")!, m)
        pruefe("neu ohne Titel: Meldung", m.meldung != nil)
        pruefe("Schema im Info.plist", ((Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] })?.contains("heft") == true)

        // Skript
        guard let skript = Verknuepfung.skript else { pruefe("Skript im Bündel", false); exit(1) }
        pruefe("Skript im Bündel, ausführbar", fm.isExecutableFile(atPath: skript.path))
        func lauf(_ args: [String], env: [String: String] = [:]) -> (Int32, String) {
            let p = Process(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = args
            p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
            p.standardOutput = o; p.standardError = o
            try? p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return (p.terminationStatus, String(decoding: d, as: UTF8.self))
        }
        pruefe("zsh -n Skript", lauf(["-n", skript.path]).0 == 0)
        let u1 = lauf([skript.path, "Fach/Alpha b"], env: ["HEFT_NUR_URL": "1"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
        pruefe("Skript: Seite -> open-URL", u1 == "heft://open?seite=Fach%2FAlpha%20b")
        let u2 = lauf([skript.path, "neu", "A B", "x&y"], env: ["HEFT_NUR_URL": "1"]).1.trimmingCharacters(in: .whitespacesAndNewlines)
        pruefe("Skript: neu -> neu-URL", u2 == "heft://neu?titel=A%20B&text=x%26y")
        let s1 = lauf([skript.path, "suche", "hallo welt"], env: ["HEFT_ROOT": w.path]).1
        pruefe("Skript: suche findet Pfad:Zeile", s1.contains("Fach/Alpha.md:2: Hallo Welt"))
        pruefe("Skript: Aufruf ohne Argument -> Fehlercode", lauf([skript.path]).0 != 0)

        // Installation in einen Wegwerf-Ordner
        let bin = fm.temporaryDirectory.appendingPathComponent("heft-bin-\(getpid())")
        setenv("HEFT_BIN", bin.path, 1)
        var gefragt = 0
        Verknuepfung.frage = { _, _ in gefragt += 1; return false }
        Verknuepfung.installiere(m)
        pruefe("Abbrechen legt nichts an", gefragt == 1 && !fm.fileExists(atPath: bin.path))
        Verknuepfung.frage = { _, _ in gefragt += 1; return true }
        Verknuepfung.installiere(m)
        let link = bin.appendingPathComponent("heft")
        pruefe("Link zeigt auf das Skript", (try? fm.destinationOfSymbolicLink(atPath: link.path)) == skript.path)
        pruefe("Link ist ausführbar und läuft", lauf([link.path, "x y"], env: ["HEFT_NUR_URL": "1"]).1.contains("heft://open?seite=x%20y"))
        Verknuepfung.installiere(m)
        pruefe("zweites Installieren ersetzt den Link", (try? fm.destinationOfSymbolicLink(atPath: link.path)) == skript.path)
        try? fm.removeItem(at: link); try? "meins".write(to: link, atomically: true, encoding: .utf8)
        Verknuepfung.installiere(m)
        pruefe("echte Datei wird nicht überschrieben", (try? String(contentsOf: link, encoding: .utf8)) == "meins")
        try? fm.removeItem(at: bin)

        // Jedes Symbol, das die App über eine Tabelle holt, ist auch gezeichnet: ein fehlendes wäre nur eine leere Stelle.
        let zeichen = Slash.alle.compactMap(\.symbol) + ["note", "tip", "important", "warning", "caution", "question", "info"].map(Hinweise.symbol)
            + ["folder", "folder.badge.plus", "folder.open", "chevron.up.chevron.down", "chevron.left", "chevron.right", "plus", "xmark", "sidebar.left", "magnifyingglass", "command"]
        let fehlt = zeichen.filter { !Zeichen.gibtEs($0) }
        pruefe("alle Symbole gezeichnet \(fehlt)", fehlt.isEmpty)

        // Standard-Editor: Heft meldet sich für Markdown an, und ein Doppelklick im Finder öffnet auch Dateien außerhalb des Tresors.
        let arten = Bundle.main.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
        pruefe("für Markdown angemeldet", arten.contains { ($0["LSItemContentTypes"] as? [String])?.contains("net.daringfireball.markdown") == true })
        let fremd = fm.temporaryDirectory.appendingPathComponent("heft-fremd-\(getpid())")
        try? fm.createDirectory(at: fremd, withIntermediateDirectories: true)
        let readme = fremd.appendingPathComponent("README.md"), roh = Data("# Fremd\r\n\r\n* eins\r\n".utf8)
        try? roh.write(to: readme)
        let verweis = w.appendingPathComponent("Fach/Verweis.md")
        try? "[[README]]\n".write(to: verweis, atomically: true, encoding: .utf8)
        m.neuLesen(); m.tresorAuf()
        a.application(NSApp, open: [URL(string: "file:///gibt/es/nicht.txt")!, readme]); await t.warte(1)
        pruefe("Doppelklick öffnet fremde Seite, Menü geht zu", m.seite?.path == readme.path && m.text.contains("Fremd") && m.tresore.schritt == nil && m.modus != .graph)
        pruefe("nur ansehen ändert kein Byte", m.sichern() && (try? Data(contentsOf: readme)) == roh)
        pruefe("Vorlage der fremden Seite: ihr eigener Ordner", Formatvorlage.fach(fuer: readme).path == fremd.path)
        t.bild("fremd.png")
        if let tv = t.findeText(a.fenster.contentView!) { tv.insertText("NEU ", replacementRange: NSRange(location: 2, length: 0)) }
        await t.warte(0.3)
        let da = m.sichern() ? (try? String(contentsOf: readme, encoding: .utf8)) ?? "" : ""
        pruefe("Getipptes landet in der fremden Datei, Zeilenenden bleiben", da.hasPrefix("# NEU Fremd\r\n"))
        _ = m.umbenennen("LIESMICH")
        pruefe("fremde Seite umbenannt, Verweise im Tresor bleiben", m.seite?.lastPathComponent == "LIESMICH.md" && (try? String(contentsOf: verweis, encoding: .utf8)) == "[[README]]\n")
        let lang = fremd.appendingPathComponent("lang.markdown"); try? "# Lang\n".write(to: lang, atomically: true, encoding: .utf8)
        a.application(NSApp, open: [lang]); await t.warte(0.5)
        pruefe(".markdown ist eine Seite, kein Code", m.seite?.path == lang.path && m.code == nil)
        _ = m.umbenennen("kurz"); pruefe(".markdown behält seine Endung", m.seite?.lastPathComponent == "kurz.markdown")

        // Tresor: Menü, anlegen, wechseln. Ganz zuletzt, der Tresor des Tests ist danach ein anderer.
        let vorher = UserDefaults.standard.string(forKey: "wurzel"), listeVorher = UserDefaults.standard.stringArray(forKey: "tresore")
        m.oeffne(w.appendingPathComponent("Fach/Alpha.md")); await t.warte(0.5)
        m.tresorAuf(); await t.warte(1); t.bild("tresor-liste.png")
        pruefe("Liste kennt den offenen Tresor", m.tresore.liste.map(\.lastPathComponent) == [w.lastPathComponent])
        _ = a.esc(53, []); pruefe("Esc schließt das Menü", m.tresore.schritt == nil)
        a.neuerTresor(); m.tresore.ort = fremd; await t.warte(1); t.bild("tresor-neu.png")
        m.tresorAnlegen(); pruefe("ohne Namen: Meldung statt Ordner", m.tresore.meldung != nil && m.tresore.n == 1)
        m.tresore.name = "a/b"; m.tresorAnlegen(); pruefe("verbotenes Zeichen gemeldet", m.tresore.meldung != nil && Tresor.wurzel.path == w.path)
        try? fm.createDirectory(at: fremd.appendingPathComponent("Da"), withIntermediateDirectories: true)
        m.tresore.name = "Da"; m.tresorAnlegen(); await t.warte(1); t.bild("tresor-fehler.png")
        pruefe("vorhandener Ordner wird nicht übernommen", m.tresore.meldung != nil && Tresor.wurzel.path == w.path)
        m.tresore.name = " Uni "; pruefe("Tippen nimmt die Meldung weg", m.tresore.meldung == nil)
        m.tresorAnlegen(); await t.warte(1); t.bild("tresor-leer.png")
        let uni = fremd.appendingPathComponent("Uni")
        pruefe("neuer Tresor offen und wirklich leer", Tresor.wurzel.path == uni.path && m.seite == nil && m.baum.isEmpty && (try? fm.contentsOfDirectory(atPath: uni.path)) == [] && m.tresore.schritt == nil)
        pruefe("zurück zum alten Tresor", m.wechsleTresor(w) && m.baum.contains { $0.name == "Fach" } && m.tresore.liste.count == 2)
        m.tresorAuf(); UI.s.setze(hell: true, fenster: a.fenster, animiert: false); await t.warte(1); t.bild("tresor-hell.png"); UI.s.setze(hell: false, fenster: a.fenster, animiert: false); m.tresorZu()
        try? fm.removeItem(at: uni)
        pruefe("verschwundener Tresor: Meldung, kein Wechsel", !m.wechsleTresor(uni) && m.meldung != nil && Tresor.wurzel.path == w.path && m.tresore.liste.count == 1)
        pruefe("Einstellungen des Nutzers unberührt", UserDefaults.standard.string(forKey: "wurzel") == vorher && UserDefaults.standard.stringArray(forKey: "tresore") == listeVorher)
        try? fm.removeItem(at: fremd)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
