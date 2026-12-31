// Heft: Notion-artiger Editor über lokale Markdown-Dateien.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

let testbetrieb = ProcessInfo.processInfo.environment["HEFT_TEST"] != nil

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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in MainActor.assumeIsolated { e.window === self?.fenster && (self?.esc(e.keyCode, e.modifierFlags) == true || self?.tippe(e) == true) ? nil : e } }
        if testbetrieb {
            f.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            f.orderFrontRegardless()
            Task { if await Demo.versuche(self) { return }; if await TestlaufPalette.versuche(self) { return }; if await TestlaufVerlauf.versuche(self) { return }; if await TestlaufDiagramm.versuche(self) { return }; if await TestlaufLinks.versuche(self) { return }; if await TestlaufVorlagen.versuche(self) { return }; if await TestlaufWebsite.versuche(self) { return }; if await TestlaufTasten.versuche(self) { return }; if await TestlaufHell.versuche(self) { return }; if await TestlaufSprache.versuche(self) { return }; if await TestlaufSuche.versuche(self) { return }; if await TestlaufVorlage.versuche(self) { return }; if await TestlaufBilder.versuche(self) { return }; if await TestlaufTempo.versuche(self) { return }; if await TestlaufGross.versuche(self) { return }; if await TestlaufCode.versuche(self) { return }; if await TestlaufPflege.versuche(self) { return }; if await TestlaufBloecke.versuche(self) { return }; if await TestlaufTabelle.versuche(self) { return }; if await TestlaufB.versuche(self) { return }; if await TestlaufVerweise.versuche(self) { return }; if await TestlaufLeiste.versuche(self) { return }; if await TestlaufFehler.versuche(self) { return }; await Testlauf(self).los() }
        } else {
            f.center()
            if demoModus { f.orderFrontRegardless() } else { f.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }   // Demo stiehlt keinen Fokus
            if demoModus { Task { _ = await Demo.versuche(self) } }
        }
    }

    /// .docx auf das Dock-Symbol gezogen oder per „Öffnen mit“: Formatierung als Vorlage übernehmen, wie Cmd+O.
    func application(_ a: NSApplication, open urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == "docx" { Task { await heft.wordVorlage(u) } }
        for u in urls where u.scheme == "heft" { Verknuepfung.verarbeite(u, heft) }
        // Doppelklick im Finder: geht auf, wo sie liegt, auch außerhalb des Tresors. Mehrere auf einmal: Heft hat ein Fenster, die letzte bleibt offen.
        if let u = urls.last(where: { $0.isFileURL && Tresor.istSeite($0) }) {
            heft.tresorZu(); heft.blattZu()
            if heft.modus == .graph { withAnimation(Bewegung.auf) { heft.modus = .schreiben } }
            heft.oeffne(u)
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
        else if heft.fachOffen != nil, !(fenster.firstResponder is NSText) { heft.fachOffen = nil }   // im Text gehört Esc dem Editor
        else { return false }
        return true
    }

    /// Tasten, die kein Textfeld bekommt: ohne offene Seite (oder bevor das Titelfeld den Fokus hat) gehen sie ins Blatt.
    func tippe(_ e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .control]).isEmpty, heft.modus != .graph, heft.tresore.schritt == nil, !Suche.offen, !(fenster.firstResponder is NSText),
              let z = e.characters, let c = z.unicodeScalars.first, c.value > 32, c.value != 127, !(0xF700...0xF8FF).contains(c.value) else { return false }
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
    @objc func zeigeGraph() { withAnimation(Bewegung.gleit) { heft.modus = .graph } }
    @objc func vorigeSeite() { withAnimation(Bewegung.gleit) { heft.blaettere(-1) } }
    @objc func naechsteSeite() { withAnimation(Bewegung.gleit) { heft.blaettere(1) } }
    @objc func graphUmschalten() { withAnimation(Bewegung.gleit) { heft.modus = heft.modus == .graph ? .schreiben : .graph } }

    func baueMenue() {
        let bar = NSMenu()
        func menue(_ titel: String, _ punkte: [(String, Selector?, String)]) {
            let kopf = NSMenuItem(); bar.addItem(kopf)
            let m = NSMenu(title: titel); kopf.submenu = m
            for (t, s, k) in punkte { if t == "-" { m.addItem(.separator()) } else { m.addItem(NSMenuItem(title: t, action: s, keyEquivalent: k)) } }
            m.items.forEach { if $0.action == #selector(App.neueSeite) || $0.action == #selector(App.wordVorlage) || $0.action == #selector(App.pdfSichern) || $0.action == #selector(App.sucheOeffnen) || $0.action == #selector(App.graphUmschalten) { $0.target = self } }
        }
        menue("Heft", [(T("Heft beenden", "Quit Heft"), #selector(NSApplication.terminate(_:)), "q")])
        menue(T("Ablage", "File"), [(T("Neue Seite", "New Page"), #selector(App.neueSeite), "n"), (T("Tagesnotiz", "Daily Note"), #selector(App.tagesnotiz), "d"), (T("Neuer Ordner…", "New Folder…"), #selector(App.neuerOrdner), "N"), (T("Word-Vorlage öffnen…", "Open Word Template…"), #selector(App.wordVorlage), "o"), (T("Neuer Tresor…", "New Vault…"), #selector(App.neuerTresor), ""), (T("Ordner als Tresor öffnen…", "Open Folder as Vault…"), #selector(App.ordnerWaehlen), "O"), (T("PDF sichern", "Save PDF"), #selector(App.pdfSichern), "e"), (T("Suchen…", "Search…"), #selector(App.sucheOeffnen), "k"), (T("Schnellsuche", "Quick Search"), #selector(App.sucheOeffnen), "p"), ("-", nil, ""), (T("Version sichern", "Save Version"), #selector(App.versionSichern), "S"), (T("Automatisch Versionen sichern", "Save Versions Automatically"), #selector(App.autoVersion(_:)), ""), ("-", nil, ""), (T("Als Website exportieren…", "Export as Website…"), #selector(App.websiteExport), ""), (T("Terminal-Befehl installieren…", "Install Terminal Command…"), #selector(App.terminalBefehl), ""), ("-", nil, ""), (T("Fenster schließen", "Close Window"), #selector(NSWindow.performClose(_:)), "w")])
        menue(T("Ansicht", "View"), [(T("Schreiben", "Write"), #selector(App.zeigeSchreiben), "1"), (T("Seiten", "Pages"), #selector(App.zeigeSeiten), "2"), (T("Graph", "Graph"), #selector(App.zeigeGraph), "3"),
                                     (T("Graph ein/aus", "Toggle Graph"), #selector(App.graphUmschalten), "g"), (T("Befehle…", "Command Palette…"), #selector(App.befehle), "P"), (T("Verlauf", "History"), #selector(App.verlaufUmschalten), "y"), (T("Seitenleiste ein/aus", "Toggle Sidebar"), #selector(App.leisteUmschalten), "s"), ("-", nil, ""),
                                     (T("Vorige Seite", "Previous Page"), #selector(App.vorigeSeite), String(UnicodeScalar(NSUpArrowFunctionKey)!)),
                                     (T("Nächste Seite", "Next Page"), #selector(App.naechsteSeite), String(UnicodeScalar(NSDownArrowFunctionKey)!))])
        if let ablage = bar.items.first(where: { $0.submenu?.title == T("Ablage", "File") })?.submenu {
            for i in ablage.items where i.action == #selector(App.versionSichern) || i.action == #selector(App.autoVersion(_:)) || i.action == #selector(App.terminalBefehl) || i.action == #selector(App.tagesnotiz) || i.action == #selector(App.websiteExport) { i.target = self }
            ablage.items.first { $0.action == #selector(App.autoVersion(_:)) }?.state = Git.auto ? .on : .off
        }
        if let ansicht = bar.items.last?.submenu {
            for i in ansicht.items where i.action != nil { i.target = self }
            for i in ansicht.items where i.action == #selector(App.vorigeSeite) || i.action == #selector(App.naechsteSeite) { i.keyEquivalentModifierMask = [.command, .option] }
            ansicht.items.first { $0.action == #selector(App.leisteUmschalten) }?.keyEquivalentModifierMask = [.command, .control]
        }
        menue(T("Bearbeiten", "Edit"), [(T("Widerrufen", "Undo"), Selector(("undo:")), "z"), (T("Wiederholen", "Redo"), Selector(("redo:")), "Z"), ("-", nil, ""),
                             (T("Ausschneiden", "Cut"), #selector(NSText.cut(_:)), "x"), (T("Kopieren", "Copy"), #selector(NSText.copy(_:)), "c"), (T("Einsetzen", "Paste"), #selector(NSText.paste(_:)), "v"), (T("Alles auswählen", "Select All"), #selector(NSText.selectAll(_:)), "a"), ("-", nil, ""),
                             (T("In Seite suchen…", "Find in Page…"), #selector(NSTextView.performFindPanelAction(_:)), "f")])
        menue(T("Format", "Format"), [(T("Fett", "Bold"), #selector(Textansicht.fett(_:)), "b"), (T("Kursiv", "Italic"), #selector(Textansicht.kursiv(_:)), "i"), ("-", nil, ""), (T("Aufgabe abhaken", "Toggle To-do"), #selector(Textansicht.aufgabeUmschalten(_:)), "\r")])
        bar.items.compactMap(\.submenu).flatMap(\.items).filter { $0.action == #selector(NSTextView.performFindPanelAction(_:)) }.forEach { $0.tag = Int(NSFindPanelAction.showFindPanel.rawValue) }
        NSApp.mainMenu = bar
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(testbetrieb ? .prohibited : .regular)
app.run()
