// HEFT_TEST=vorlage (mit HEFT_ROOT=Wegwerf-Tresor): Panel-Logik ohne Klicks, TOML-Inhalt, Kern setzt anders, Bild vorlage.png.
import SwiftUI
import AppKit

enum TestlaufVorlage {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "vorlage" else { return false }
        let t = Testlauf(a), fm = FileManager.default
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite") else { print("FEHLER keine Seite"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        let md = k.url, toml = md.deletingLastPathComponent().appendingPathComponent("formatvorlage.toml")
        pruefe("Vorlage der Seite gefunden", Formatvorlage.finde(fuer: md)?.resolvingSymlinksInPath() == toml.resolvingSymlinksInPath())
        // eigene Zeilen: Kommentar und unbekannter Abschnitt müssen das Speichern überleben
        let orig = (try? String(contentsOf: toml, encoding: .utf8)) ?? ""
        try? (orig + "\n# meine Notiz\n[extra]\nfoo = 1\n").write(to: toml, atomically: true, encoding: .utf8)
        func kern(_ md: URL, _ n: String) -> (seiten: Int, y: Double, abstand: Double) {
            let r = Kern.rufe(["seiten", md.path, t.out.appendingPathComponent(n).path])
            let b = (r["bloecke"] as? [[String: Any]]) ?? []
            return ((r["seiten"] as? Int) ?? -1, (b.last?["y1"] as? Double) ?? -1, (r["zeilenabstand"] as? Double) ?? -1)
        }
        try? fm.createDirectory(at: t.out.appendingPathComponent("v0"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: t.out.appendingPathComponent("v1"), withIntermediateDirectories: true)
        let vorher = kern(md, "v0")
        var w = Formatvorlage.werte(fuer: md)
        pruefe("gelesen: Zeilenabstand 1,5 und Rand links 2,5", w.zeilenabstand == 1.5 && w.links == 2.5)
        w.zeilenabstand = 2.0; w.links = 4.0
        a.heft.modus = .seiten
        _ = await t.bis(15) { !a.heft.vorschau.bilder.isEmpty }
        do { try Formatvorlage.anwende(w, a.heft) } catch { pruefe("Speichern: \(error)", false) }
        let neu = (try? String(contentsOf: toml, encoding: .utf8)) ?? ""
        pruefe("zeilenabstand = 2 mit Kommentar", neu.contains("zeilenabstand = 2") && neu.contains("# spacing line 360 auto"))
        pruefe("rand_links = \"4cm\" mit Kommentar", neu.contains("rand_links = \"4cm\"") && neu.contains("# left 1418"))
        pruefe("Rand oben und Kopfkommentar unverändert", neu.contains("rand_oben = \"2cm\"") && neu.hasPrefix("# Werte aus"))
        pruefe("Notiz und unbekannter Schlüssel erhalten", neu.contains("# meine Notiz") && neu.contains("[extra]\nfoo = 1"))
        pruefe("nur zwei Zeilen geändert", zip(orig.components(separatedBy: "\n"), neu.components(separatedBy: "\n")).filter { $0 != $1 }.count == 2)
        let nachher = kern(md, "v1")
        print("Kern vorher \(vorher), nachher \(nachher)")
        pruefe("Kern setzt anders (Zeilenabstand, Blockposition)", nachher.abstand == 2.0 && vorher.abstand == 1.5 && (nachher.y != vorher.y || nachher.seiten != vorher.seiten))
        pruefe("Vorschau neu mit Zeilenabstand 2", await t.bis(10) { a.heft.vorschau.zeilenabstand == 2.0 })
        // Fach ohne Vorlage: neue Datei im Fach-Ordner
        let fach = Tresor.wurzel.appendingPathComponent("Mathe/Algebra")
        try? fm.createDirectory(at: fach, withIntermediateDirectories: true)
        let m2 = fach.appendingPathComponent("a.md")
        try? "# Titel\n\nText.\n".write(to: m2, atomically: true, encoding: .utf8)
        pruefe("Fach ohne Vorlage: keine gefunden, Hinweis nennt Mathe", Formatvorlage.finde(fuer: m2) == nil && Formatvorlage.geltung(fuer: m2) == ("Mathe", true))
        var w2 = Formatvorlage.werte(fuer: m2); w2.oben = 3; w2.kopf = "Mathe \"3A\""
        let z = try? Formatvorlage.speichere(w2, fuer: m2)
        pruefe("neue formatvorlage.toml im Fach (nicht im Unterordner)", z?.deletingLastPathComponent().lastPathComponent == "Mathe" && fm.fileExists(atPath: Tresor.wurzel.appendingPathComponent("Mathe/formatvorlage.toml").path))
        pruefe("neue Datei lesbar zurück", Formatvorlage.werte(fuer: m2).oben == 3 && Formatvorlage.werte(fuer: m2).kopf == "Mathe \"3A\"")
        pruefe("Kern akzeptiert die neue Datei", kern(m2, "v1").seiten >= 1)
        // Fremde Schreibweisen: Windows-Zeilenenden, `seite.rand_oben`, `seite = { … }`, leere Datei
        let mt = Tresor.wurzel.appendingPathComponent("Mathe/formatvorlage.toml")
        func setz(_ s: String) { try? Data(s.utf8).write(to: mt) }
        setz("[text]\r\nblocksatz = true\r\nsilbentrennung = true\r\nzeilenabstand = 2\r\n")
        let cr = Formatvorlage.werte(fuer: m2)
        pruefe("Windows-Zeilenenden: Werte stimmen", cr.blocksatz && cr.silbentrennung && cr.zeilenabstand == 2)
        pruefe("Unvollständige Vorlage: Kern setzt trotzdem", kern(m2, "v1").abstand == 2)
        setz("seite.rand_oben = \"2cm\"\ntext.groesse = \"12pt\"\n")
        var p = Formatvorlage.werte(fuer: m2); p.oben = 5; p.links = 3; p.zeilenabstand = 1; _ = try? Formatvorlage.speichere(p, fuer: m2)
        let pn = Formatvorlage.werte(fuer: m2)
        pruefe("Punktschreibweise: geändert, Kern akzeptiert", pn.oben == 5 && pn.links == 3 && kern(m2, "v1").abstand == 1)
        let inl = "seite = { rand_oben = \"2cm\" }\n"; setz(inl); p.oben = 6
        let abgelehnt = (try? Formatvorlage.speichere(p, fuer: m2)) == nil
        pruefe("{ … }: abgelehnt, Datei unverändert", abgelehnt && (try? String(contentsOf: mt, encoding: .utf8)) == inl)
        setz(""); var g = Formatvorlage.werte(fuer: m2); g.links = -3; g.groesse = 0; _ = try? Formatvorlage.speichere(g, fuer: m2)
        let gn = Formatvorlage.werte(fuer: m2)
        pruefe("Unsinnige Zahlen begrenzt, leere Datei repariert", gn.links == 0 && gn.groesse == 4 && kern(m2, "v1").seiten >= 1)
        // Bild mit offenem Panel
        a.heft.modus = .schreiben
        await t.warte(0.5)
        let host = NSHostingView(rootView: FormatvorlagePanel(m: a.heft))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .darkAqua); win.contentView = host
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: t.out.appendingPathComponent("vorlage.png"))
        }
        // Word-Vorlage (HEFT_DOCX=<datei.docx>): neuer Ordner, übernommene Formatierung, leere Seite offen, Kern setzt sie.
        if let d = ProcessInfo.processInfo.environment["HEFT_DOCX"] {
            let docx = URL(fileURLWithPath: d), name = docx.deletingPathExtension().lastPathComponent
            try? fm.createDirectory(at: t.out.appendingPathComponent("word"), withIntermediateDirectories: true)
            await a.heft.wordVorlage(docx)
            let neu = Tresor.wurzel.appendingPathComponent(name)
            let w = (try? String(contentsOf: neu.appendingPathComponent("formatvorlage.toml"), encoding: .utf8)) ?? ""
            pruefe("Word: Ordner und Vorlage angelegt", w.contains("[seite]") && w.contains("rand_rechts"))
            pruefe("Word: leere Seite offen", a.heft.seite?.lastPathComponent == "Unbenannt.md" && a.heft.seite?.deletingLastPathComponent().lastPathComponent == name && a.heft.text.isEmpty)
            if let tv = t.findeText(a.fenster.contentView!) {
                print("Word: tippe 1"); fflush(stdout); tv.insertText("# Textinterpretation\n\nBei dem vorliegenden Text handelt es sich um eine Kurzgeschichte.", replacementRange: NSRange(location: 0, length: 0))
                print("Word: tippe 2"); fflush(stdout); tv.insertText("\n\n# Titel", replacementRange: tv.selectedRange())
                await t.warte(0.5); pruefe("Word: Tippen in die neue Seite", a.heft.text.contains("Kurzgeschichte"))
            }
            try? "# Test\n\nText.".write(to: neu.appendingPathComponent("Probe.md"), atomically: true, encoding: .utf8)
            pruefe("Word: Kern setzt mit der Vorlage", kern(neu.appendingPathComponent("Probe.md"), "word").seiten == 1)
            await a.heft.wordVorlage(URL(fileURLWithPath: "/etc/hosts"))
            pruefe("Word: kaputte Datei meldet Fehler, kein Ordner", a.heft.meldung != nil && !fm.fileExists(atPath: Tresor.wurzel.appendingPathComponent("hosts").path))
        }
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
