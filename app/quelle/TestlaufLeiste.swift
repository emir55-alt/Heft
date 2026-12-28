// HEFT_TEST=leiste: zwei Ebenen, Ziel, Blatt (nichts überschreiben, kein Text geht verloren), kurze Namen. Wegwerf-Tresor.
import AppKit

enum TestlaufLeiste {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "leiste" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool, _ ist: @autoclosure () -> String = "") { print((b ? "OK    " : "FEHLER ") + s + (b ? "" : "   ist: " + ist())); if !b { ok = false }; fflush(stdout) }
        let t = Testlauf(a), m = a.heft, fm = FileManager.default, w = Tresor.wurzel, f = a.fenster!
        func lege(_ p: String, _ inhalt: String = "x\n") {
            let u = w.appendingPathComponent(p)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? inhalt.write(to: u, atomically: true, encoding: .utf8)
        }
        func lies(_ p: String) -> String? { try? String(contentsOf: w.appendingPathComponent(p), encoding: .utf8) }
        let lab = "Biologie/kurs-gruppe-lab01-zellen-alex"
        lege("Biologie/Blatt.md", "bleibt\n"); lege("Biologie/Zweite.md"); lege("Biologie/skript.py")
        lege(lab + "/Notiz.md"); lege(lab + "/main.py"); lege(lab + "/src/a.py")
        lege("Biologie/kurs-gruppe-lab02-erbgut-alex/Protokoll.md"); lege("Biologie/kurs-gruppe-kurs-gruppe-lab03-enzyme-alex/x.py")
        lege("Chemie/nur.py"); lege("Lose.md")
        try? fm.createDirectory(at: w.appendingPathComponent("Leer"), withIntermediateDirectories: true)
        m.neuLesen(); await t.warte(0.8)
        let zahl = { (n: String) in m.baum.first { $0.name == n }?.seiten ?? -1 }

        pruefe("Zahl nur .md", zahl("Biologie") == 4 && zahl("Chemie") == 0, "\(zahl("Biologie")) / \(zahl("Chemie"))")
        pruefe("Fach ohne Seiten steht bei den leeren", m.faecher.leer.map(\.name).contains("Chemie") && m.faecher.voll.map(\.name).contains("Biologie"))
        pruefe("Start: Übersicht, nichts aufgeklappt, Blatt zu", m.fachOffen == nil && m.aufgeklappt.isEmpty && m.blattTitel == nil)
        m.oeffneFach("Biologie")
        pruefe("Fach öffnen: Ziel folgt", m.fachOffen == "Biologie" && m.ziel == "Biologie")
        pruefe("Esc: zurück zur Übersicht", a.esc(53, []) && m.fachOffen == nil && m.ziel == "Biologie", "\(m.fachOffen ?? "nil")")
        m.oeffne(w.appendingPathComponent("Lose.md"))
        pruefe("Ziel folgt offener Seite ohne Fach", m.ziel == "" && m.fachOffen == nil)
        m.oeffne(w.appendingPathComponent(lab + "/Notiz.md"))
        pruefe("Ziel folgt der Seite in ihr Fach, Ordner aufgeklappt", m.ziel == "Biologie" && m.aufgeklappt.contains(lab), "\(m.ziel) \(m.aufgeklappt)")
        let inhalt = Heft.inhalt(m.kinder(lab) ?? [], alleOrdner: false)
        pruefe("Ordner nur mit Skripten zählt zu den weiteren Dateien", inhalt.seiten.map(\.name) == ["Notiz"] && inhalt.ordner.isEmpty && inhalt.dateien.map(\.name).sorted() == ["main.py", "src/a.py"], "\(inhalt.dateien.map(\.name))")

        // Kurze Namen
        let namen = ["kurs-gruppe-lab01-zellen-alex", "kurs-gruppe-lab02-erbgut-alex", "kurs-gruppe-kurs-gruppe-lab03-enzyme-alex"]
        pruefe("Gemeinsames fällt weg", Heft.kurzNamen(namen) == ["Lab 01 zellen", "Lab 02 erbgut", "Lab 03 enzyme"], "\(Heft.kurzNamen(namen))")
        pruefe("Doppelte bleiben ganz", Heft.kurzNamen(["kurs-Teil", "kurs-teil", "kurs-neu"]) == ["kurs-Teil", "kurs-teil", "Neu"], "\(Heft.kurzNamen(["kurs-Teil", "kurs-teil", "kurs-neu"]))")
        pruefe("Leerer Rest bleibt ganz", Heft.kurzNamen(["kurs-a", "kurs-a-b"]) == ["kurs-a", "B"], "\(Heft.kurzNamen(["kurs-a", "kurs-a-b"]))")
        pruefe("Einzelner Name bleibt", Heft.kurzNamen(["mein-projekt", "Ordner"]) == ["mein-projekt", "Ordner"])
        pruefe("Ziel im Unterordner heißt Fach / Ordner", m.zielName(lab) == "Biologie / Lab 01 zellen", m.zielName(lab))

        // Blatt: genau am Ziel anlegen
        for (ziel, pfad) in [("Biologie", "Biologie/Neu.md"), (lab, lab + "/Neu.md"), ("", "Neu.md")] {
            m.neueSeite(in: ziel); m.blattTitel = "  Neu "
            pruefe("Anlegen in „\(ziel)“", m.blattAnlegen() && lies(pfad) == "" && m.blattTitel == nil && m.seite.map { Heft.rel($0) } == pfad && m.ziel == Heft.fach(ziel) && m.fachOffen == Heft.fach(ziel), m.blattMeldung ?? m.seite.map { Heft.rel($0) } ?? "-")
        }
        m.neueSeite(in: "Biologie")
        pruefe("Pfad im Blatt ist echt", m.blattPfad("Zelle") == w.lastPathComponent + "/Biologie/Zelle.md", m.blattPfad("Zelle"))
        let vorher = (try? fm.contentsOfDirectory(atPath: w.appendingPathComponent("Biologie").path))?.sorted()
        for (titel, was) in [("   ", "leer"), ("a/b", "Schrägstrich"), ("a:b", "Doppelpunkt"), (".x", "Punkt am Anfang"), ("BLATT", "Duplikat in anderer Schreibweise")] {
            m.blattTitel = titel; m.blattMeldung = nil
            pruefe("Abgelehnt: \(was)", !m.blattAnlegen() && m.blattMeldung != nil && m.blattTitel == titel)
        }
        pruefe("Vorhandene Datei unverändert, nichts Neues", lies("Biologie/Blatt.md") == "bleibt\n" && (try? fm.contentsOfDirectory(atPath: w.appendingPathComponent("Biologie").path))?.sorted() == vorher)
        m.blattTitel = "x"; m.blattMeldung = nil; m.zielWechseln(1)
        pruefe("↓ wechselt das Fach in der Reihenfolge der Übersicht", m.ziel == m.fachFolge[m.fachFolge.firstIndex(of: "Biologie")! + 1], m.ziel)
        m.zielWechseln(-1); pruefe("↑ zurück", m.ziel == "Biologie", m.ziel)
        pruefe("Esc schließt das Blatt", a.esc(53, []) && m.blattTitel == nil)

        // Ungesicherte Änderungen der offenen Seite
        m.oeffne(w.appendingPathComponent("Biologie/Blatt.md")); m.textGeaendert("bleibt\nnoch nicht gesichert\n")
        m.neueSeite(); m.blattTitel = "Danach"
        pruefe("Blatt sichert die offene Seite zuerst", m.blattAnlegen() && lies("Biologie/Blatt.md") == "bleibt\nnoch nicht gesichert\n" && lies("Biologie/Danach.md") == "")

        // Blättern im Fach, auch aus zugeklappten Projekten
        m.oeffne(w.appendingPathComponent("Biologie/Zweite.md")); m.aufgeklappt = []
        m.blaettere(1)
        pruefe("⌥⌘↓ geht in das zugeklappte Projekt", m.seite.map { Heft.rel($0) } == lab + "/Neu.md", m.seite.map { Heft.rel($0) } ?? "-")
        m.blaettere(-1)
        pruefe("⌥⌘↑ zurück", m.seite.map { Heft.rel($0) } == "Biologie/Zweite.md", m.seite.map { Heft.rel($0) } ?? "-")

        // Zuletzt ohne gelöschte Seiten
        let zuletzt = { m.zuletztSeiten().map { Heft.rel($0) } }
        pruefe("Zuletzt: höchstens 3, neueste zuerst", zuletzt().count == 3 && zuletzt().first == "Biologie/Zweite.md", "\(zuletzt())")
        m.loeschen(w.appendingPathComponent("Biologie/Zweite.md"))
        pruefe("Zuletzt ohne Gelöschte", !zuletzt().contains("Biologie/Zweite.md"), "\(zuletzt())")

        // Ohne offene Seite: Tippen öffnet das Blatt, nichts entsteht unbemerkt
        pruefe("keine Seite offen", m.seite == nil && m.blattTitel == nil)
        await t.warte(0.5)
        let anzahl = { m.baum.reduce(0) { $0 + $1.seiten } }, davor = anzahl()
        if let tv = t.findeText(f.contentView!) {
            f.makeFirstResponder(tv)
            tv.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            pruefe("Return ohne Seite legt nichts an", m.seite == nil && tv.string.isEmpty && m.blattTitel == nil)
            tv.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
            pruefe("Tippen ohne Seite öffnet das Blatt mit dem Zeichen", m.blattTitel == "Z" && m.seite == nil && tv.string.isEmpty, "\(m.blattTitel ?? "nil") „\(tv.string)“")
            await t.warte(0.6)
            let feld = (f.firstResponder as? NSTextView)?.delegate as? NSTextField
            pruefe("Titelfeld hat den Fokus, Zeichen bleibt", feld?.stringValue == "Z")
            (f.firstResponder as? NSTextView)?.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            await t.warte(0.2)
            pruefe("Weitertippen hängt an", m.blattTitel == "Zx", m.blattTitel ?? "nil")
        } else { pruefe("Textansicht da", false) }
        pruefe("Keine Datei entstanden", anzahl() == davor)
        m.blattZu()
        m.textGeaendert("Hallo ohne Seite\n")
        pruefe("textGeaendert ohne Seite verliert keinen Text", m.seite.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "Hallo ohne Seite\n" && m.seite.map { Heft.fach(Heft.rel($0.deletingLastPathComponent())) } == m.ziel)
        let erste = m.seite
        m.seite.map { _ = m.loeschen($0) }
        lege("Biologie/Unbenannt.md", "alt\n"); m.ziel = "Biologie"; m.textGeaendert("neu\n")
        pruefe("Netz überschreibt nichts", lies("Biologie/Unbenannt.md") == "alt\n" && lies("Biologie/Unbenannt 2.md") == "neu\n" && erste != nil)

        // Neuer Ordner
        m.fachOffen = nil
        pruefe("Neues Fach in der Übersicht", m.ordnerAnlegen("Physik", in: "") && m.ziel == "Physik")
        pruefe("Ordner im Fach", m.ordnerAnlegen("Optik", in: "Physik") && m.ziel == "Physik/Optik")
        pruefe("Ordnername geprüft", !m.ordnerAnlegen("physik", in: "") && !m.ordnerAnlegen("a/b", in: "") && !m.ordnerAnlegen(".x", in: ""))
        m.loeschen(w.appendingPathComponent("Physik"))
        pruefe("Verschwundener Ordner bleibt nicht Ziel", m.ziel.isEmpty, m.ziel)
        func stufe(_ b: CGFloat) -> Int { Werkzeugleiste.stufe(b, ordner: "Biologie", name: "Zellen und Gewebe") }
        let stufen = stride(from: CGFloat(300), through: 1100, by: 1).map(stufe)
        pruefe("Werkzeugleiste: eng ohne Pfad, weit ganz, dazwischen stetig", stufe(444) == 4 && stufe(1100) == 0 && Set(stufen).count == 5 && zip(stufen, stufen.dropFirst()).allSatisfy { $0 >= $1 }, "\(Set(stufen).sorted())")

        // Leiste ausblenden: der Text bekommt ihren Platz, das Blatt holt sie zurück
        let breite = { t.findeText(f.contentView!)?.enclosingScrollView?.bounds.width ?? 0 }
        m.blattZu(); UI.s.leisteZu = false; await t.warte(0.6)
        let mit = breite()
        a.leisteUmschalten(); await t.warte(0.6)
        pruefe("Leiste aus: Text bekommt den Platz", breite() == mit + 312, "\(mit) -> \(breite())"); t.bild("leiste-aus.png")
        m.neueSeite(); await t.warte(0.6)
        pruefe("Neue Seite: Leiste ist für das Blatt da", breite() == mit, "\(breite())")
        m.blattZu(); await t.warte(0.6)
        pruefe("Blatt zu: Leiste wieder aus", breite() == mit + 312, "\(breite())")
        m.neueSeite(); a.leisteUmschalten(); await t.warte(0.6)
        pruefe("Ausblenden schließt das Blatt mit", m.blattTitel == nil && breite() == mit + 312, "\(breite())")
        m.oeffneFach("Biologie"); await t.warte(0.6)
        pruefe("Fach öffnen holt die Leiste zurück", !UI.s.leisteZu && breite() == mit, "\(breite())"); t.bild("leiste-an.png")

        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
}
