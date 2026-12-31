// Heft: Notion-artiger Editor über lokale Markdown-Dateien.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

let testbetrieb = ProcessInfo.processInfo.environment["HEFT_TEST"] != nil
/// Tests, Demo und fremde Tresore rühren die Einstellungen des Nutzers nicht an.
let merken = !testbetrieb && !demoModus && ProcessInfo.processInfo.environment["HEFT_ROOT"] == nil

/// Im Testbetrieb darf das Fenster nie auf den Bildschirm zurückgeschoben werden.
final class Hauptfenster: NSWindow {
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { testbetrieb ? r : super.constrainFrameRect(r, to: s) }
}

final class App: NSObject, NSApplicationDelegate {
    let heft = Heft()
    var fenster: Hauptfenster!

    func applicationDidFinishLaunching(_ n: Notification) {
        baueMenue()
        Suche.beobachte(heft)
        let f = Hauptfenster(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        f.titlebarAppearsTransparent = true; f.titleVisibility = .hidden
        f.isMovableByWindowBackground = true
        f.appearance = UI.s.erscheinung; NSApp.appearance = UI.s.erscheinung
        f.backgroundColor = Farbe.grund
        f.contentView = NSHostingView(rootView: Wurzel(m: heft))
        f.isReleasedWhenClosed = false
        fenster = f
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in MainActor.assumeIsolated { e.window === self?.fenster && (self?.esc(e.keyCode, e.modifierFlags) == true || self?.leistenTaste(e) == true || self?.tippe(e) == true) ? nil : e } }
        NotificationCenter.default.addObserver(self, selector: #selector(vorMenuebefehl), name: NSMenu.willSendActionNotification, object: nil)
        // Zurück/vor: Seitentasten der Maus und zwei Finger auf dem Trackpad (wenn das in den Systemeinstellungen an ist)
        NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .scrollWheel]) { [weak self] e in MainActor.assumeIsolated {
            guard let self else { return e }
            let darf = e.window === self.fenster && self.heft.modus != .graph && !Suche.offen && self.heft.tresore.schritt == nil && self.heft.blattTitel == nil
            // Geht mitten im Wischen etwas auf, bricht das Wischen ab: sonst fehlte ihm das Ende und der Pfeil bliebe stehen
            if e.type == .scrollWheel { if NSEvent.isSwipeTrackingFromScrollEventsEnabled { self.heft.wisch.rolle(darf ? e.phase : .cancelled, dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, self.heft) }; return e }
            guard darf, e.buttonNumber == 3 || e.buttonNumber == 4 else { return e }
            if e.buttonNumber == 3 { self.zurueck() } else { self.vor() }
            return nil
        } }
        if testbetrieb {
            f.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            f.orderFrontRegardless()
            Task { if await Demo.versuche(self) { return }; if await TestlaufPalette.versuche(self) { return }; if await TestlaufVerlauf.versuche(self) { return }; if await TestlaufDiagramm.versuche(self) { return }; if await TestlaufLinks.versuche(self) { return }; if await TestlaufVorlagen.versuche(self) { return }; if await TestlaufWebsite.versuche(self) { return }; if await TestlaufTasten.versuche(self) { return }; if await TestlaufHell.versuche(self) { return }; if await TestlaufSprache.versuche(self) { return }; if await TestlaufSuche.versuche(self) { return }; if await TestlaufVorlage.versuche(self) { return }; if await TestlaufBilder.versuche(self) { return }; if await TestlaufTempo.versuche(self) { return }; if await TestlaufGross.versuche(self) { return }; if await TestlaufCode.versuche(self) { return }; if await TestlaufPflege.versuche(self) { return }; if await TestlaufBloecke.versuche(self) { return }; if await TestlaufTabelle.versuche(self) { return }; if await TestlaufB.versuche(self) { return }; if await TestlaufVerweise.versuche(self) { return }; if await TestlaufLeiste.versuche(self) { return }; if await TestlaufFehler.versuche(self) { return }; await Testlauf(self).los() }
        } else {
            f.center()
            if merken {
                f.setFrameUsingName("Heft"); f.setFrameAutosaveName("Heft")
                if heft.seite == nil, let u = Suche.zuletzt.first(where: { FileManager.default.fileExists(atPath: $0.path) && !Heft.rel($0).isEmpty }) { heft.oeffne(u); heft.fachOffen = heft.fach(von: u) }   // weiter, wo man aufgehört hat
            }
            if demoModus { f.orderFrontRegardless() } else { f.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }   // Demo stiehlt keinen Fokus
            if demoModus { Task { _ = await Demo.versuche(self) } }
        }
    }

    /// .docx auf das Dock-Symbol gezogen oder per „Öffnen mit“: Formatierung als Vorlage übernehmen, wie Cmd+O.
    func application(_ a: NSApplication, open urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == "docx" { Task { await heft.wordVorlage(u) } }
        for u in urls where u.scheme == "heft" { Verknuepfung.verarbeite(u, heft) }
        // Doppelklick im Finder: geht auf, wo sie liegt, auch außerhalb des Tresors. Mehrere auf einmal: die letzte ist zu sehen, ⌘[ führt zu den anderen.
        let seiten = urls.filter { $0.isFileURL && Tresor.istSeite($0) }
        if !seiten.isEmpty {
            heft.tresorZu(); heft.blattZu(); verlasseGraph()
            seiten.forEach(heft.oeffne)
        }
    }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        heft.titelUebernehmen()
        let sicher = heft.sichern()
        if testbetrieb { return sicher ? .terminateNow : .terminateCancel }
        if sicher, heft.rettung == nil { return .terminateNow }
        let d = NSAlert()
        d.messageText = sicher ? T("Text gerettet", "Text rescued") : T("Der Text lässt sich nirgends sichern.", "The text cannot be saved anywhere.")
        d.informativeText = (sicher ? heft.rettung : heft.meldung) ?? ""
        if sicher { d.runModal(); return .terminateNow }
        d.addButton(withTitle: T("Nicht beenden", "Don’t Quit")); d.addButton(withTitle: T("Trotzdem beenden", "Quit Anyway"))
        if d.runModal() == .alertSecondButtonReturn { return .terminateNow }
        fenster.makeKeyAndOrderFront(nil)   // das Schließen des Fensters kann das Beenden ausgelöst haben
        return .terminateCancel
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    /// Esc im Graph: zurück zum Schreiben. Nicht in "Seiten": dort schreibt man weiter, Esc gehört dem Text.
    func esc(_ code: UInt16, _ mods: NSEvent.ModifierFlags) -> Bool {
        guard code == 53, mods.intersection([.command, .option, .control, .shift]).isEmpty, !Suche.offen, !Slash.offen else { return false }
        if heft.tresore.schritt != nil { heft.tresorZu() }
        else if heft.blattTitel != nil { heft.blattZu() }
        else if heft.modus == .graph { zeigeSchreiben() }
        else if heft.verlauf, frei || fenster.firstResponder is Textansicht { verlaufUmschalten() }
        else if heft.fachOffen != nil, !(fenster.firstResponder is NSText) { heft.fachOffen = nil }   // im Text gehört Esc dem Editor
        else { return false }
        return true
    }

    /// Weder Text noch Tabelle noch Bild hat den Fokus: Tasten gehören der Leiste.
    private var frei: Bool { let r = fenster.firstResponder; return r == nil || r === fenster || r === fenster.contentView }

    /// Pfeile und ⏎ in Leiste und Tresormenü. Übersicht: ↑/↓ wählt das Fach, →/⏎ öffnet es. Im Fach: ↑/↓ blättert, →/⏎ geht in den Text, ← zurück.
    func leistenTaste(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, !Suche.offen else { return false }
        if heft.tresore.schritt == .liste { return heft.tresorTaste(e.keyCode) }
        guard frei, heft.tresore.schritt == nil, heft.blattTitel == nil, heft.modus != .graph, !UI.s.leisteZu else { return false }
        let fach = heft.fachOffen
        switch e.keyCode {
        case 125, 126:
            let d = e.keyCode == 125 ? 1 : -1
            if let fach { withAnimation(Bewegung.gleit) { heft.blaettere(d, in: fach) } } else { heft.zielWechseln(d) }
        case 124, 36, 76: if fach != nil { heft.fokusInsBlatt() } else { heft.oeffneFach(Heft.fach(heft.ziel)) }
        case 123: guard fach != nil else { return false }; heft.fachOffen = nil
        default: return false
        }
        return true
    }

    /// Tasten, die kein Textfeld bekommt: ohne offene Seite (oder bevor das Titelfeld den Fokus hat) gehen sie ins Blatt.
    func tippe(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .control]).isEmpty, heft.modus != .graph, heft.tresore.schritt == nil, !Suche.offen, !(fenster.firstResponder is NSText),
              let z = e.characters, let c = z.unicodeScalars.first, c.value > 32, c.value != 127, !(0xF700...0xF8FF).contains(c.value) else { return false }
        if frei, heft.seite != nil, heft.code == nil, heft.blattTitel == nil { heft.fokusInsBlatt(); return false }   // die Leiste hatte den Fokus: weiterschreiben
        return heft.tippeOhneSeite(z)
    }

    @objc func neueSeite() { heft.neueSeite() }
    @objc func pdfSichern() { heft.pdfSichern() }
    @objc func wordVorlage() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "docx")].compactMap { $0 }
        p.message = T("Word-Datei wählen: Heft übernimmt ihre Formatierung für einen neuen Ordner.", "Choose a Word file: Heft takes over its formatting for a new folder.")
        guard p.runModal() == .OK, let u = p.url else { return }
        Task { await heft.wordVorlage(u) }
    }
    @objc func ordnerWaehlen() { heft.ordnerWaehlen() }
    @objc func neuerTresor() { heft.tresorAuf(.neu) }
    @objc func neuerOrdner() { heft.neuerOrdner() }
    @objc func sucheOeffnen() { Suche.zeige(self) }
    @objc func befehle() { Suche.zeigePalette(self) }
    @objc func leisteUmschalten() {
        let sichtbar = !UI.s.leisteZu || heft.blattTitel != nil
        heft.tresorZu(); heft.blattZu(); UI.s.leisteZu = sichtbar
    }
    @objc func verlaufUmschalten() { withAnimation(Bewegung.gleit) { heft.verlauf.toggle() } }
    @objc func websiteExport() { Task { await Website.exportiere(heft) } }
    @objc func tagesnotiz() { Vorlagen.tagesnotiz(heft) }
    @objc func terminalBefehl() { Verknuepfung.installiere(heft) }
    @objc func versionSichern() { Git.versionSichern(heft) }
    @objc func autoVersion(_ i: NSMenuItem) { Git.auto.toggle(); i.state = Git.auto ? .on : .off }
    @objc func zeigeSchreiben() { withAnimation(Bewegung.gleit) { heft.modus = .schreiben } }
    @objc func zeigeSeiten() { withAnimation(Bewegung.gleit) { heft.modus = .seiten } }
    @objc func zeigeGraph() { withAnimation(Bewegung.gleit) { heft.modus = heft.modus == .graph ? .schreiben : .graph } }   // noch einmal ⌘3: zurück
    @objc func vorigeSeite() { withAnimation(Bewegung.gleit) { heft.blaettere(-1) } }
    @objc func naechsteSeite() { withAnimation(Bewegung.gleit) { heft.blaettere(1) } }
    /// Im Graph heißt "zurück": zur Seite, von der man kam.
    @objc func zurueck() { heft.modus == .graph ? zeigeSchreiben() : withAnimation(Bewegung.gleit) { heft.gehe(-1) } }
    @objc func vor() { verlasseGraph(); withAnimation(Bewegung.gleit) { heft.gehe(1) } }
    private func verlasseGraph() { if heft.modus == .graph { zeigeSchreiben() } }

    /// ⌘F und ⌘G, während die Leiste den Fokus hat: sie gelten der offenen Seite.
    @objc func performFindPanelAction(_ i: Any?) {
        guard let v = fenster.contentView, let tv = Suche.textansicht(v) else { return }
        verlasseGraph(); fenster.makeFirstResponder(tv); tv.performFindPanelAction(i)
    }

    func baueMenue() {
        let bar = NSMenu()
        typealias Punkt = (titel: String, tun: Selector?, taste: String, mods: NSEvent.ModifierFlags)
        func p(_ titel: String, _ tun: Selector?, _ taste: String = "", _ mods: NSEvent.ModifierFlags = .command) -> Punkt { (titel, tun, taste, mods) }
        let strich = p("-", nil)
        @discardableResult func menue(_ titel: String, _ punkte: [Punkt]) -> NSMenu {
            let kopf = NSMenuItem(); bar.addItem(kopf)
            let m = NSMenu(title: titel); kopf.submenu = m
            for q in punkte {
                if q.titel == "-" { m.addItem(.separator()); continue }
                let i = NSMenuItem(title: q.titel, action: q.tun, keyEquivalent: q.taste)
                i.keyEquivalentModifierMask = q.mods
                // Suchen in der Seite geht an den Text; nur wenn der den Fokus nicht hat, landet es bei `performFindPanelAction` hier
                if let t = q.tun, t != #selector(App.performFindPanelAction(_:)), responds(to: t) { i.target = self }
                m.addItem(i)
            }
            return m
        }
        let auf = String(UnicodeScalar(NSUpArrowFunctionKey)!), ab = String(UnicodeScalar(NSDownArrowFunctionKey)!)

        let haus = menue("Heft", [p(T("Über Heft", "About Heft"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))), strich, p(T("Dienste", "Services"), nil), strich,
                                  p(T("Heft ausblenden", "Hide Heft"), #selector(NSApplication.hide(_:)), "h"), p(T("Andere ausblenden", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                                  p(T("Alle einblenden", "Show All"), #selector(NSApplication.unhideAllApplications(_:))), strich, p(T("Heft beenden", "Quit Heft"), #selector(NSApplication.terminate(_:)), "q")])
        let dienste = NSMenu(); haus.items[2].submenu = dienste; NSApp.servicesMenu = dienste

        menue(T("Ablage", "File"), [p(T("Neue Seite", "New Page"), #selector(App.neueSeite), "n"), p(T("Tagesnotiz", "Daily Note"), #selector(App.tagesnotiz), "d"), p(T("Neuer Ordner…", "New Folder…"), #selector(App.neuerOrdner), "N"),
                                    p(T("Word-Vorlage öffnen…", "Open Word Template…"), #selector(App.wordVorlage), "o"), p(T("Neuer Tresor…", "New Vault…"), #selector(App.neuerTresor)), p(T("Ordner als Tresor öffnen…", "Open Folder as Vault…"), #selector(App.ordnerWaehlen), "O"),
                                    p(T("PDF sichern", "Save PDF"), #selector(App.pdfSichern), "e"), p(T("Suchen…", "Search…"), #selector(App.sucheOeffnen), "k"), p(T("Schnellsuche", "Quick Search"), #selector(App.sucheOeffnen), "p"), strich,
                                    p(T("Version sichern", "Save Version"), #selector(App.versionSichern), "S"), p(T("Automatisch Versionen sichern", "Save Versions Automatically"), #selector(App.autoVersion(_:))), strich,
                                    p(T("Als Website exportieren…", "Export as Website…"), #selector(App.websiteExport)), p(T("Terminal-Befehl installieren…", "Install Terminal Command…"), #selector(App.terminalBefehl)), strich,
                                    p(T("Fenster schließen", "Close Window"), #selector(NSWindow.performClose(_:)), "w")])
        let bearbeiten = menue(T("Bearbeiten", "Edit"), [p(T("Widerrufen", "Undo"), Selector(("undo:")), "z"), p(T("Wiederholen", "Redo"), Selector(("redo:")), "Z"), strich,
                                    p(T("Ausschneiden", "Cut"), #selector(NSText.cut(_:)), "x"), p(T("Kopieren", "Copy"), #selector(NSText.copy(_:)), "c"), p(T("Einsetzen", "Paste"), #selector(NSText.paste(_:)), "v"), p(T("Alles auswählen", "Select All"), #selector(NSText.selectAll(_:)), "a"), strich,
                                    p(T("In Seite suchen…", "Find in Page…"), #selector(App.performFindPanelAction(_:)), "f"), p(T("Weitersuchen", "Find Next"), #selector(App.performFindPanelAction(_:)), "g"), p(T("Rückwärts suchen", "Find Previous"), #selector(App.performFindPanelAction(_:)), "G")])
        for (i, a) in zip(bearbeiten.items.suffix(3), [NSFindPanelAction.showFindPanel, .next, .previous]) { i.tag = Int(a.rawValue) }
        menue(T("Format", "Format"), [p(T("Fett", "Bold"), #selector(Textansicht.fett(_:)), "b"), p(T("Kursiv", "Italic"), #selector(Textansicht.kursiv(_:)), "i"), strich, p(T("Aufgabe abhaken", "Toggle To-do"), #selector(Textansicht.aufgabeUmschalten(_:)), "\r")])
        menue(T("Ansicht", "View"), [p(T("Schreiben", "Write"), #selector(App.zeigeSchreiben), "1"), p(T("Seiten", "Pages"), #selector(App.zeigeSeiten), "2"), p(T("Graph", "Graph"), #selector(App.zeigeGraph), "3"), strich,
                                     p(T("Zurück", "Back"), #selector(App.zurueck), "["), p(T("Vor", "Forward"), #selector(App.vor), "]"),
                                     p(T("Vorige Seite", "Previous Page"), #selector(App.vorigeSeite), auf, [.command, .option]), p(T("Nächste Seite", "Next Page"), #selector(App.naechsteSeite), ab, [.command, .option]), strich,
                                     p(T("Befehle…", "Command Palette…"), #selector(App.befehle), "P"), p(T("Verlauf", "History"), #selector(App.verlaufUmschalten), "y"), p(T("Seitenleiste ein/aus", "Toggle Sidebar"), #selector(App.leisteUmschalten), "s", [.command, .control]), strich,
                                     p(T("Vollbild ein/aus", "Toggle Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        NSApp.windowsMenu = menue(T("Fenster", "Window"), [p(T("Im Dock ablegen", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"), p(T("Zoomen", "Zoom"), #selector(NSWindow.performZoom(_:))), strich,
                                     p(T("Alle nach vorne bringen", "Bring All to Front"), #selector(NSApplication.arrangeInFront(_:)))])
        NSApp.mainMenu = bar
    }

    /// ⌘2, ⌘N oder ⌘[ bei offener Suche: erst die Suche zu, sonst läge sie über dem, was aufgeht.
    @objc func vorMenuebefehl(_ n: Notification) {
        guard Suche.offen, let i = n.userInfo?["MenuItem"] as? NSMenuItem, i.target === self,
              i.action != #selector(sucheOeffnen), i.action != #selector(befehle) else { return }   // die beiden schalten selbst um
        Suche.schliesse()
    }
}

extension App: NSMenuItemValidation {
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(zeigeSchreiben): i.state = heft.modus == .schreiben ? .on : .off
        case #selector(zeigeSeiten): i.state = heft.modus == .seiten ? .on : .off
        case #selector(zeigeGraph): i.state = heft.modus == .graph ? .on : .off
        case #selector(verlaufUmschalten): i.state = heft.verlauf ? .on : .off
        case #selector(autoVersion(_:)): i.state = Git.auto ? .on : .off
        case #selector(zurueck): return heft.modus == .graph || !heft.zurueck.isEmpty
        case #selector(vor): return !heft.vor.isEmpty
        case #selector(pdfSichern): return heft.seite != nil
        default: break
        }
        return true
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(testbetrieb ? .prohibited : .regular)
app.run()
