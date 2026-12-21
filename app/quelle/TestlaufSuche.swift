// HEFT_TEST=suche: Wegwerf-Tresor mit 3 Ordnern / 10 Seiten, Rangfolge, Umlaute, Öffnen an der Fundstelle, suche.png.
// Immer mit HEFT_ROOT=$(mktemp -d) starten.
import AppKit

enum TestlaufSuche {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "suche" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        let fm = FileManager.default
        let w = Tresor.wurzel
        let dateien: [(String, String)] = [
            ("Biologie/Zelle.md", "---\ntitel: Zelle\nfach: Bio\n---\n# Zelle\nDer Kern steuert alles.\n"),
            ("Biologie/Stoffwechsel.md", "# Stoffwechsel\n\nIn der **Zelle** läuft die Atmung ab.\n\nWasser ist wichtig.\n"),
            ("Biologie/Genetik.md", "# Genetik\n- Mendel und die zelle als Einheit\n"),
            ("Mathe/Übung 1.md", "# Übung 1\nBruchrechnen und Wasserstand.\n"),
            ("Mathe/Analysis.md", "---\nfach: Mathe\n---\n# Analysis\nGrenzwerte, Ableitung, Wasserfall-Beispiel.\n"),
            ("Mathe/Algebra.md", "# Algebra\n> Gleichungen lösen, `x = 2`.\n"),
            ("Chemie/Wasser.md", "# Wasser\nH2O ist die Formel.\n"),
            ("Chemie/Salze.md", "# Salze\nNatriumchlorid löst sich in Wasser.\n"),
            ("Chemie/Säuren.md", "# Säuren\nSalzsäure ist stark.\n"),
            ("Chemie/Notiz.md", "---\ntitel: Zelle im Kopf\n---\nNur im Kopf steht es.\n"),
        ]
        for (p, c) in dateien {
            let u = w.appendingPathComponent(p)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? c.write(to: u, atomically: true, encoding: .utf8)
        }
        try? fm.createDirectory(at: w.appendingPathComponent("Chemie/node_modules"), withIntermediateDirectories: true)
        try? "Zelle versteckt".write(to: w.appendingPathComponent("Chemie/node_modules/x.md"), atomically: true, encoding: .utf8)
        a.heft.neuLesen()
        guard let k = t.suche(a.heft.baum, "Algebra") else { print("FEHLER keine Seite"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)

        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        Suche.zeige(a)
        pruefe("Overlay offen", Suche.offen)
        _ = await t.bis(3) { Suche.seiten.count >= 11 }
        pruefe("10 Seiten + Beispielseite gelesen (node_modules/ ignoriert)", Suche.seiten.count == 11 && !Suche.seiten.contains { $0.name == "x" })
        Suche.setze("")
        pruefe("leer: zuletzt geöffnet (Algebra)", Suche.funde.map(\.name) == ["Algebra"])

        Suche.setze("zelle")
        let n = Suche.funde.map(\.name)
        print(n)
        pruefe("Name vor Inhalt", n.first == "Zelle" && Set(n.dropFirst()) == ["Stoffwechsel", "Genetik"] && n.count == 3)
        pruefe("Kopf (Front Matter) wird ignoriert", !n.contains("Notiz"))
        pruefe("Groß/klein egal", Suche.finde("ZELLE", in: Suche.seiten, zuletzt: []).map(\.name) == n)
        let ub = Suche.finde("Ubung", in: Suche.seiten, zuletzt: []).map(\.name)
        pruefe("\"Ubung\" findet \"Übung 1\"", ub == ["Übung 1"])
        pruefe("\"saure\" findet Säuren, \"salz\" Name vor Inhalt", Suche.finde("salz", in: Suche.seiten, zuletzt: []).map(\.name) == ["Salze", "Säuren"])
        let wa = Suche.finde("wasser", in: Suche.seiten, zuletzt: [])
        pruefe("Wasser: Name zuerst, dann Inhalt (max 30)", wa.first?.name == "Wasser" && wa.count == 5)
        let s = Suche.funde.last!.ausschnitt?.string ?? ""
        pruefe("Ausschnitt ohne Markdown-Zeichen", !s.contains("*") && !s.contains("- ") && s.lowercased().contains("zelle"))
        pruefe("Ordner als Pfad", Suche.funde.first?.pfad == "Biologie")

        Suche.setze("atmung")
        pruefe("Volltreffer Stoffwechsel", Suche.funde.map(\.name) == ["Stoffwechsel"])
        Suche.bewege(1)
        pruefe("Pfeil wählt (Ring bei 1 Treffer)", Suche.wahl == 0)
        await t.warte(0.3)
        Suche.setze("zelle")
        Suche.bewege(1)
        await t.warte(0.2)
        t.bild("suche.png")
        // NSHostingView zeichnet beim Bildabzug fremde Unteransichten nicht mit: Overlay einzeln abziehen und aufs Fensterbild legen.
        if let o = Suche.overlay, let cv = a.fenster.contentView, let rep = o.bitmapImageRepForCachingDisplay(in: o.bounds), let basis = NSBitmapImageRep(data: try! Data(contentsOf: t.out.appendingPathComponent("suche.png"))) {
            o.cacheDisplay(in: o.bounds, to: rep)
            let sc = CGFloat(basis.pixelsWide) / cv.bounds.width
            let ziel = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: basis.pixelsWide, pixelsHigh: basis.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: ziel)
            NSImage(data: basis.representation(using: .png, properties: [:])!)!.draw(in: NSRect(x: 0, y: 0, width: basis.pixelsWide, height: basis.pixelsHigh))
            let ov = NSImage(size: o.bounds.size); ov.addRepresentation(rep)
            let y = cv.isFlipped ? cv.bounds.height - o.frame.maxY : o.frame.minY
            ov.draw(in: NSRect(x: o.frame.minX * sc, y: y * sc, width: o.frame.width * sc, height: o.frame.height * sc))
            NSGraphicsContext.restoreGraphicsState()
            try? ziel.representation(using: .png, properties: [:])?.write(to: t.out.appendingPathComponent("suche.png"))
        }
        Suche.bewege(-1)
        pruefe("Pfeil hoch zurück", Suche.wahl == 0)
        Suche.setze("atmung")
        await Suche.bestaetige()
        pruefe("Overlay zu", !Suche.offen)
        guard let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Textansicht"); exit(1) }
        let r = tv.selectedRange()
        pruefe("Seite offen: Stoffwechsel", a.heft.seite?.lastPathComponent == "Stoffwechsel.md")
        pruefe("Auswahl = Fundstelle \"Atmung\"", (tv.string as NSString).substring(with: r).lowercased() == "atmung" && r.length == 6)

        Suche.zeige(a); Suche.setze("kern")
        await Suche.bestaetige()
        let r2 = t.findeText(a.fenster.contentView!)!.selectedRange()
        pruefe("Datei mit Kopf: Fundstelle stimmt", a.heft.seite?.lastPathComponent == "Zelle.md" && (tv.string as NSString).substring(with: r2).lowercased() == "kern")
        Suche.zeige(a); Suche.schliesse()
        pruefe("Esc/Schließen", !Suche.offen)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
