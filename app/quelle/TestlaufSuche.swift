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
        pruefe("Begrenzung: dieselben ersten Treffer wie ohne", [1, 3].allSatisfy { k in Suche.finde("e", in: Suche.seiten, zuletzt: [], max: k).map(\.url) == Array(Suche.finde("e", in: Suche.seiten, zuletzt: [], max: 1000).prefix(k)).map(\.url) })
        let s = Suche.funde.last!.ausschnitt?.string ?? ""
        pruefe("Ausschnitt ohne Markdown-Zeichen", !s.contains("*") && !s.contains("- ") && s.lowercased().contains("zelle"))
        func aus(_ zeile: String, _ q: String) -> String { let t = zeile as NSString; return Suche.ausschnitt(t, t.range(of: q)).string }
        pruefe("Verweis im Ausschnitt: nur sein Text", aus("Siehe [[Bio/Zelle|Zelle]] und [[Bio/Kern|Kern]] heute", "heute") == "Siehe Zelle und Kern heute" && aus("Heute [[Bio/Zelle|die Zelle]]", "Heute") == "Heute die Zelle")
        pruefe("Treffer im Verweisziel: nur das Ziel", aus("Siehe [[Bio/Zelle|die Einheit]], ok", "Zelle") == "Siehe Bio/Zelle, ok")
        pruefe("Treffer mitten im Wort bleibt zusammen", aus("- Salzsäure | stark", "säure") == "Salzsäure  stark")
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
        await t.warte(1.5)   // Sichern läuft nach 1 s: der Text der vorigen Seite darf nie in der neuen Datei landen
        pruefe("Schneller Wechsel: Datei behält ihren Text", (try? String(contentsOf: Tresor.wurzel.appendingPathComponent("Biologie/Zelle.md"), encoding: .utf8))?.contains("Der Kern steuert alles.") == true)
        func menue(_ s: Selector) { for m in NSApp.mainMenu!.items.compactMap(\.submenu) { if let i = m.items.firstIndex(where: { $0.action == s }) { m.performActionForItem(at: i); return } } }
        Suche.zeige(a); menue(#selector(App.zeigeSeiten))
        pruefe("⌘2 bei offener Suche: Suche zu, Seiten da", !Suche.offen && a.heft.modus == .seiten)
        menue(#selector(App.zeigeSchreiben)); menue(#selector(App.sucheOeffnen)); let auf = Suche.offen; menue(#selector(App.sucheOeffnen))
        pruefe("⌘K öffnet und schließt weiter", auf && !Suche.offen)
        Suche.zeige(a); Suche.schliesse()
        pruefe("Esc/Schließen", !Suche.offen)

        // Umschalter, auch neben der Schrift. Das unsichtbare Fenster stellt mit sendEvent nichts zu, deshalb hitTest und direkter Aufruf
        func schieber(_ v: NSView) -> Schieber? { (v as? Schieber) ?? v.subviews.lazy.compactMap(schieber).first }
        await t.warte(0.6)
        guard let f = a.fenster, let sch = schieber(f.contentView!), sch.rahmen.count == 3, let rs = sch.rahmen[.schreiben], let rm = sch.rahmen[.seiten], let rg = sch.rahmen[.graph] else { print("FEHLER kein Schieber"); exit(1) }
        var getroffen: NSView?
        func maus(_ typ: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let p = sch.convert(NSPoint(x: x + Schieber.rand, y: y), to: nil)
let e = NSEvent.mouseEvent(with: typ, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if typ == .leftMouseDown { getroffen = f.contentView!.hitTest(f.contentView!.superview!.convert(p, from: nil)) }
            switch typ { case .leftMouseDown: getroffen?.mouseDown(with: e); case .leftMouseDragged: getroffen?.mouseDragged(with: e); default: getroffen?.mouseUp(with: e) }
        }
        let h = sch.bounds.height
        for (name, x, y, soll) in [("Graph, rechter Rand", rg.maxX + 6, h / 2, Modus.graph), ("Schreiben, linker Rand", rs.minX - 6, h / 2, .schreiben), ("Seiten, oberhalb", rm.minX + 2, h - 2, .seiten), ("Graph, unterhalb", rg.minX + 1, 2, .graph), ("Lücke vor Seiten", rm.minX - 0.5, h / 2, .seiten)] {
            maus(.leftMouseDown, x, y); maus(.leftMouseUp, x, y); await t.warte(0.5)
            pruefe("Klick \(name)", a.heft.modus == soll)
        }
        maus(.leftMouseDown, rm.midX, h / 2)
        for i in 1...10 { maus(.leftMouseDragged, rm.midX + (rg.midX - rm.midX + 40) * CGFloat(i) / 10, h / 2); await t.warte(0.016) }
        pruefe("Ziehen: wechselt erst beim Loslassen", a.heft.modus == .seiten)
        maus(.leftMouseUp, rg.midX + 40, h / 2); await t.warte(0.5)
        pruefe("Ziehen nach Graph", a.heft.modus == .graph)
        maus(.leftMouseDown, rg.midX, h / 2)
        for i in 1...10 { maus(.leftMouseDragged, rg.midX + (rs.midX - rg.midX) * CGFloat(i) / 10, h / 2); await t.warte(0.016) }
        maus(.leftMouseUp, rs.midX, h / 2); await t.warte(0.5)
        pruefe("Ziehen nach Schreiben", a.heft.modus == .schreiben)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
