// HEFT_TEST=fehler: ein Fall je behobenem Fehler. Jede Zeile beginnt mit OK oder FEHLER.
import AppKit

enum TestlaufFehler {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "fehler" else { return false }
        let t = Testlauf(a), m = a.heft
        let fm = FileManager.default
        let w = Tresor.wurzel
        await t.warte(1.0)

        func pruefe(_ name: String, _ ok: Bool, _ ist: @autoclosure () -> String = "") { print(ok ? "OK \(name)" : "FEHLER \(name): \(ist())") }
        func datei(_ p: String, _ s: String) -> URL {
            let u = w.appendingPathComponent(p)
            try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try! Data(s.utf8).write(to: u); return u
        }
        func lies(_ u: URL) -> String { (try? Data(contentsOf: u)).map { String(decoding: $0, as: UTF8.self) } ?? "<fehlt>" }
        func rechte(_ u: URL, _ r: Int) { try? fm.setAttributes([.posixPermissions: r], ofItemAtPath: u.path) }
        /// Alle Dateien in Tresor und Ausgabeordner, deren Text `marke` enthält
        func mit(_ marke: String) -> [String] {
            [w, t.out].flatMap { o in (fm.enumerator(atPath: o.path)?.allObjects as? [String] ?? []).compactMap { p -> String? in
                let u = o.appendingPathComponent(p)
                return (try? String(contentsOf: u, encoding: .utf8))?.contains(marke) == true ? u.path : nil } }
        }
        var tv: Textansicht { t.findeText(a.fenster.contentView!)! }
        func oeffne(_ u: URL) async { m.neuLesen(); m.oeffne(u); await t.warte(0.5) }
        func tippe(_ s: String, bei: Int? = nil) {
            a.fenster.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: bei ?? (tv.string as NSString).length, length: 0))
            tv.insertText(s, replacementRange: tv.selectedRange())
        }
        let leer = datei("Leer.md", "leer\n")

        // 1 Sichern scheitert
        let s1 = datei("zu/A.md", "alt\n"), zu = s1.deletingLastPathComponent()
        await oeffne(s1); tippe("UNIKAT-EINS\n"); rechte(zu, 0o555)
        m.sichern(); m.sichern()
        pruefe("1a Rettungsdatei genau einmal", mit("UNIKAT-EINS").count == 1, "\(mit("UNIKAT-EINS"))")
        m.oeffne(leer); await t.warte(0.3)
        pruefe("1a Wechsel geht weiter", tv.string == "leer\n", tv.string)
        pruefe("1a Text gerettet", !mit("UNIKAT-EINS").isEmpty, "nirgends")
        pruefe("1a Meldung nennt den Ort", m.meldung?.contains("Konflikt") == true, m.meldung ?? "nil")
        rechte(zu, 0o755)

        let s1b = datei("zu/B.md", "alt\n")
        await oeffne(s1b); tippe("UNIKAT-ZWEI\n"); rechte(zu, 0o555); rechte(w, 0o555)
        m.oeffne(leer); await t.warte(0.3)
        rechte(w, 0o755); rechte(zu, 0o755)
        pruefe("1b Rettung außerhalb des Tresors", mit("UNIKAT-ZWEI").contains { $0.contains("/Gerettet/") }, "\(mit("UNIKAT-ZWEI"))")

        let s1c = datei("zu/C.md", "alt\n")
        let gerettet = t.out.appendingPathComponent("Gerettet")
        try? fm.removeItem(at: gerettet); try! Data().write(to: gerettet)   // Datei statt Ordner: auch die letzte Stufe scheitert
        await oeffne(s1c); tippe("UNIKAT-DREI\n"); rechte(zu, 0o555); rechte(w, 0o555)
        m.oeffne(leer); await t.warte(0.3)
        pruefe("1c bleibt auf der Seite", m.seite?.lastPathComponent == "C.md" && tv.string.contains("UNIKAT-DREI"), "\(m.seite?.lastPathComponent ?? "nil") \(tv.string)")
        pruefe("1c Beenden abgebrochen", a.applicationShouldTerminate(NSApp) == .terminateCancel)
        rechte(w, 0o755); rechte(zu, 0o755); try? fm.removeItem(at: gerettet)
        m.sichern()
        pruefe("1c danach normal gesichert", lies(s1c).contains("UNIKAT-DREI"), lies(s1c))

        let s1d = datei("zu/D.md", "alt\n")
        await oeffne(s1d); tippe("UNIKAT-VIER\n"); try! Data("fremd\n".utf8).write(to: s1d); rechte(zu, 0o555)
        m.sichern(); await t.warte(0.3)
        rechte(zu, 0o755)
        pruefe("1d Konflikt + gesperrter Ordner: Text bleibt", !mit("UNIKAT-VIER").isEmpty && lies(s1d) == "fremd\n", "\(mit("UNIKAT-VIER")) \(lies(s1d).debugDescription)")

        // 2 Symlink
        let echt = datei("s2/ziel/Echt.md", "alt\n")
        let link = w.appendingPathComponent("s2/Link.md")
        try! fm.createSymbolicLink(at: link, withDestinationURL: echt)
        await oeffne(link); tippe("neu\n"); m.sichern()
        pruefe("2 Symlink bleibt, Ziel neu", (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil && lies(echt) == "alt\nneu\n", "\(lies(echt).debugDescription) \(m.meldung ?? "")")

        // 3 Nicht UTF-8 von außen
        let s3 = datei("s3/A.md", "alt\n")
        let fremd = "fremd Grüße\n".data(using: .isoLatin1)!
        await oeffne(s3); tippe("UNIKAT-LATIN\n"); try! fremd.write(to: s3)
        m.sichern()
        pruefe("3 fremde Datei unangetastet", (try? Data(contentsOf: s3)) == fremd, lies(s3).debugDescription)
        pruefe("3 eigene Fassung daneben", mit("UNIKAT-LATIN").contains { $0.contains("Konflikt") }, "\(mit("UNIKAT-LATIN"))")
        pruefe("3 Meldung", m.meldung?.contains("UTF-8") == true, m.meldung ?? "nil")
        tippe("NACHHER\n"); m.sichern()
        pruefe("3 auch später nicht überschrieben", (try? Data(contentsOf: s3)) == fremd && mit("NACHHER").count == 1, "\(mit("NACHHER"))")

        // 4 Emoji über kopfAendern
        let s4 = datei("s4/A.md", "Stimmung 😀 gut\n")
        await oeffne(s4); m.kopfAendern("Stimmung 😁 gut\n"); await t.warte(0.2); m.sichern()
        pruefe("4 Emoji bleibt ganz", lies(s4) == "Stimmung 😁 gut\n", lies(s4).debugDescription)

        // 5 Titel tippen, dann weg
        func felder(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(felder) }
        func titel(_ alt: String, _ neu: String) async {
            guard let f = felder(a.fenster.contentView!).first(where: { $0.stringValue == alt && $0.isEditable }) else { print("FEHLER 5 kein Titelfeld \(alt)"); return }
            a.fenster.makeFirstResponder(f); await t.warte(0.3)
            if let ed = f.currentEditor() as? NSTextView { ed.selectAll(nil); ed.insertText(neu, replacementRange: ed.selectedRange()) }
            await t.warte(0.3)
        }
        func wege(_ weg: String, _ los: (URL) async -> Void) async {
            let e = datei("\(weg)/Erste.md", "eins\n"), z = datei("\(weg)/Zweite.md", "zwei\n")
            await oeffne(e); await titel("Erste", "Getippt"); await los(z); await t.warte(0.8)
            let o = e.deletingLastPathComponent()
            pruefe("5 \(weg): Erste umbenannt, Zweite bleibt", lies(o.appendingPathComponent("Getippt.md")) == "eins\n" && lies(z) == "zwei\n" && !fm.fileExists(atPath: e.path), "\((try? fm.contentsOfDirectory(atPath: o.path).sorted()) ?? [])")
        }
        await wege("blaettern") { _ in m.blaettere(1) }
        await wege("leiste") { z in m.oeffne(z) }
        await wege("suche") { _ in
            Suche.zeige(a); await t.warte(0.6); Suche.setze("Zweite"); await t.warte(0.6)
            if let i = Suche.funde.firstIndex(where: { $0.url.path.hasSuffix("suche/Zweite.md") }) { Suche.wahl = i }
            await Suche.bestaetige()
        }
        await wege("beenden") { _ in _ = a.applicationShouldTerminate(NSApp) }

        // 6 Menüs
        func menuefall(_ name: String, _ anfang: String, _ eingabe: String, pfeil: Bool = false, _ soll: (Bool, String) -> Bool) async {
            let u = datei("sl/\(name).md", anfang)
            await oeffne(u)
            let ort = (anfang as NSString).range(of: "§")
            a.fenster.makeFirstResponder(tv); tv.setSelectedRange(ort); tv.insertText("", replacementRange: tv.selectedRange())
            for c in eingabe { tv.insertText(String(c), replacementRange: tv.selectedRange()) }
            await t.warte(0.2)
            let offen = Slash.offen
            if pfeil { _ = Slash.taste(125) }
            if !Slash.taste(36) { tv.insertNewline(nil) }
            await t.warte(0.3)
            pruefe("6 \(name)", soll(offen, tv.string), "offen \(offen), Text \(tv.string.debugDescription)")
            Slash.schliesse()
        }
        _ = datei("Geheimseite.md", "g\n")
        await menuefall("zaun-slash", "```sh\n§\n```\n", "cd /") { !$0 && $1 == "```sh\ncd /\n\n```\n" }
        await menuefall("zaun-klammer", "```sh\n§\n```\n", "if [[") { !$0 && $1 == "```sh\nif [[\n\n```\n" }
        await menuefall("backtick", "a `§` b\n", "x /") { !$0 && $1 == "a `x /\n` b\n" }
        await menuefall("leer-slash", "§\n", "Pfad ist /") { $0 && $1 == "Pfad ist /\n\n" }
        await menuefall("leer-klammer", "§\n", "siehe [[") { $0 && $1 == "siehe [[\n\n" }
        await menuefall("pfeil", "§\n", "/", pfeil: true) { $0 && $1.hasPrefix("# ") }
        await menuefall("filter", "§\n", "/Zitat") { $0 && $1.hasPrefix("> ") }

        // 7 NFC-Verweis auf NFD-Datei (Kern: Rust-Test in links.rs)
        _ = datei("q/" + "Ärger".decomposedStringWithCanonicalMapping + ".md", "x\n")
        m.neuLesen(); await t.warte(0.3)
        pruefe("7 Editor findet die Seite", Verweise.loese("Ärger".precomposedStringWithCanonicalMapping) != nil)

        // 8 Kopf oder Trennlinie
        for (i, k) in ["---\n\nWichtiger Absatz\n\n---\n\nRest\n", "---\nWichtig\n\nAuch wichtig\n---\nDanach\n", "---\n# Titel\n---\n"].enumerated() {
            pruefe("8 kein Kopf \(i)", Kopf.bereich(k as NSString) == nil)
        }
        for (i, k) in ["---\nfach: POS\n---\n", "---\n# Kommentar\ntags:\n  - a\n- b\n\nx: |\n  mehr\n---\nText\n", "---\n---\nText\n"].enumerated() {
            pruefe("8 Kopf \(i)", Kopf.bereich(k as NSString) != nil)
        }

        // 9 / 10 CRLF
        let s9 = datei("s9/A.md", "---\r\nfach: POS\r\n---\r\n# Titel\r\n")
        await oeffne(s9); m.setzeAbgabe(Kopf.datum.date(from: "2027-01-15")!); await t.warte(0.2); m.sichern()
        pruefe("9 CRLF-Kopf ergänzt", lies(s9) == "---\r\nfach: POS\r\nabgabe: 2027-01-15\r\n---\r\n# Titel\r\n", lies(s9).debugDescription)
        let s10 = datei("s10/A.md", "| K | Z |\r\n| --- | --- |\r\n| a | b |\r\n\r\n- punkt\r\n")
        await oeffne(s10); await t.warte(0.5)
        pruefe("10 keine Phantomspalte", tv.tabellenAnsichten.first?.felder.first?.count == 2, "\(tv.tabellenAnsichten.first?.felder.first?.count ?? -1) Spalten")
        if let ta = tv.tabellenAnsichten.first {
            ta.fokus(1, 1); await t.warte(0.2)
            if let ed = a.fenster.firstResponder as? NSTextView, ed !== tv { ed.selectAll(nil); ed.insertText("neu", replacementRange: ed.selectedRange()) }
            await t.warte(0.3)
        }
        a.fenster.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: NSMaxRange((tv.string as NSString).range(of: "punkt")), length: 0)); tv.zeilenende(weich: false); tippe("zwei", bei: tv.selectedRange().location)
        m.sichern()
        pruefe("10 Zeilenenden bleiben CRLF", lies(s10) == "| K | Z |\r\n| --- | --- |\r\n| a | neu |\r\n\r\n- punkt\r\n- zwei\r\n", lies(s10).debugDescription)
        let s10b = datei("s10/B.md", "a\r\nb\nc\r\n")
        await oeffne(s10b); tippe("d"); m.sichern()
        pruefe("10 gemischte Datei unverändert gelassen", lies(s10b) == "a\r\nb\nc\r\nd", lies(s10b).debugDescription)

        // 16 Sehr langer Dateiname, Bildpfad mit Prozentzeichen
        let s16 = datei("s16/" + String(repeating: "a", count: 250) + ".md", "kurz")
        await oeffne(s16); tippe(" neu"); m.sichern()
        pruefe("16 langer Name wird gesichert", lies(s16).contains("neu") && (try? FileManager.default.contentsOfDirectory(atPath: s16.deletingLastPathComponent().path).count) == 1, lies(s16).debugDescription)
        try? Bilder.png(NSImage(systemSymbolName: "star", accessibilityDescription: nil)!.tiffRepresentation!)!.write(to: s16.deletingLastPathComponent().appendingPathComponent("Übung 1.png"))
        pruefe("16 Bild mit %C3%9C im Pfad", Bilder.bild("%C3%9Cbung%201.png") != nil && Bilder.bild("Übung 1.png") != nil)

        // 11 Umbenennen lässt Code in Ruhe
        let z11 = datei("s11/Zielseite.md", "z\n")
        let code = "`[[Zielseite]]` und ``a ` [[Zielseite]]``\n\n```\n[[Zielseite]]\n```\n\n~~~~\n~~~\n[[Zielseite]]\n~~~~\n\n> ```\n> [[Zielseite]]\n> ```\n"
        let q11 = datei("s11/Quelle.md", "Link [[Zielseite]]\n\n" + code + "\nEnde [[Zielseite|hier]]\n")
        await oeffne(z11); m.umbenennen("Neuziel")
        pruefe("11 Code bleibt", lies(q11) == "Link [[Neuziel]]\n\n" + code + "\nEnde [[Neuziel|hier]]\n", lies(q11).debugDescription)

        // 12 Zeichen, die Verweise brechen
        let z12 = datei("s12/Alt.md", "z\n")
        await oeffne(z12)
        for n in ["a[1", "a]1", "a|b"] { pruefe("12 abgelehnt \(n)", m.umbenennen(n) == "Alt" && fm.fileExists(atPath: z12.path), m.meldung ?? "") }
        pruefe("12 Blatt", Tresor.pruefeName("x [y]", in: w) == .zeichen)
        pruefe("12 # bleibt erlaubt", Tresor.pruefeName("C#", in: w) == nil)

        // 14 Bildnamen
        let b14 = datei("s14/Foto (1) [a] #x.md", "b\n")
        await oeffne(b14)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let z14 = tv.bildEinfuegen([.png(rep.representation(using: .png, properties: [:])!)]).first ?? ""
        let pfad = String(z14.dropFirst("![|voll](".count).dropLast())
        pruefe("14 Bildname ohne Sonderzeichen", !pfad.isEmpty && !pfad.contains { " ()[]|#".contains($0) } && fm.fileExists(atPath: b14.deletingLastPathComponent().appendingPathComponent(pfad).path), z14)

        // 15 Suche auf der offenen Seite
        let s15 = datei("s15/Suchseite.md", "erste Zeile\n\nhier Nadelwort hier\n\nNadelwort zwei\n")
        await oeffne(s15)
        func suche() async {
            Suche.zeige(a); await t.warte(0.6); Suche.setze("Nadelwort"); await t.warte(0.6)
            if let i = Suche.funde.firstIndex(where: { $0.url.path.hasSuffix("Suchseite.md") }) { Suche.wahl = i }
            await Suche.bestaetige(); await t.warte(0.6)
        }
        func gewaehlt() -> String { "\(tv.selectedRange()) \((tv.string as NSString).substring(with: tv.selectedRange()))" }
        await suche()
        pruefe("15 springt auf der offenen Seite", tv.selectedRange() == (tv.string as NSString).range(of: "Nadelwort"), gewaehlt())
        tippe("davor neu\n", bei: 0)
        await suche()
        pruefe("15 mit ungesichertem Text richtig", tv.selectedRange() == (tv.string as NSString).range(of: "Nadelwort"), gewaehlt())
        let c15 = datei("s15c/Crlfseite.md", "a\r\nb\r\nc\r\nStecknadel\r\n")
        await oeffne(leer)
        m.neuLesen(); Suche.zeige(a); await t.warte(0.6); Suche.setze("Stecknadel"); await t.warte(0.6)
        await Suche.bestaetige(); await t.warte(0.6)
        pruefe("15 CRLF-Datei: richtige Stelle", m.seite?.lastPathComponent == c15.lastPathComponent && (tv.string as NSString).substring(with: tv.selectedRange()) == "Stecknadel", gewaehlt())

        // 16 Taste, während die neue Seite noch nicht eingesetzt ist
        let a16 = datei("s16a.md", "alte Seite\n"), b16 = datei("s16b.md", "neue Seite\n")
        await oeffne(a16); a.fenster.makeFirstResponder(tv)
        m.oeffne(b16)
        for _ in 0..<200 where Seitenwechsel.offen == nil { await t.warte(0.001) }
        let luecke = Seitenwechsel.offen != nil && tv.string == "alte Seite\n"
        let taste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: a.fenster.windowNumber,
                                     context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7)!
        tv.keyDown(with: taste)
        pruefe("16 Lücke getroffen", luecke, tv.string)
        await t.warte(0.5); m.sichern(); await t.warte(0.3)
        pruefe("16 Taste landet auf der neuen Seite", lies(b16).contains("x") && lies(b16).contains("neue Seite"), lies(b16))
        pruefe("16 alte Seite unberührt", lies(a16) == "alte Seite\n", lies(a16))

        // 17 Große Seite: in Stücken gestaltet muss dasselbe ergeben wie am Stück
        let stueck = "## Teil\n\nText mit **fett**, `code` und [[Leer]].\n\n- eins\n- [ ] zwei\n  - drei\n\n> [!hinweis]- Klappe\n> innen **fett**\n> mehr\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```swift\nlet x = 1\n\nlet y = 2\n```\n\n> Zitat\n> weiter\n\n---\n\n"
        let gross = datei("s17/Gross.md", String(repeating: stueck, count: 700)), klein = datei("s17/Klein.md", String(repeating: stueck, count: 3))
        func gleich(_ was: String) {
            let voll = NSTextStorage(string: tv.string), g = Hervorhebung.anwenden(voll, auswahl: tv.selectedRange()), h = tv.gestaltung
            func b(_ g: Gestaltung) -> String { "\(g.kaestchen)\(g.zitate)\(g.codebloecke)\(g.punkte)\(g.tabellen)\(g.linien)\(g.hinweise.map { "\($0.ganz)\($0.offen)" })\(g.kopfEnde)" }
            pruefe("17 \(was): Listen gleich", h.bis == .max && b(g) == b(h), "bis \(h.bis)")
            var ab = ""   // erste Abweichung, sonst sucht man lange
            voll.enumerateAttributes(in: NSRange(location: 0, length: min(voll.length, tv.textStorage!.length))) { soll, r, halt in
                tv.textStorage!.enumerateAttributes(in: r) { ist, q, h2 in
                    guard !(ist as NSDictionary).isEqual(to: soll) else { return }
                    let k = Set(ist.keys).union(soll.keys).filter { !((ist[$0] as AnyObject?)?.isEqual(soll[$0]) ?? (soll[$0] == nil)) }
                    ab = "\(q) \((voll.string as NSString).substring(with: q).prefix(20)) \(k.map { "\($0.rawValue) ist \(ist[$0] ?? "-") soll \(soll[$0] ?? "-")" })"; h2.pointee = true; halt.pointee = true
                }
            }
            pruefe("17 \(was): Attribute gleich", tv.textStorage!.isEqual(to: voll), ab)
        }
        func aufGross() async -> Bool {   // offen, aber noch nicht fertig gestaltet
            await oeffne(klein); m.oeffne(gross)
            for _ in 0..<500 where (tv.string as NSString).length < 100_000 { await t.warte(0.001) }
            return tv.gestaltung.bis != .max
        }
        pruefe("17 öffnet in Stücken", await aufGross())
        await t.warte(3); gleich("nur geöffnet")
        pruefe("17 nur Tabellen in Sichtnähe haben Ansichten", !tv.tabellenAnsichten.isEmpty && tv.tabellenAnsichten.count < 100, "\(tv.tabellenAnsichten.count) von \(tv.gestaltung.tabellen.count)")
        pruefe("17 tippen, bevor sie fertig ist", await aufGross())
        tippe("neu **fett**\n", bei: 0); await t.warte(3); gleich("oben getippt")
        pruefe("17 ans Ende, bevor sie fertig ist", await aufGross())
        tippe("Ende\n"); tv.scrollRangeToVisible(tv.selectedRange()); await t.warte(3); gleich("am Ende getippt")
        pruefe("17 am Ende: Punkte und Kästchen sitzen am Text", (0..<2).contains(tv.versatzTest()), "\(tv.versatzTest())")
        let rolle = tv.enclosingScrollView!.contentView
        var ruck: CGFloat = 0, daneben: CGFloat = 0
        for _ in 0..<80 {   // vom Ende nach oben rollen: über lauter geschätzte Höhen, der Text darf nicht springen
            let ort = tv.characterIndexForInsertion(at: NSPoint(x: tv.visibleRect.midX, y: tv.visibleRect.midY)), l = NSRange(location: ort, length: 0)
            let vor = (tv.rect(l)?.minY ?? 0) - tv.visibleRect.minY
            rolle.scroll(to: NSPoint(x: 0, y: rolle.bounds.minY - 60)); tv.enclosingScrollView!.reflectScrolledClipView(rolle)
            await t.warte(0.012)
            ruck = max(ruck, abs((tv.rect(l)?.minY ?? 0) - tv.visibleRect.minY - vor - 60)); daneben = max(daneben, tv.versatzTest())
        }
        pruefe("17 Hochrollen ohne Sprung", ruck < 3, "\(ruck)")
        pruefe("17 Hochrollen: alles sitzt am Text", daneben < 2, "\(daneben)")
        tv.scrollRangeToVisible(tv.selectedRange()); await t.warte(0.3)
        pruefe("17 Tabelle am Ende hat eine Ansicht", tv.tabellenAnsichten.contains { $0.bereich == tv.gestaltung.tabellen.last })
        a.fenster.makeFirstResponder(tv); tv.undoManager?.undo(); await t.warte(0.5)
        pruefe("17 Undo erreicht das Modell", m.text == tv.string && !m.text.hasSuffix("Ende\n"))
        gleich("Undo")
        tv.klappe(tv.gestaltung.hinweise[tv.gestaltung.hinweise.count - 2]); await t.warte(2)
        pruefe("17 ausgeklappt", tv.gestaltung.hinweise[tv.gestaltung.hinweise.count - 2].offen); gleich("ausgeklappt")

        // 18 Änderung von außen auf der offenen Seite: nur die Stelle wird getauscht, Text, Cursor und Gestaltung müssen trotzdem ganz stimmen
        for (alt, neu) in [("a😀b", "a😁b"), ("", "x"), ("x", ""), ("aaa", "aaaa"), ("gleich", "gleich"), ("😀", "😀😀"), ("a\r\nb", "a\nb")] {
            let (r, e) = Sichern.unterschied(alt, neu)
            pruefe("18 Unterschied \(alt.debugDescription) -> \(neu.debugDescription)", (alt as NSString).replacingCharacters(in: r, with: e) == neu && !e.contains("\u{FFFD}") && !(alt as NSString).substring(with: r).contains("\u{FFFD}"), "\(r) \(e)")
        }
        let s18 = datei("s18/Offen.md", String(repeating: stueck, count: 4))
        await oeffne(s18); await t.warte(1)
        func aendere(_ was: String, cursor: Int, erwartet: (Int) -> Int, _ f: (String) -> String) async {
            tv.setSelectedRange(NSRange(location: cursor, length: 0)); await t.warte(0.2)
            let alt = tv.string, neu = f(alt)
            try? neu.write(to: s18, atomically: true, encoding: .utf8)
            _ = m.pruefeExtern(voll: true); await t.warte(0.6)
            pruefe("18 \(was): Text da", tv.string == neu && m.text == neu && lies(s18) == neu)
            pruefe("18 \(was): Cursor bleibt an seinem Text", tv.selectedRange() == NSRange(location: erwartet(cursor), length: 0), "\(cursor) -> \(tv.selectedRange())")
            pruefe("18 \(was): Seitenansicht kennt den Cursor", Markierung.eins.cursor == String((neu as NSString).substring(to: tv.selectedRange().location)).utf8.count, "\(Markierung.eins.cursor)")
            gleich("(18) \(was)")
        }
        let laenge = (tv.string as NSString).length
        await aendere("Wort in der Mitte", cursor: laenge - 5, erwartet: { $0 + 7 }) { s in
            let r = (s as NSString).range(of: "Text mit", options: [], range: NSRange(location: laenge / 2, length: laenge / 2)); return (s as NSString).replacingCharacters(in: r, with: "Text ist da mit") }
        await aendere("Codeblock geht auf", cursor: 3, erwartet: { $0 }) { s in
            let r = (s as NSString).range(of: "- eins"); return (s as NSString).replacingCharacters(in: r, with: "```\n- eins") }
        await aendere("Tabelle weg", cursor: 3, erwartet: { $0 }) { s in s.replacingOccurrences(of: "| a | b |\n|---|---|\n| 1 | 2 |\n", with: "") }
        await aendere("Kopf dazu", cursor: 3, erwartet: { $0 + 18 }) { s in "---\ntags: [x]\n---\n" + s }
        await aendere("nichts mehr da", cursor: 3, erwartet: { _ in 0 }) { _ in "" }

        // 19 Das Slash-Menü fehlt im Abbild des nachrückenden Textes, bleibt selbst aber sichtbar
        let s19 = datei("s19/Menue.md", "oben\n\nMitte\n\n" + String(repeating: "unten\n\n", count: 8))
        await oeffne(s19); tv.setSelectedRange(NSRange(location: 5, length: 0)); await t.warte(0.3)
        tv.insertText("/", replacementRange: tv.selectedRange()); await t.warte(0.5)
        tv.merkeLage(NSRange(location: 0, length: 0)); tv.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: "neu\n"); tv.rueckeNach()
        pruefe("19 Text rückt nach, Menü bleibt sichtbar", tv.leben.nachruecker != nil && Slash.menue?.layer?.isHidden == false)
        Slash.schliesse(); await t.warte(0.6)


        print("FERTIG")
        exit(0)
    }
}
