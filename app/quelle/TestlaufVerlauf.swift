// HEFT_TEST=verlauf: Git-Verlauf im Wegwerf-Tresor (HEFT_ROOT=$(mktemp -d)): Version sichern (mit git init), Verlauf, Vergleich, Wiederherstellen + Undo, automatisch; verlauf.png.
// Git-Identität nur per -c, die globale Konfiguration bleibt unberührt.
import AppKit

enum TestlaufVerlauf {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "verlauf" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); fflush(stdout); if !b { ok = false } }
        Git.extra = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"]
        Git.autoSekunden = 1
        let w = Tresor.wurzel
        let datei = w.appendingPathComponent("Verlaufsseite.md")
        try? "# Verlauf\nzeile eins\nzeile zwei\n".write(to: datei, atomically: true, encoding: .utf8)
        a.heft.neuLesen()
        a.heft.oeffne(datei)
        await t.warte(0.6)
        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }

        pruefe("Vergleich rein: weg/neu/gleich", Git.vergleich(alt: "a\nb\nc", neu: "a\nx\nc").map(\.art) == [.gleich, .weg, .neu, .gleich])
        pruefe("Verfügbar", Git.verfuegbar)
        a.heft.verlauf = true
        a.heft.verlaufModell.laden(a.heft)
        pruefe("kein Repo: Hinweis statt Absturz", a.heft.verlaufModell.hinweis != nil && !Git.istRepo(w))
        a.heft.verlauf = false

        var gefragt = false
        Git.frage = { _, _ in gefragt = true; return true }
        Git.versionSichern(a.heft)
        pruefe("Rückfrage Repo anlegen, Repo da", gefragt && Git.istRepo(w))
        pruefe("erste Version gesichert", Git.versionen(datei).count == 1 && a.heft.meldung == T("Version gesichert.", "Version saved."))
        Git.versionSichern(a.heft)
        pruefe("ohne Änderung: keine zweite Version", Git.versionen(datei).count == 1 && a.heft.meldung == T("Keine Änderungen zu sichern.", "No changes to save."))

        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("zeile drei\n", replacementRange: tv.selectedRange())
        await t.warte(0.3)
        Git.versionSichern(a.heft)
        let vs = Git.versionen(datei)
        pruefe("zweite Version, Nachricht \"Heft: …\"", vs.count == 2 && vs[0].nachricht.hasPrefix("Heft: "))

        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("ungesichert\n", replacementRange: tv.selectedRange())
        a.heft.verlauf = true
        a.heft.verlaufModell.laden(a.heft)
        let v = a.heft.verlaufModell
        pruefe("Verlauf: 2 Versionen, neueste gewählt", v.versionen.count == 2 && v.wahl == 0)
        pruefe("Vergleich neueste gegen jetzt: nur \"ungesichert\" neu", v.zeilen.filter { $0.art == .neu }.map(\.text) == ["ungesichert"] && !v.zeilen.contains { $0.art == .weg })
        v.waehle(1, a.heft)
        pruefe("alte Version: gewählt, Text ohne \"zeile drei\"", v.alt == "# Verlauf\nzeile eins\nzeile zwei\n")
        pruefe("Vergleich alt gegen jetzt: zwei neue Zeilen", v.zeilen.filter { $0.art == .neu }.map(\.text) == ["zeile drei", "ungesichert"])
        await t.warte(1.0)
        t.bild("verlauf.png")

        a.heft.verlauf = false

        Git.autoTest = true
        let n = Git.versionen(datei).count
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.insertText("auto\n", replacementRange: tv.selectedRange())
        await t.warte(3.0)
        pruefe("Automatisch: Commit nach Ruhe", Git.versionen(datei).count == n + 1)
        a.heft.verlauf = true; a.heft.verlaufModell.laden(a.heft); a.heft.verlaufModell.waehle(a.heft.verlaufModell.versionen.count - 1, a.heft)
        Git.autoTest = false
        tv.insertText("nichts\n", replacementRange: tv.selectedRange())
        await t.warte(3.0)
        pruefe("Schalter aus: kein Commit", Git.versionen(datei).count == n + 1)
        let um = tv.undoManager!   // headless läuft kein Ereigniszyklus: Gruppen von Hand
        while um.groupingLevel > 0 { um.endUndoGrouping() }; um.groupsByEvent = false; um.beginUndoGrouping(); um.endUndoGrouping(); um.beginUndoGrouping()
        let vorher = tv.string
        v.herstellen(a.heft)
        pruefe("Wiederherstellen setzt den Text", tv.string == "# Verlauf\nzeile eins\nzeile zwei\n")
        pruefe("Heft-Text stimmt mit dem Editor", a.heft.text == tv.string)
        await t.warte(0.2)
        um.endUndoGrouping(); um.undo(); um.groupsByEvent = true
        pruefe("Undo bringt den Text zurück", tv.string == vorher)
        await t.warte(2.0)

        // Eigenes Repo, Notizen in einem Unterordner
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent("heft-verlauf-\(getpid())"), notizen = repo.appendingPathComponent("notizen")
        try? FileManager.default.createDirectory(at: notizen, withIntermediateDirectories: true)
        func git(_ a: String...) -> String { Git.lauf(a, in: repo).out }
        func schreib(_ n: String, _ s: String) { try? s.write(to: repo.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        _ = git("init", "-q", "-b", "main")
        schreib("notizen/Was1.md", "fremd\n"); _ = Git.sichere(notizen)
        schreib("notizen/Was?.md", "eigen\n"); _ = Git.sichere(notizen)
        pruefe("Verlauf von \"Was?.md\": nur die eigene Seite", Git.versionen(notizen.appendingPathComponent("Was?.md")).map(\.pfad) == ["notizen/Was?.md"])
        // Kopie einer Seite: nur eigene Versionen. Umbenannt: die alten bleiben
        let lang = (1...9).map { "zeile \($0)\n" }.joined()
        schreib("notizen/Vorbild.md", lang); _ = Git.sichere(notizen); schreib("notizen/Vorbild.md", lang + "mehr\n"); _ = Git.sichere(notizen)
        schreib("notizen/Kopie.md", lang + "mehr\n"); _ = Git.sichere(notizen); schreib("notizen/Kopie.md", lang + "anders\n"); _ = Git.sichere(notizen)
        pruefe("Kopie zeigt nur eigene Versionen", Git.versionen(notizen.appendingPathComponent("Kopie.md")).map(\.pfad) == ["notizen/Kopie.md", "notizen/Kopie.md"])
        try? FileManager.default.moveItem(at: notizen.appendingPathComponent("Vorbild.md"), to: notizen.appendingPathComponent("Umbenannt.md")); _ = Git.sichere(notizen)
        pruefe("Umbenannt behält alte Versionen", Git.versionen(notizen.appendingPathComponent("Umbenannt.md")).map(\.pfad) == ["notizen/Umbenannt.md", "notizen/Vorbild.md", "notizen/Vorbild.md"])
        for n in ["Kopie.md", "Umbenannt.md"] { try? FileManager.default.removeItem(at: notizen.appendingPathComponent(n)) }
        // Von .gitignore ausgeschlossen: gesagt, nicht verschwiegen
        schreib("notizen/.gitignore", "Geheim.md\nweg/\n"); schreib("notizen/Geheim.md", "x\n")
        let geheim = notizen.appendingPathComponent("Geheim.md"), weg = notizen.appendingPathComponent("weg")
        let g1 = Git.sichere(notizen, offen: geheim)
        pruefe("Ignorierte Seite: gilt nicht als gesichert", !g1.ok && g1.text.contains(".gitignore") && Git.ignoriert(geheim) && !Git.ignoriert(notizen.appendingPathComponent("Was?.md")))
        try? FileManager.default.createDirectory(at: weg, withIntermediateDirectories: true); schreib("notizen/weg/S.md", "y\n")
        let g2 = Git.sichere(weg)
        pruefe("Ignorierter Tresor: klare Meldung", !g2.ok && g2.text.contains(".gitignore"))
        _ = Git.lauf(["init", "-q", "-b", "main"], in: weg)
        pruefe("Ignorierter Tresor mit eigenem Git: gesichert", Git.sichere(weg, offen: weg.appendingPathComponent("S.md")).ok && Git.versionen(weg.appendingPathComponent("S.md")).count == 1)
        for u in [geheim, weg, notizen.appendingPathComponent(".gitignore")] { try? FileManager.default.removeItem(at: u) }; _ = Git.sichere(notizen)
        schreib("code.c", "int x;\n"); _ = git("add", "code.c")
        schreib("notizen/Was1.md", "neu\n"); _ = Git.sichere(notizen)
        pruefe("Vorgemerktes außerhalb bleibt vorgemerkt", git("show", "--name-only", "--format=", "HEAD") == "notizen/Was1.md\n" && git("diff", "--cached", "--name-only") == "code.c\n")
        _ = git("commit", "-q", "-m", "code")
        try? FileManager.default.removeItem(at: notizen.appendingPathComponent("Was?.md")); _ = Git.sichere(notizen)
        pruefe("Gelöschte Seite wird gesichert", git("status", "--porcelain").isEmpty && git("ls-files", "notizen") == "notizen/Was1.md\n")
        var kopf = git("rev-parse", "HEAD")
        _ = git("checkout", "-q", "--detach"); schreib("notizen/Was1.md", "alt\n")
        pruefe("Kein Branch: nicht gesichert, mit Meldung", Git.sichere(notizen).text.hasPrefix(T("Nicht gesichert", "Not saved")) && git("rev-parse", "HEAD") == kopf)
        _ = git("stash", "-q"); _ = git("checkout", "-q", "main"); _ = git("checkout", "-q", "-b", "b")
        schreib("notizen/Was1.md", "von b\n"); _ = Git.sichere(notizen); _ = git("checkout", "-q", "main")
        schreib("notizen/Was1.md", "von main\n"); _ = Git.sichere(notizen); kopf = git("rev-parse", "HEAD")
        for (name, befehl) in [("Merge", ["merge", "b"]), ("Rebase", ["rebase", "b"]), ("Stash", ["stash", "pop"])] {
            _ = Git.lauf(befehl, in: repo)
            let vor = git("rev-parse", "HEAD"), m = Git.sichere(notizen).text
            pruefe("\(name)-Konflikt: nicht gesichert, Konflikt bleibt offen", m.contains("Merge") || m.contains("merge") ? git("rev-parse", "HEAD") == vor && !git("ls-files", "-u").isEmpty : false)
            if name != "Stash" { _ = git(name.lowercased(), "--abort") }
            pruefe("\(name): main unverändert", git("rev-parse", "main") == kopf)
        }
        // Ordner mit eigenem Git im Tresor: wird genannt, macht das Sichern nicht kaputt
        _ = git("reset", "-q", "--hard")
        let lab = notizen.appendingPathComponent("lab1")
        try? FileManager.default.createDirectory(at: lab, withIntermediateDirectories: true)
        _ = Git.lauf(["init", "-q", "-b", "main"], in: lab); schreib("notizen/lab1/README.md", "a\n")
        var s = Git.sichere(notizen)
        pruefe("Eigenes Git ohne Commit: Fehler nennt den Ordner", !s.ok && s.text.contains("lab1"))
        _ = Git.sichere(lab)
        s = Git.sichere(notizen, offen: notizen.appendingPathComponent("Was1.md"))
        pruefe("Eigenes Git: gesichert, Ordner genannt", s.ok && s.text.hasPrefix(T("Version gesichert.", "Version saved.")) && s.text.contains("lab1"))
        schreib("notizen/lab1/README.md", "b\n")
        s = Git.sichere(notizen)
        pruefe("Änderung nur im eigenen Git: keine Fehlermeldung", s.ok && s.text.hasPrefix(T("Keine Änderungen", "No changes")))
        schreib("notizen/Was1.md", "weiter\n")
        s = Git.sichere(notizen, offen: lab.appendingPathComponent("README.md"))
        pruefe("Offene Seite im eigenen Git: gilt nicht als gesichert, Rest schon", !s.ok && s.text.contains("lab1") && git("show", "HEAD:notizen/Was1.md") == "weiter\n")
        // Automatisch: Fehler werden gezeigt
        um.beginUndoGrouping()   // headless öffnet kein Ereignis die Gruppe, Tippen würfe eine Ausnahme
        let sperrdatei = w.appendingPathComponent(".git/index.lock")
        try? Data().write(to: sperrdatei); a.heft.meldung = nil; Git.autoTest = true
        tv.insertText("gesperrt\n", replacementRange: tv.selectedRange()); await t.warte(3.0)
        pruefe("Automatisch gescheitert: Meldung", a.heft.meldung?.contains("index.lock") == true)
        try? FileManager.default.removeItem(at: w.appendingPathComponent(".git")); a.heft.meldung = nil
        tv.insertText("ohne Repo\n", replacementRange: tv.selectedRange()); await t.warte(3.0)
        pruefe("Automatisch ohne Repo: Meldung", a.heft.meldung?.contains("⌘⇧S") == true)
        Git.autoTest = false
        try? FileManager.default.removeItem(at: repo)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
