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
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in MainActor.assumeIsolated { e.window === self?.fenster && self?.esc(e.keyCode, e.modifierFlags) == true ? nil : e } }
        if testbetrieb {
            f.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            f.orderFrontRegardless()
            Task { if await Demo.versuche(self) { return }; if await TestlaufTasten.versuche(self) { return }; if await TestlaufHell.versuche(self) { return }; if await TestlaufSprache.versuche(self) { return }; if await TestlaufSuche.versuche(self) { return }; if await TestlaufVorlage.versuche(self) { return }; if await TestlaufBilder.versuche(self) { return }; if await TestlaufTempo.versuche(self) { return }; if await TestlaufGross.versuche(self) { return }; if await TestlaufCode.versuche(self) { return }; if await TestlaufPflege.versuche(self) { return }; if await TestlaufBloecke.versuche(self) { return }; if await TestlaufTabelle.versuche(self) { return }; if await TestlaufB.versuche(self) { return }; if await TestlaufVerweise.versuche(self) { return }; await Testlauf(self).los() }
        } else {
            f.center()
            if demoModus { f.orderFrontRegardless() } else { f.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }   // Demo stiehlt keinen Fokus
            if demoModus { Task { _ = await Demo.versuche(self) } }
        }
    }

    /// .docx auf das Dock-Symbol gezogen oder per „Öffnen mit“: Formatierung als Vorlage übernehmen, wie Cmd+O.
    func application(_ a: NSApplication, open urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == "docx" { Task { await heft.wordVorlage(u) } }
    }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { heft.sichern(); return .terminateNow }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    /// Esc im Graph: zurück zum Schreiben. Nicht in "Seiten": dort schreibt man weiter, Esc gehört dem Text.
    func esc(_ code: UInt16, _ mods: NSEvent.ModifierFlags) -> Bool {
        guard code == 53, mods.intersection([.command, .option, .control, .shift]).isEmpty, heft.modus == .graph, !Suche.offen, !Slash.offen else { return false }
        zeigeSchreiben(); return true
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
    @objc func neuerOrdner() { heft.neuerOrdner() }
    @objc func sucheOeffnen() { Suche.zeige(self) }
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
        menue(T("Ablage", "File"), [(T("Neue Seite", "New Page"), #selector(App.neueSeite), "n"), (T("Neuer Ordner…", "New Folder…"), #selector(App.neuerOrdner), "N"), (T("Word-Vorlage öffnen…", "Open Word Template…"), #selector(App.wordVorlage), "o"), (T("Ordner wählen…", "Choose Folder…"), #selector(App.ordnerWaehlen), "O"), (T("PDF sichern", "Save PDF"), #selector(App.pdfSichern), "e"), (T("Suchen…", "Search…"), #selector(App.sucheOeffnen), "k"), (T("Schnellsuche", "Quick Search"), #selector(App.sucheOeffnen), "p"), ("-", nil, ""), (T("Fenster schließen", "Close Window"), #selector(NSWindow.performClose(_:)), "w")])
        menue(T("Ansicht", "View"), [(T("Schreiben", "Write"), #selector(App.zeigeSchreiben), "1"), (T("Seiten", "Pages"), #selector(App.zeigeSeiten), "2"), (T("Graph", "Graph"), #selector(App.zeigeGraph), "3"),
                                     (T("Graph ein/aus", "Toggle Graph"), #selector(App.graphUmschalten), "g"), ("-", nil, ""),
                                     (T("Vorige Seite", "Previous Page"), #selector(App.vorigeSeite), String(UnicodeScalar(NSUpArrowFunctionKey)!)),
                                     (T("Nächste Seite", "Next Page"), #selector(App.naechsteSeite), String(UnicodeScalar(NSDownArrowFunctionKey)!))])
        if let ansicht = bar.items.last?.submenu {
            for i in ansicht.items where i.action != nil { i.target = self }
            for i in ansicht.items where i.action == #selector(App.vorigeSeite) || i.action == #selector(App.naechsteSeite) { i.keyEquivalentModifierMask = [.command, .option] }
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
