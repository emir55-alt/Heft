// HEFT_TEST=tabelle: Raster bearbeiten, Spalten/Zeilen, Tab-Navigation, Undo, Umleitung; schreibt tabelle.png und tabelle-hell.png nach HEFT_OUT.
// HEFT_TEST=listen: Return/Tab/Backspace in Listen, Zitaten, Code. Immer mit Wegwerf-Tresor starten.
import AppKit

enum TestlaufTabelle {
    static func versuche(_ a: App) async -> Bool {
        let modus = ProcessInfo.processInfo.environment["HEFT_TEST"]
        guard modus == "tabelle" || modus == "listen" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        guard let k = t.suche(a.heft.baum, "Beispielseite"), let tv = t.findeText(a.fenster.contentView!) else { print("FEHLER keine Seite oder Textansicht"); exit(1) }
        a.heft.waehle(k)
        await t.warte(0.5)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let um = tv.undoManager!
        while um.groupingLevel > 0 { um.endUndoGrouping() }; um.groupsByEvent = false   // headless: Gruppen von Hand
        um.beginUndoGrouping()
        func gruppe() { um.endUndoGrouping(); um.beginUndoGrouping() }
        func setze(_ s: String) async {
            let r = NSRange(location: 0, length: (tv.string as NSString).length)
            tv.setSelectedRange(r); tv.insertText(s, replacementRange: r); gruppe()
            await t.warte(0.3)
        }
        tv.window?.makeFirstResponder(tv)
        if modus == "listen" { ok = await listen(t, tv, um, setze, gruppe, pruefe); print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1) }

        let basis = "# T\n\nText davor\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nZwischen\n\n| X | Y |\n| --- | --- |\n| x1 | y1 |\n| x2 | y2 |\n\nEnde\n"
        await setze(basis)
        pruefe("zwei Raster-Ansichten", tv.tabellenAnsichten.count == 2)
        guard tv.tabellenAnsichten.count == 2 else { exit(1) }
        let v0 = tv.tabellenAnsichten[0], v1 = tv.tabellenAnsichten[1]
        pruefe("Tabelle 1: 2 Zeilen (ohne Trennzeile) x 2 Spalten", v0.felder.count == 2 && v0.felder[0].count == 2)
        pruefe("Tabelle 2: 3 Zeilen x 2 Spalten", v1.felder.count == 3)
        pruefe("Zellinhalt gelesen", v0.felder[1][0].stringValue == "1" && v1.felder[2][1].stringValue == "y2")
        pruefe("Tabellenzeilen sind versteckt (winzige Schrift)", (tv.textStorage?.attribute(.font, at: (tv.string as NSString).range(of: "| A").location, effectiveRange: nil) as? NSFont)?.pointSize == 0.01)
        func tippe(_ v: TabellenAnsicht, _ r: Int, _ s: Int, _ w: String) { let f = v.felder[r][s]; f.stringValue = w; v.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: f)) }
        func hat(_ s: String) -> Bool { tv.string == s }

        // 1. Zelle ändern = genau eine Zeile
        tippe(v0, 1, 0, "neu"); gruppe()
        pruefe("Zelle bearbeiten ändert genau die Markdown-Zeile", hat(basis.replacingOccurrences(of: "| 1 | 2 |", with: "| neu | 2 |")))
        tippe(v0, 1, 1, "a|b"); gruppe()
        pruefe("Pipe wird \\|", tv.string.contains("| neu | a\\|b |"))
        pruefe("Pipe kommt als Zelle zurück", tv.tabellenAnsichten[0].felder[1][1].stringValue == "a|b")
        tippe(v0, 1, 0, "1"); tippe(v0, 1, 1, "2"); gruppe()
        pruefe("zurückgetippt = Original", hat(basis))
        tippe(v0, 1, 0, ""); gruppe()
        pruefe("leere Zelle geht", hat(basis.replacingOccurrences(of: "| 1 | 2 |", with: "|  | 2 |")))
        tippe(v0, 1, 0, "1"); gruppe()
        pruefe("Text außerhalb unverändert nach Zellen-Edits", hat(basis))

        // 2. + Spalte, + Zeile
        v0.rechts.aktion(); gruppe()
        await t.warte(0.2)
        let mitSpalte = basis.replacingOccurrences(of: "| A | B |\n| --- | --- |\n| 1 | 2 |", with: "| A | B |  |\n| --- | --- | --- |\n| 1 | 2 |  |")
        pruefe("+ Spalte ändert Markdown korrekt", hat(mitSpalte))
        pruefe("neue Spalte im Raster, Fokus in ihrer Kopfzelle", tv.tabellenAnsichten[0].felder[0].count == 3 && (tv.window?.firstResponder as? NSTextView)?.delegate === tv.tabellenAnsichten[0].felder[0][2])
        tv.tabellenAnsichten[0].unten.aktion(); gruppe()
        await t.warte(0.2)
        let mitZeile = mitSpalte.replacingOccurrences(of: "| 1 | 2 |  |\n", with: "| 1 | 2 |  |\n|  |  |  |\n")
        pruefe("+ Zeile ändert Markdown korrekt", hat(mitZeile))
        pruefe("Höhe wächst mit (3 Zeilen)", tv.tabellenAnsichten[0].felder.count == 3 && tv.tabellenAnsichten[1].frame.minY > tv.tabellenAnsichten[0].frame.maxY)
        // 3. Löschen
        tv.tabellenAnsichten[0].zeileLoeschen(2); gruppe()
        pruefe("Zeile löschen", hat(mitSpalte))
        tv.tabellenAnsichten[0].spalteLoeschen(2); gruppe()
        pruefe("Spalte löschen = Original", hat(basis.replacingOccurrences(of: "| A | B |\n| --- | --- |\n| 1 | 2 |", with: "| A | B |\n| --- | --- |\n| 1 | 2 |")))
        let vorLetzte = tv.string
        tv.tabellenAnsichten[0].zeileLoeschen(1); gruppe()
        tv.tabellenAnsichten[0].zeileLoeschen(0)
        pruefe("letzte Zeile bleibt (Tabelle verschwindet nicht)", tv.tabellenAnsichten[0].felder.count == 1 && tv.string.contains("| A | B |"))
        um.endUndoGrouping(); um.undo(); um.beginUndoGrouping(); await t.warte(0.1)
        let eins = tv.string
        tv.tabellenAnsichten[0].spalteLoeschen(1); gruppe()
        tv.tabellenAnsichten[0].spalteLoeschen(0); gruppe()
        pruefe("letzte Spalte bleibt", tv.tabellenAnsichten[0].felder[0].count == 1)
        _ = vorLetzte; _ = eins
        await setze(basis)
        let w0 = tv.tabellenAnsichten[0], w1 = tv.tabellenAnsichten[1]

        // 4. Tab-Navigation
        func fokusIn(_ f: Zelle) -> Bool { (tv.window?.firstResponder as? NSTextView)?.delegate === f }
        func befehl(_ v: TabellenAnsicht, _ f: Zelle, _ s: Selector) { _ = v.control(f, textView: NSTextView(), doCommandBy: s) }
        w1.fokus(0, 0)
        pruefe("Fokus in Zelle 0,0", fokusIn(w1.felder[0][0]))
        befehl(w1, w1.felder[0][0], #selector(NSResponder.insertTab(_:)))
        pruefe("Tab = nächste Zelle", fokusIn(w1.felder[0][1]))
        befehl(w1, w1.felder[0][1], #selector(NSResponder.insertTab(_:)))
        pruefe("Tab am Zeilenende = nächste Zeile", fokusIn(w1.felder[1][0]))
        befehl(w1, w1.felder[1][0], #selector(NSResponder.insertBacktab(_:)))
        pruefe("Shift-Tab = vorige Zelle", fokusIn(w1.felder[0][1]))
        befehl(w1, w1.felder[0][1], #selector(NSResponder.moveDown(_:)))
        pruefe("Pfeil runter = Zelle darunter", fokusIn(w1.felder[1][1]))
        befehl(w1, w1.felder[1][1], #selector(NSResponder.moveUp(_:)))
        pruefe("Pfeil hoch = Zelle darüber", fokusIn(w1.felder[0][1]))
        befehl(w1, w1.felder[0][1], #selector(NSResponder.moveLeft(_:)))
        pruefe("Pfeil links am Zellanfang = Zelle links", fokusIn(w1.felder[0][0]))
        befehl(w1, w1.felder[0][0], #selector(NSResponder.moveRight(_:)))
        pruefe("Pfeil rechts am Zellende = Zelle rechts", fokusIn(w1.felder[0][1]))
        let mitte = NSTextView(); mitte.string = "abc"; mitte.setSelectedRange(NSRange(location: 1, length: 0))
        pruefe("Pfeil links mitten im Text bleibt in der Zelle", !w1.control(w1.felder[0][1], textView: mitte, doCommandBy: #selector(NSResponder.moveLeft(_:))))
        w1.fokus(0, 1)
        w1.fokus(2, 1)
        let vor = tv.string
        befehl(w1, w1.felder[2][1], #selector(NSResponder.insertNewline(_:)))
        pruefe("Return in letzter Zeile = neue Zeile", tv.tabellenAnsichten[1].felder.count == 4 && tv.string.contains("| x2 | y2 |\n|  |  |\n"))
        um.endUndoGrouping(); um.undo(); um.beginUndoGrouping(); await t.warte(0.1)
        if tv.string != vor { print("vor", vor.debugDescription, "\nnach", tv.string.debugDescription) }
        pruefe("Undo stellt den Text exakt wieder her", tv.string == vor)
        pruefe("Raster folgt dem Undo", tv.tabellenAnsichten[1].felder.count == 3)
        let w2 = tv.tabellenAnsichten[1]
        befehl(w2, w2.felder[2][0], #selector(NSResponder.moveDown(_:)))
        let ende = (tv.string as NSString).range(of: "Ende").location
        pruefe("Pfeil runter aus der Tabelle = Cursor im Text darunter, tv hat Fokus", tv.window?.firstResponder === tv && tv.selectedRange().location == ende - 1 || tv.selectedRange().location == (tv.string as NSString).range(of: "\n\nEnde").location + 1)
        befehl(w2, w2.felder[0][0], #selector(NSResponder.moveUp(_:)))
        pruefe("Pfeil hoch aus der Tabelle = Cursor über der Tabelle", tv.window?.firstResponder === tv && tv.selectedRange().location < w2.bereich.location)
        // Cursor per Tastatur in die versteckte Zeile -> Rasterzelle
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).range(of: "| x1").location + 2, length: 0))
        let wz = tv.tabellenAnsichten[1]
        pruefe("Cursor in versteckter Zeile landet in der Rasterzelle (Zeile 2)", fokusIn(wz.felder[1][0]))
        _ = w0

        // 5. Slash
        await setze("Text\n\n")
        tv.window?.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.insertText("/Tabelle", replacementRange: tv.selectedRange())
        pruefe("Slash-Menü offen", Slash.offen)
        _ = Slash.taste(36); await t.warte(0.3)
        pruefe("/Tabelle: 3 Spalten, 2 Zeilen, Raster da", tv.tabellenAnsichten.count == 1 && tv.tabellenAnsichten[0].felder.count == 2 && tv.tabellenAnsichten[0].felder[0].count == 3)
        pruefe("Fokus in der ersten Kopfzelle", tv.tabellenAnsichten.first.map { fokusIn($0.felder[0][0]) } ?? false)
        pruefe("Markdown: Kopf, Trennzeile, Leerzeile", tv.string.contains("|  |  |  |\n| --- | --- | --- |\n|  |  |  |\n"))

        // 6. Tabelle am Anfang und am Ende ohne Zeilenumbruch
        await setze("| a | b |\n| --- | --- |\n| c | d |")
        pruefe("Tabelle am Seitenende/-anfang: Raster da", tv.tabellenAnsichten.count == 1 && tv.tabellenAnsichten[0].felder.count == 2)
        let e0 = tv.tabellenAnsichten[0]
        befehl(e0, e0.felder[1][0], #selector(NSResponder.cancelOperation(_:)))
        pruefe("Esc am Seitenende: Zeilenumbruch ergänzt, Cursor dahinter", tv.string.hasSuffix("| c | d |\n") && tv.selectedRange().location == (tv.string as NSString).length && tv.window?.firstResponder === tv)
        befehl(tv.tabellenAnsichten[0], tv.tabellenAnsichten[0].felder[0][0], #selector(NSResponder.moveUp(_:)))
        pruefe("Hoch am Seitenanfang: Leerzeile davor", tv.string.hasPrefix("\n| a |") && tv.selectedRange().location == 0)

        // 6b. Menü, Duplizieren, Verschieben, Ausrichten, Ziehen, Löschen
        let klein = "Vor\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |\n\nNach\n"
        func umTab(_ z: String) -> String { "Vor\n\n" + z + "\n\nNach\n" }
        func ta() -> TabellenAnsicht { tv.tabellenAnsichten[0] }
        await setze(klein)
        let alle = ta().menue(1, 0)?.items.map(\.title) ?? []
        pruefe("Rechtsklick-Menü kann Zeile, Spalte und Tabelle löschen", [T("Zeile löschen", "Delete Row"), T("Spalte löschen", "Delete Column"), T("Tabelle löschen", "Delete Table")].allSatisfy(alle.contains))
        let system = NSMenu(); system.addItem(withTitle: "Kopieren", action: nil, keyEquivalent: "")
        let beide = ta().felder[1][0].textView(NSTextView(), menu: system, for: NSEvent(), at: 0)?.items.map(\.title) ?? []
        pruefe("Beim Tippen: Tabellenbefehle vor dem Textmenü", beide.first == T("Zeile darüber einfügen", "Insert Row Above") && beide.last == "Kopieren")
        ta().dupliziere(.zeile, 1); gruppe()
        pruefe("Zeile duplizieren", hat(umTab("| A | B |\n| --- | --- |\n| 1 | 2 |\n| 1 | 2 |\n| 3 | 4 |")))
        await setze(klein); ta().verschiebe(.zeile, 2, 1); gruppe()
        pruefe("Zeile verschieben", hat(umTab("| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")))
        await setze(klein); ta().verschiebe(.spalte, 0, 1); gruppe()
        pruefe("Spalte verschieben", hat(umTab("| B | A |\n| --- | --- |\n| 2 | 1 |\n| 4 | 3 |")))
        await setze(klein); ta().menue(nil, 1)?.items.first { $0.submenu != nil }?.submenu.map { ta().menuPunkt($0.items[2]) }; gruppe()
        pruefe("Spalte rechtsbündig", hat(umTab("| A | B |\n| --- | ---: |\n| 1 | 2 |\n| 3 | 4 |")) && ta().felder[1][1].alignment == .right)
        ta().dupliziere(.spalte, 1); gruppe()
        pruefe("Spalte duplizieren nimmt Ausrichtung mit", hat(umTab("| A | B | B |\n| --- | ---: | ---: |\n| 1 | 2 | 2 |\n| 3 | 4 | 4 |")))
        await setze(klein); await t.warte(0.6)
        ta().ziehBeginn(.zeile, 1); ta().ziehe(um: 30); await t.warte(0.2); ta().ziehEnde(); gruppe(); await t.warte(0.8)
        pruefe("Zeile ziehen", hat(umTab("| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")))
        pruefe("nach dem Ziehen liegt alles, nichts bleibt gehoben", ta().felder[2][0].frame.minY == 2 * Tab.zeilenhoehe + 7 && ta().felder.joined().allSatisfy { $0.alphaValue == 1 })
        ta().ziehBeginn(.zeile, 1); ta().ziehe(um: 4); ta().ziehEnde(); await t.warte(0.8)
        pruefe("kaum gezogen: nichts ändert sich", hat(umTab("| A | B |\n| --- | --- |\n| 3 | 4 |\n| 1 | 2 |")) && ta().felder.joined().allSatisfy { $0.alphaValue == 1 })
        ta().tabelleLoeschen(); gruppe(); await t.warte(0.6)
        pruefe("Tabelle löschen", hat("Vor\n\n\nNach\n") && tv.tabellenAnsichten.isEmpty)
        pruefe("Abbilder sind weggeräumt", tv.leben.nachruecker == nil)

        // 6c. Nachrücken: die Schnittkante liegt genau unter dem geänderten Absatz, auch vor einer Tabelle
        await setze("Ein **fetter** Absatz.\n- [ ] Milch\n\n" + klein + "\nNach\n"); await t.warte(0.5)
        func ort(_ s: String) -> Int { (tv.string as NSString).range(of: s).location }
        a.fenster.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: ort("Milch"), length: 0)); await t.warte(0.5)
        if let k = tv.gestaltung.kaestchen.first { tv.umschalten(k); gruppe() }
        pruefe("Abhaken verschiebt nichts, also auch kein Abbild", tv.leben.nachruecker == nil)
        await t.warte(0.8)
        tv.setSelectedRange(NSRange(location: ort("Milch") + 5, length: 0)); await t.warte(0.4)
        tv.insertNewline(nil); gruppe()
        let kante = tv.leben.nachruecker?.frame.minY, abbild = tv.leben.nachruecker
        tv.insertText("x", replacementRange: tv.selectedRange()); gruppe()
        pruefe("Tippen ohne Umbruch: laufendes Abbild federt weiter statt neu zu entstehen", abbild != nil && tv.leben.nachruecker === abbild)
        tv.deleteBackward(nil); gruppe()
        let bei = tv.selectedRange(), nach = (tv.string as NSString).range(of: "Nach", options: .backwards).location
        tv.setSelectedRange(NSRange(location: nach, length: 0)); tv.insertText("y", replacementRange: tv.selectedRange()); gruppe()
        pruefe("Tippen unter dem laufenden Abbild: es verdeckt die neuen Zeichen nicht", abbild?.superview == nil && (tv.leben.nachruecker.map { $0.frame.minY > tv.rect(NSRange(location: nach, length: 1))!.midY } ?? true))
        tv.deleteBackward(nil); gruppe(); tv.setSelectedRange(bei)
        await t.warte(0.8)
        let soll = tv.rect(NSRange(location: ort("Milch") + 5 + 7, length: 1))?.maxY
        pruefe("Return: Schnittkante \(kante ?? -1) am Ende der neuen Zeile \(soll ?? -1)", kante != nil && soll != nil && abs(kante! - soll!) < 1.5)

        ta().fokus(1, 0)
        pruefe("Marke in der Zelle ist schwarzweiß, nicht im Systemblau", (ta().felder[1][0].currentEditor() as? NSTextView)?.insertionPointColor == Farbe.nt())

        // 7. Bilder
        await setze(basis + "\n\n" + String(repeating: "Füllzeile.\n\n", count: 3))
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
        let b0 = tv.tabellenAnsichten[0]
        b0.zeigeKnoepfe(true); b0.zeigeGriffe((1, 0))
        tv.scroll(NSPoint(x: 0, y: max(0, b0.frame.minY - 120)))
        await t.warte(0.4)
        t.bild("tabelle.png")
        UI.s.setze(hell: true, fenster: a.fenster, animiert: false)
        await t.warte(0.5)
        t.bild("tabelle-hell.png")
        // /Tabelle in leerer Seite ganz oben: Raster muss unter dem Seitenkopf liegen, nicht darüber
        await setze("/")
        Slash.start = 0; tv.setSelectedRange(NSRange(location: 1, length: 0)); Slash.ansicht = tv
        if let e = Slash.eintraege.first(where: { $0.name == "Tabelle" }) { Slash.waehle(e) }
        gruppe(); await t.warte(0.5)
        pruefe("Tabelle oben: Leerzeile davor", tv.string.hasPrefix("\n|"))
        pruefe("Tabelle oben: Raster unter dem Kopf", (tv.tabellenAnsichten.first?.frame.minY ?? 0) + TabellenAnsicht.luft >= tv.textContainerInset.height - 8)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }

    static func listen(_ t: Testlauf, _ tv: Textansicht, _ um: UndoManager, _ setze: (String) async -> Void, _ gruppe: () -> Void, _ pruefe: (String, Bool) -> Void) async -> Bool {
        var ok = true
        func fall(_ name: String, _ text: String, cursor: Int? = nil, _ f: () -> Void, _ erwartet: String, _ pos: Int? = nil) async {
            await setze(text)
            tv.window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: cursor ?? (tv.string as NSString).length, length: 0))
            f()
            let gut = tv.string == erwartet && (pos == nil || tv.selectedRange().location == pos)
            if !gut { print("   ist: \(tv.string.debugDescription) @\(tv.selectedRange().location)") }
            pruefe(name, gut)
            if !gut { ok = false }
            um.endUndoGrouping(); um.undo(); um.beginUndoGrouping()
            pruefe(name + " (Undo)", tv.string == text)
        }
        let nl = { tv.insertNewline(nil) }, tab = { tv.insertTab(nil) }, bt = { tv.insertBacktab(nil) }, bs = { tv.deleteBackward(nil) }
        await fall("1 Return in Liste setzt fort", "- a", nl, "- a\n- ")
        await fall("1 Einzug bleibt", "  - a", nl, "  - a\n  - ")
        await fall("1 nummeriert zählt hoch", "1. a\n2. b", nl, "1. a\n2. b\n3. ")
        await fall("1 Aufgabe wird ungehakt fortgesetzt", "- [x] a", nl, "- [x] a\n- [ ] ")
        await fall("1 Stern und Plus", "* a", nl, "* a\n* ")
        await fall("2 Return in leerer Zeile rückt aus", "- a\n  - ", nl, "- a\n- ")
        await fall("2 Ebene 0: Marker weg", "- a\n- ", nl, "- a\n", 4)
        await fall("2 leere Aufgabe verlässt die Liste", "- [ ] ", nl, "")
        await fall("3 Tab rückt ein", "- a\n- b", tab, "- a\n  - b")
        await fall("3 Tab nummeriert: 3 Leerzeichen", "1. a\n2. b", tab, "1. a\n   2. b")
        await fall("3 Shift-Tab rückt aus", "- a\n  - b", bt, "- a\n- b", 7)
        await fall("3 Cursor bleibt am Platz", "- a\n- bc", cursor: 7, tab, "- a\n  - bc", 9)
        await fall("4 Backspace hinter Marker rückt aus", "- a\n  - b", cursor: 8, bs, "- a\n- b", 6)
        await fall("4 Ebene 0: Marker weg, Text bleibt", "- a\n- b", cursor: 6, bs, "- a\nb", 4)
        await fall("4 Backspace mitten im Text löscht normal", "- ab", cursor: 3, bs, "- b", 2)
        let weich = { tv.zeilenende(weich: true) }
        await fall("5 Return am Zitatende verlässt es", "> a", nl, "> a\n\n", 5)
        await fall("5 Shift-Return bleibt im Zitat", "> a", weich, "> a\n> ")
        await fall("5 Return mitten im Zitat teilt", "> ab", cursor: 3, nl, "> a\n> b", 6)
        await fall("5 leeres Zitat verlässt mit Leerzeile", "> a\n> ", nl, "> a\n\n", 5)
        await fall("5 Hinweis-Box setzt fort", "> [!hinweis] T\n> x", nl, "> [!hinweis] T\n> x\n> ")
        await fall("5 Backspace hinter > macht Text", "> a", cursor: 2, bs, "a", 0)
        await fall("5 Backspace in Zitatzeile 2 trennt ab", "> a\n> b", cursor: 6, bs, "> a\n\nb", 5)
        await fall("5 Backspace in Hinweis normal", "> [!hinweis] T\n> x", cursor: 17, bs, "> [!hinweis] T\n>x")
        await fall("5 Anführungszeichen + Leertaste", "\"", { tv.insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0)) }, "> ", 2)
        await fall("5 Anführungszeichen mitten im Satz bleibt", "a\"", { tv.insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0)) }, "a\" ")
        await fall("6 Überschrift: nächste Zeile normal", "# H", nl, "# H\n")
        await fall("7 Code: Return behält Einzug", "```\n  x", nl, "```\n  x\n  ")
        await fall("7 Code: Tab = 4 Leerzeichen", "```\n- x", tab, "```\n- x    ")
        await fall("7 Code: keine Listenlogik bei Return", "```\n- x", nl, "```\n- x\n")
        await setze("Text\n\n")
        tv.window?.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.insertText("/Zit", replacementRange: tv.selectedRange())
        let offen = Slash.offen, davor = tv.string
        let verbraucht = Slash.taste(36)
        pruefe("8 Slash-Menü offen: Return gehört dem Menü", offen && verbraucht && tv.string != davor && tv.string.contains("> "))
        return ok
    }
}
