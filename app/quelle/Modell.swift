import SwiftUI
import AppKit
import QuartzCore

enum Modus { case schreiben, seiten, graph }
enum PdfStand { case ruhe, laeuft, fertig }

struct Vorschau {
    var bilder: [A4Seite] = []
    var schrift = "", groesse = "", zeilenabstand = 1.0
    var fehler: String?
}

final class Heft: ObservableObject {
    @Published var baum: [Knoten] = []
    @Published var fachOffen: String?         // Fach der zweiten Ebene der Leiste ("" = ohne Fach), nil = Übersicht
    @Published var ziel = ""                  // Ordner, in dem ⌘N anlegt, relativ zum Tresor
    @Published var aufgeklappt: Set<String> = []   // offene Projektordner, relativ zum Tresor
    @Published var blattTitel: String?        // Titel im Neue-Seite-Blatt, nil = zu
    @Published var blattMeldung: String?
    @Published var blattN = 0                 // zählt Ablehnungen: löst das Schütteln aus
    @Published var modus: Modus = .schreiben { didSet { if modus == .seiten { vorschauPlanen(sofort: true) }; if modus == .graph { sichern() } } }
    let graph = GraphModell()
    @Published var ungesichert = false
    @Published var verlauf = false            // Verlauf-Panel (⌘Y)
    let verlaufModell = VerlaufModell()
    let tresore = TresorModell()
    @Published var vorschau = Vorschau()
    @Published var aktuelleSeite = 1
    @Published var meldung: String?
    @Published var pdf = PdfStand.ruhe
    @Published var fehlerN = 0               // zählt PDF-Fehler: löst das Schütteln aus
    @Published var laedt = false             // Seitenvorschau wird gesetzt (Skelett, mind. 250 ms)
    private var ladeStart = 0.0

    @Published private(set) var zurueck: [URL] = []   // ⌘[, das Nächste steht hinten
    @Published private(set) var vor: [URL] = []       // ⌘]
    private var wandert = 0                   // -1/1, während `gehe` öffnet
    let wisch = Wisch()

    @Published private(set) var seite: URL?   // geöffnete Datei
    @Published var code: URL?                 // geöffnetes Skript (nur lesen), verdeckt die Seite
    @Published var abgabe: String?            // "JJJJ-MM-TT" aus dem Kopf
    @Published var vorlageName = ""
    private(set) var verwaist = false         // Datei wurde von außen gelöscht oder umbenannt: nie neu anlegen
    var ladeBehalten = false                  // Editor lädt neu und hält Cursor und Scrollstand
    var versatzAb = 0, versatz = 0            // Cursor ab dieser Stelle um `versatz` verschieben (Kopf wurde länger)
    private var stand: (datum: Date?, daten: Data)?
    private var konfliktZiel: URL?
    private(set) var ladeId = 0
    private(set) var richtung = 1            // 1 = neue Seite steht in der Leiste unter der alten
    private(set) var text = ""
    private var nachziehen = false           // Textspeicher geändert, `textGeaendert` kam noch nicht: erst dann den ganzen Text vergleichen
    private var sichernTimer: Timer?
    private var vorschauTimer: Timer?
    private var lauf = 0, leseLauf = 0
    private var beobachter: Beobachter?
    private let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("heft-\(ProcessInfo.processInfo.processIdentifier)")

    /// Klick auf einen Knoten im Graphen: zurück ins Schreiben (Feder) und Seite öffnen.
    func oeffneGraph(_ id: String) {
        withAnimation(Bewegung.auf) { modus = .schreiben }
        oeffne(Tresor.wurzel.appendingPathComponent(id))
    }

    init() {
        graph.onClick = { [weak self] id in self?.oeffneGraph(id) }
        Tresor.anlegen()
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        neuLesen()
        beobachter = Beobachter(Tresor.wurzel) { [weak self] in self?.neuLesenHinten() }
        // Undo/Redo ändern nur den Textspeicher; didChangeNotification kommt dabei nicht verlässlich. Danach Modell nachziehen.
        NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, let ts = n.object as? NSTextStorage, ts.editedMask.contains(.editedCharacters) else { return }
                self.nachziehen = true
                DispatchQueue.main.async {
                    guard self.nachziehen, let tv = NSApp.windows.lazy.compactMap({ self.textansicht($0.contentView) }).first, tv.textStorage === ts, !(tv.string as NSString).isEqual(to: self.text) else { return }
                    NotificationCenter.default.post(name: NSText.didChangeNotification, object: tv)
                }
            }
        }
    }

    deinit { try? FileManager.default.removeItem(at: tmp) }

    func neuLesen() {
        leseLauf += 1   // ein noch laufendes Lesen im Hintergrund ist damit überholt
        baum = Tresor.lies(); _ = pruefeExtern(voll: false)
        pruefeZiel()
        verweiseNeu(Verweise.liste(baum, Tresor.wurzel))
    }

    /// Meldung vom Dateisystem (auch nach jedem eigenen Sichern): Ordner im Hintergrund lesen, bei vielen Dateien stünde sonst beim Tippen alles.
    private func neuLesenHinten() {
        _ = pruefeExtern(voll: false)
        vorschauPlanen()   // eine außerhalb geänderte Formatvorlage soll in "Seiten" gleich zu sehen sein
        leseLauf += 1
        let mein = leseLauf, w = Tresor.wurzel, alt = baum
        Task.detached(priority: .userInitiated) {
            let b = Tresor.lies(w), l = Verweise.liste(b, w), gleich = b == alt
            await MainActor.run { [weak self] in
                guard let self, mein == self.leseLauf else { return }
                if !gleich { self.baum = b; self.pruefeZiel() }
                self.verweiseNeu(l)
            }
        }
    }

    /// Verweise lösen sich neu auf, sobald Seiten dazukommen oder verschwinden
    private func verweiseNeu(_ l: [Verweise.Name]) {
        if Verweise.setze(l), let tv = NSApp.windows.lazy.compactMap({ self.textansicht($0.contentView) }).first { tv.neuGestalten?() }
    }

    /// Klick auf [[Ziel]]: öffnet die Seite; gibt es sie nicht, wird sie im Ordner der offenen Seite (bei "Ordner/Name" ab Tresor) angelegt.
    func oeffneVerweis(_ ziel: String) {
        if let r = Verweise.loese(ziel) { oeffne(Tresor.wurzel.appendingPathComponent(r + ".md")); return }
        let name = ziel.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !name.isEmpty, !name.contains("..") else { return }
        let basis = name.contains("/") ? Tresor.wurzel : (seite?.deletingLastPathComponent() ?? Tresor.wurzel)
        let url = basis.appendingPathComponent(name + ".md")
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url, options: .withoutOverwriting) } } catch { meldung = error.localizedDescription; return }
        neuLesen()
        oeffne(url)
    }

    // MARK: Änderung von außen

    private func datum(_ u: URL) -> Date? { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }

    private func konfliktDatei(_ s: URL) -> URL {
        let o = s.deletingLastPathComponent(), n = s.deletingPathExtension().lastPathComponent
        var u = o.appendingPathComponent("\(n) (Heft-Konflikt).md"), i = 2
        while FileManager.default.fileExists(atPath: u.path) { u = o.appendingPathComponent("\(n) (Heft-Konflikt \(i)).md"); i += 1 }
        return u
    }

    /// Wo und warum der Text zuletzt gerettet wurde. Überlebt das Öffnen der nächsten Seite.
    var rettung: String?
    private var crlf = false            // Zeilenenden der offenen Datei
    private var aufPlatte: String { crlf ? text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n") : text }

    /// Rettet den Text in eine Konfliktdatei: neben der Seite, sonst im Tresor, sonst im Anwendungsordner.
    /// Überschreibt nur die eigene frühere Rettungsdatei. false = nirgends.
    @discardableResult
    private func konfliktSichern(neu: Bool, grund: String) -> Bool {
        guard let s = seite else { return false }
        let fm = FileManager.default
        let gerettet = testbetrieb ? URL(fileURLWithPath: ProcessInfo.processInfo.environment["HEFT_OUT"] ?? NSTemporaryDirectory()).appendingPathComponent("Gerettet")
            : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Heft/Gerettet")
        var kurz = s
        while kurz.deletingPathExtension().lastPathComponent.utf8.count > 180 { kurz = kurz.deletingLastPathComponent().appendingPathComponent(String(kurz.deletingPathExtension().lastPathComponent.dropLast()) + ".md") }
        var fehler: Error?
        var ziele = [kurz.deletingLastPathComponent(), Tresor.wurzel, gerettet].map { konfliktDatei($0.appendingPathComponent(kurz.lastPathComponent)) }
        if !neu, let k = konfliktZiel { ziele.insert(k, at: 0) }
        for z in ziele {
            if z.deletingLastPathComponent().path == gerettet.path { try? fm.createDirectory(at: gerettet, withIntermediateDirectories: true) }
            do { try Sichern.schreibe(aufPlatte, nach: z) } catch let e { fehler = e; continue }
            konfliktZiel = z
            let o = z.deletingLastPathComponent().path, n = z.deletingPathExtension().lastPathComponent
            let ort = o == s.deletingLastPathComponent().path ? T("daneben", "next to it") : "in " + (o as NSString).abbreviatingWithTildeInPath
            rettung = grund + " " + T("Deine Fassung liegt als „\(n)“ \(ort).", "Your version is saved as “\(n)” \(ort).")
            meldung = rettung
            return true
        }
        meldung = T("Sichern fehlgeschlagen: ", "Saving failed: ") + (fehler?.localizedDescription ?? "")
        return false
    }

    /// Prüft Änderungsdatum (und beim Sichern immer den Inhalt) der offenen Datei. true = es wurde etwas behandelt.
    @discardableResult
    func pruefeExtern(voll: Bool) -> Bool {
        guard let s = seite, !verwaist else { return false }
        guard FileManager.default.fileExists(atPath: s.path) else {
            verwaist = true
            let weg = T("„\(s.deletingPathExtension().lastPathComponent)“ wurde gelöscht oder umbenannt. Heft legt sie nicht neu an.", "“\(s.deletingPathExtension().lastPathComponent)” was deleted or renamed. Heft will not recreate it.")
            meldung = weg
            if ungesichert, konfliktSichern(neu: true, grund: weg) { ungesichert = false }
            return true
        }
        let d = datum(s)
        if !voll, d == stand?.datum { return false }
        guard let daten = try? Data(contentsOf: s) else { return false }
        if daten == stand?.daten { stand = (d, daten); return false }
        guard let fremd = String(data: daten, encoding: .utf8) else {
            // nicht lesbar: die fremde Datei bleibt, die eigene Fassung geht daneben. `stand` bleibt alt, damit nie darüber gesichert wird
            guard ungesichert else { return false }
            if konfliktSichern(neu: false, grund: T("Die Datei wurde außerhalb geändert und ist kein UTF-8 mehr.", "The file was changed outside Heft and is no longer UTF-8.")) { ungesichert = false }
            return true
        }
        if ungesichert {
            // Rettung gescheitert: eigenen Text behalten, die fremde Fassung nicht laden und nicht überschreiben
            guard konfliktSichern(neu: true, grund: T("Die Datei wurde außerhalb geändert.", "The file was changed outside Heft.")) else { return true }
            konfliktZiel = nil
        } else { meldung = nil }
        (text, crlf) = Sichern.lf(fremd); stand = (d, daten); ungesichert = false; sichernTimer?.invalidate()
        ladeBehalten = true; versatzAb = 0; versatz = 0; ladeId += 1
        eigenschaftenLesen(); vorschauPlanen(sofort: true)
        return true
    }

    private func eigenschaftenLesen() {
        abgabe = Kopf.feld("abgabe", in: text)
        if let s = seite { vorlageName = Kopf.vorlageName(fuer: s) }
    }

    func setzeAbgabe(_ d: Date) { kopfAendern(Kopf.setze(text, "abgabe", Kopf.datum.string(from: d)).text) }
    func entferneAbgabe() { kopfAendern(Kopf.entferne(text, "abgabe")) }

    private func textansicht(_ v: NSView?) -> Textansicht? {
        if let t = v as? Textansicht { return t }
        for k in v?.subviews ?? [] { if let t = textansicht(k) { return t } }
        return nil
    }

    /// Ändert nur die geänderte Stelle über den Textspeicher, damit Undo (⌘Z) das Datum zurücknimmt.
    func kopfAendern(_ neu: String) {
        let alt = text, neu = Sichern.lf(neu).text
        guard neu != alt else { return }
        let a = Array(alt.utf16), n = Array(neu.utf16)
        var p = 0
        while p < min(a.count, n.count), a[p] == n[p] { p += 1 }
        if p > 0, UTF16.isLeadSurrogate(a[p - 1]) { p -= 1 }   // nie mitten in einem Emoji schneiden
        var e = 0
        while e < min(a.count, n.count) - p, a[a.count - 1 - e] == n[n.count - 1 - e] { e += 1 }
        if e > 0, UTF16.isTrailSurrogate(a[a.count - e]) { e -= 1 }
        let r = NSRange(location: p, length: a.count - p - e), ersatz = String(decoding: n[p..<(n.count - e)], as: UTF16.self)
        guard let tv = NSApp.windows.lazy.compactMap({ self.textansicht($0.contentView) }).first, tv.string == alt, tv.shouldChangeText(in: r, replacementString: ersatz) else {
            // ohne Editor: Text setzen und Editor neu laden (ohne Undo)
            textGeaendert(neu)
            ladeBehalten = true; versatzAb = p; versatz = n.count - a.count; ladeId += 1
            return
        }
        tv.textStorage?.replaceCharacters(in: r, with: ersatz)
        tv.didChangeText()
    }

    /// Getippter, noch nicht übernommener Titel. Er gilt der offenen Seite und wird vor jedem Wechsel angewendet.
    var titelEntwurf: String?

    /// Liefert die Meldung des Umbenennens, sonst nil.
    @discardableResult
    func titelUebernehmen() -> String? {
        guard let n = titelEntwurf else { return nil }
        titelEntwurf = nil; meldung = nil
        umbenennen(n)
        return meldung
    }

    /// Titel geändert: benennt die Datei um. `/` und `:` sowie vorhandene Namen werden abgelehnt. Gibt den gültigen Namen zurück (zum Zurücksetzen des Feldes).
    @discardableResult
    func umbenennen(_ roh: String) -> String {
        titelEntwurf = nil
        guard let s = seite, !verwaist else { return roh }
        let alt = s.deletingPathExtension().lastPathComponent
        let n = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != alt else { return alt }
        guard sichern() else { return alt }
        let endung = "." + s.pathExtension
        let ziel = s.deletingLastPathComponent().appendingPathComponent(n + endung)
        switch Tresor.pruefeName(n, endung: endung, in: s.deletingLastPathComponent(), ausser: s.lastPathComponent) {   // ausser: nur die Schreibweise ändern geht
        case .leer, .zeichen: meldung = T("Im Titel sind / : [ ] | nicht erlaubt, und er darf nicht mit „.“ beginnen.", "/ : [ ] | are not allowed in the title, and it must not start with “.”."); return alt
        case .vorhanden: meldung = T("„\(n)“ gibt es schon.", "“\(n)” already exists."); return alt
        case nil: break
        }
        let altRel = Verweise.rel(s)
        do { try FileManager.default.moveItem(at: s, to: ziel) } catch { meldung = error.localizedDescription; return alt }
        zurueck = zurueck.map { $0.path == s.path ? ziel : $0 }; vor = vor.map { $0.path == s.path ? ziel : $0 }
        seite = ziel; meldung = rettung
        let z = Self.rel(ziel).isEmpty ? 0 : verweiseNachziehen(von: altRel, auf: n)   // Seite außerhalb des Tresors: gleichnamige Verweise meinen nicht sie
        neuLesen()
        if z > 0 { meldung = T("\(z) Verweis\(z == 1 ? "" : "e") auf „\(n)“ angepasst.", "Updated \(z) link\(z == 1 ? "" : "s") to “\(n)”.") }
        return n
    }

    /// Nach dem Umbenennen: [[alt]], [[Ordner/alt]] und [[alt|Text]] in allen Seiten auf den neuen Namen setzen. Gibt die Zahl der Änderungen zurück.
    /// shortcut: ein Verweis zählt als "auf diese Seite", wenn sein Ziel auf deren Pfad endet; bei zwei gleichnamigen Seiten in verschiedenen Ordnern trifft [[Name]] beide.
    func verweiseNachziehen(von altRel: String, auf neu: String) -> Int {
        let altF = Verweise.falte(altRel)
        let muster = try! NSRegularExpression(pattern: "\\[\\[([^\\]|\\n]+?)(\\|[^\\]\\n]*)?\\]\\]")
        var zahl = 0
        guard let e = FileManager.default.enumerator(at: Tresor.wurzel, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return 0 }
        for case let u as URL in e where u.pathExtension.lowercased() == "md" {
            guard let t = try? String(contentsOf: u, encoding: .utf8), t.contains("[[") else { continue }
            let ns = t as NSString
            var out = t, n = 0, code: [[Int]]?
            for m in muster.matches(in: t, range: NSRange(location: 0, length: ns.length)).reversed() {
                let ziel = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                var zf = Verweise.falte(ziel); if zf.hasSuffix(".md") { zf.removeLast(3) }
                guard altF == zf || altF.hasSuffix("/" + zf) else { continue }
                // Verweise in Code sind Beispiele. Ohne Antwort des Kerns die Datei lieber nicht anfassen
                if code == nil { code = Kern.rufe(["code", u.path])["bereiche"] as? [[Int]] }
                guard let c = code else { break }
                if c.contains(where: { m.range.location >= $0[0] && m.range.location < $0[1] }) { continue }
                let ordner = ziel.contains("/") ? String(ziel[...ziel.lastIndex(of: "/")!]) : ""
                out = (out as NSString).replacingCharacters(in: m.range(at: 1), with: ordner + neu); n += 1
            }
            guard n > 0 else { continue }
            if (try? Sichern.schreibe(out, nach: u)) != nil { zahl += n }
        }
        // offene Seite verweist auf sich selbst: Editor-Text nachziehen, sonst überschreibt das nächste Sichern die Änderung
        _ = pruefeExtern(voll: true)
        return zahl
    }

    /// Neuer Ordner, Name per Dialog. Ohne Angabe: in der Übersicht ein neues Fach, im Fach ein Ordner darin.
    func neuerOrdner(in rel: String? = nil) {
        let wo = rel ?? fachOffen ?? ""
        let a = NSAlert(); a.messageText = wo.isEmpty ? T("Neues Fach", "New Subject") : T("Neuer Ordner", "New Folder"); a.addButton(withTitle: T("Anlegen", "Create")); a.addButton(withTitle: T("Abbrechen", "Cancel"))
        a.informativeText = "In " + ([Tresor.wurzel.lastPathComponent] + (wo.isEmpty ? [] : [wo])).joined(separator: "/")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); f.placeholderString = T("Name", "Name"); a.accessoryView = f
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        ordnerAnlegen(f.stringValue, in: wo)
    }

    @discardableResult
    func ordnerAnlegen(_ roh: String, in wo: String) -> Bool {
        let n = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        switch Tresor.pruefeName(n, in: ordnerURL(wo)) {
        case .leer, .zeichen: meldung = T("Ungültiger Ordnername.", "Invalid folder name."); return false
        case .vorhanden: meldung = T("„\(n)“ gibt es schon.", "“\(n)” already exists."); return false
        case nil: break
        }
        do { try FileManager.default.createDirectory(at: ordnerURL(wo).appendingPathComponent(n, isDirectory: true), withIntermediateDirectories: false) } catch { meldung = error.localizedDescription; return false }
        meldung = nil
        neuLesen()
        ziel = wo.isEmpty ? n : wo + "/" + n; zeige(ziel); UI.s.leisteZu = false
        return true
    }

    // MARK: Auswahl

    func waehle(_ k: Knoten) {
        guard k.ordner else { oeffne(k.url); return }
        let rel = Self.rel(k.url)
        if !rel.contains("/") { oeffneFach(rel) }
        else if aufgeklappt.contains(rel) { aufgeklappt.remove(rel) } else { aufgeklappt.insert(rel) }
    }

    func oeffne(_ url: URL) {
        var url = url
        let war = seite?.path, hinweis = titelUebernehmen()
        if url.path == war, let s = seite { url = s }   // die offene Seite selbst wurde gerade umbenannt
        guard sichern() else { return }
        let vorher = code ?? seite
        if !Tresor.istSeite(url) { code = url; merke(vorher, url); folge(url); meldung = rettung ?? hinweis; return }
        code = nil
        guard let daten = try? Data(contentsOf: url), let t = String(data: daten, encoding: .utf8) else { meldung = rettung ?? T("„\(url.lastPathComponent)“ lässt sich nicht lesen.", "“\(url.lastPathComponent)” cannot be read."); return }
        meldung = rettung ?? hinweis
        merke(vorher, url)
        let reihe = Self.seitenFolge(baum)
        if let a = seite.flatMap({ Self.stelle($0, reihe) }), let b = Self.stelle(url, reihe) { richtung = b < a ? -1 : 1 } else { richtung = 1 }
        folge(url)
        seite = url; (text, crlf) = Sichern.lf(t); ladeBehalten = false; ladeId += 1; ungesichert = false
        verwaist = false; konfliktZiel = nil; stand = (datum(url), daten)
        eigenschaftenLesen()
        vorschauPlanen(sofort: true)
    }

    /// ⌘[ und ⌘]: wie im Browser. Was es nicht mehr gibt, wird übersprungen.
    func gehe(_ d: Int) {
        let offen = (code ?? seite)?.path, fehlt = { (u: URL) in !FileManager.default.fileExists(atPath: u.path) }
        zurueck.removeAll(where: fehlt); vor.removeAll(where: fehlt)
        while let l = zurueck.last, l.path == offen { zurueck.removeLast() }
        while let l = vor.last, l.path == offen { vor.removeLast() }
        guard let ziel = d < 0 ? zurueck.last : vor.last else { return }
        wandert = d; defer { wandert = 0 }
        oeffne(ziel)
    }

    /// Aus `oeffne`, sobald feststeht, dass die Seite aufgeht.
    private func merke(_ vorher: URL?, _ neu: URL) {
        guard vorher?.path != neu.path else { return }
        switch wandert {
        case -1: zurueck.removeLast(); if let vorher { vor.append(vorher) }
        case 1: vor.removeLast(); if let vorher { zurueck.append(vorher) }
        default: if let vorher { zurueck.append(vorher); vor = [] }
        }
    }

    /// Stelle einer Seite in der Liste. Symlinks erst auflösen, wenn der Pfad so nicht vorkommt: bei 2000 Seiten kostet das fast ein ganzes Bild je Taste.
    private static func stelle(_ u: URL, _ l: [Knoten]) -> Int? {
        if let i = l.firstIndex(where: { $0.url.path == u.path }) { return i }
        let ziel = u.resolvingSymlinksInPath()
        return l.firstIndex { $0.url.resolvingSymlinksInPath() == ziel }
    }

    /// Ziel und offenes Fach folgen dem, was geöffnet wird.
    private func folge(_ url: URL) {
        let ordner = Self.rel(url.deletingLastPathComponent()), f = Self.fach(ordner)
        ziel = f
        if fachOffen != nil { fachOffen = f }
        zeige(ordner)
    }

    /// Seite, Skript oder Ordner in den Papierkorb (im Finder "Zurücklegen"). Vorher sichern, damit der Papierkorb die letzte Fassung hat.
    @discardableResult
    func loeschen(_ k: Knoten) -> URL? { loeschen(k.url) }

    @discardableResult
    func loeschen(_ url: URL) -> URL? {
        guard sichern() else { return nil }
        let name = Tresor.istSeite(url) ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        let drin = { (u: URL?) in u.map { $0.path == url.path || $0.path.hasPrefix(url.path + "/") } ?? false }
        var weg: NSURL?
        do { try FileManager.default.trashItem(at: url, resultingItemURL: &weg) } catch { meldung = T("Löschen fehlgeschlagen: ", "Delete failed: ") + error.localizedDescription; return nil }
        if drin(seite) || drin(code) {
            sichernTimer?.invalidate(); vorschauTimer?.invalidate(); lauf += 1; laedt = false
            seite = nil; code = nil; text = ""; ungesichert = false; titelEntwurf = nil; vorschau = Vorschau(); ladeId += 1
        }
        meldung = T("„\(name)“ liegt im Papierkorb.", "“\(name)” is in the Trash.")
        neuLesen()
        return weg as URL?
    }

    /// Vorhandenen Ordner als Tresor öffnen (Tresorname links oben oder Ablage > Ordner als Tresor öffnen…).
    func ordnerWaehlen() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = Tresor.wurzel.deletingLastPathComponent(); p.prompt = T("Öffnen", "Open")
        p.message = T("Ordner als Tresor öffnen: Heft zeigt die Markdown-Seiten darin und verändert nichts, bis du schreibst.", "Open a folder as a vault: Heft shows the Markdown pages inside it and changes nothing until you write.")
        if p.runModal() == .OK, let u = p.url { wechsleTresor(u) }
    }

    /// Bleibt über Neustarts. false = nichts gewechselt (Ordner weg oder die offene Seite ließ sich nicht sichern).
    @discardableResult func wechsleTresor(_ u: URL) -> Bool {
        guard Tresor.istOrdner(u) else { tresore.frischeAuf(); meldung = T("Den Ordner „\(u.lastPathComponent)“ gibt es nicht mehr.", "The folder “\(u.lastPathComponent)” no longer exists."); return false }
        if TresorModell.gleich(u, Tresor.wurzel) { tresorZu(); return true }
        titelUebernehmen()
        guard sichern() else { return false }
        Tresor.setze(u)
        sichernTimer?.invalidate(); vorschauTimer?.invalidate(); lauf += 1; laedt = false   // laufende Vorschau des alten Ordners verwerfen
        seite = nil; code = nil; text = ""; ungesichert = false; meldung = rettung; modus = .schreiben; vorschau = Vorschau(); aktuelleSeite = 1
        fachOffen = nil; ziel = ""; aufgeklappt = []; blattTitel = nil; blattMeldung = nil; zurueck = []; vor = []
        Suche.seiten = []   // sonst fände ⌘K bis zum Neulesen Seiten des alten Tresors
        neuLesen()
        beobachter = Beobachter(Tresor.wurzel) { [weak self] in self?.neuLesenHinten() }
        ladeId += 1
        tresore.aufnehmen(u); tresorZu()
        return true
    }

    /// ⌥⌘↑/↓: vorige/nächste Seite im Fach der offenen Seite, in der Reihenfolge der Leiste (auch aus zugeklappten Projekten). ↑/↓ in der Leiste: im gezeigten Fach.
    func blaettere(_ d: Int, in gezeigt: String? = nil) {
        let offen = code ?? seite   // bei offenem Skript bleibt `seite` auf der letzten Seite stehen
        let f = gezeigt ?? offen.map { fach(von: $0) } ?? fachOffen ?? Self.fach(ziel)
        let l = Self.seitenFolge(f.isEmpty ? baum.filter { !$0.ordner } : kinder(f) ?? [])
        guard !l.isEmpty else { return }
        let i = offen.flatMap { Self.stelle($0, l) }
        let neu = i.map { max(0, min(l.count - 1, $0 + d)) } ?? (d > 0 ? 0 : l.count - 1)
        if neu != i { oeffne(l[neu].url) }
    }

    /// Netz für Text ohne offene Seite: "Unbenannt.md" (oder "Unbenannt 2.md" ...) im sichtbaren Ziel.
    private func neueDatei(_ inhalt: String) -> URL? {
        let ordner = ordnerURL(ziel)
        var n = 1
        while true {
            let url = ordner.appendingPathComponent(n == 1 ? "Unbenannt.md" : "Unbenannt \(n).md")
            do { try Data(inhalt.utf8).write(to: url, options: .withoutOverwriting); neuLesen(); return url }
            catch let e as CocoaError where e.code == .fileWriteFileExists { n += 1 }
            catch { meldung = error.localizedDescription; return nil }
        }
    }

    /// Word-Datei als Vorlage: neuer Ordner mit ihrem Namen, ihre Formatierung als formatvorlage.toml, darin eine leere Seite.
    func wordVorlage(_ docx: URL) async {
        let fm = FileManager.default
        let name = docx.deletingPathExtension().lastPathComponent
        var ordner = Tresor.wurzel.appendingPathComponent(name)
        var n = 2
        while fm.fileExists(atPath: ordner.path) { ordner = Tresor.wurzel.appendingPathComponent("\(name) \(n)"); n += 1 }
        do { try fm.createDirectory(at: ordner, withIntermediateDirectories: true) } catch { meldung = error.localizedDescription; return }
        let (von, nach) = (docx.path, ordner.appendingPathComponent("formatvorlage.toml").path)
        let r = await Task.detached { Kern.rufe(["vorlage-docx", von, nach]) }.value
        guard r["ok"] as? Bool == true else { try? fm.removeItem(at: ordner); meldung = r["error"] as? String ?? T("Word-Datei nicht lesbar.", "Word file cannot be read."); return }
        let seite = ordner.appendingPathComponent("Unbenannt.md")
        do { try Data().write(to: seite, options: .withoutOverwriting) } catch { meldung = error.localizedDescription; return }
        meldung = nil
        neuLesen()
        oeffne(seite)
        fachOffen = ordner.lastPathComponent
    }

    // MARK: Text und Sichern

    func textGeaendert(_ neu: String) {
        // Getippt, ohne dass eine Seite offen ist: sofort eine Seite dafür anlegen, sonst geht der Text verloren.
        // Editor nicht neu laden (kein oeffne), damit Cursor und Text bleiben, wo sie sind.
        if seite == nil, code == nil, !neu.isEmpty {
            guard let url = neueDatei(neu) else { return }
            seite = url; crlf = false; verwaist = false; konfliktZiel = nil; stand = (datum(url), Data(neu.utf8)); eigenschaftenLesen()
        }
        text = neu; nachziehen = false
        // @Published meldet auch gleiche Werte: ohne Vergleich baute jede Taste die ganze Oberfläche neu auf
        let a = Kopf.feld("abgabe", in: neu)
        if abgabe != a { abgabe = a }
        if !ungesichert { ungesichert = true }
        sichernTimer?.invalidate()
        sichernTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.sichern() } }
        vorschauPlanen()
        Git.planeAuto(self)
    }

    /// true = der Text liegt sicher auf der Platte (in der Seite oder als Rettungsdatei, siehe `rettung`).
    /// Bei false nie die Seite wechseln.
    @discardableResult
    func sichern() -> Bool {
        sichernTimer?.invalidate()
        rettung = nil
        guard ungesichert, let s = seite else { return true }
        if pruefeExtern(voll: true) { return !ungesichert }
        if verwaist {
            guard konfliktSichern(neu: false, grund: T("Die Seite gibt es nicht mehr.", "The page no longer exists.")) else { return false }
            ungesichert = false; return true
        }
        let inhalt = aufPlatte
        do { try Sichern.schreibe(inhalt, nach: s) }
        // ungesichert bleibt: der nächste Versuch schreibt wieder zuerst die Seite selbst
        catch { return konfliktSichern(neu: false, grund: T("Die Seite ließ sich nicht sichern.", "The page could not be saved.")) }
        ungesichert = false; konfliktZiel = nil; if meldung != nil { meldung = nil }; stand = (datum(s), Data(inhalt.utf8))
        return true
    }

    // MARK: Vorschau und PDF

    func vorschauPlanen(sofort: Bool = false) {
        guard modus == .seiten, seite != nil else { return }
        vorschauTimer?.invalidate()
        // Entprellung 300 ms: ein Kernaufruf pro Pause (siehe Kern.swift).
        vorschauTimer = Timer.scheduledTimer(withTimeInterval: sofort ? 0 : 0.3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.vorschauLaufen() } }
    }

    private nonisolated static let vorschauReihe = DispatchQueue(label: "heft.vorschau", qos: .userInitiated)
    private func vorschauLaufen() {
        guard let s = seite else { return }
        // Mermaid-Diagramme zuerst in den Cache rendern, dann dieselbe Vorschau noch einmal
        if !Diagramm.fehlend(text).isEmpty { let t = text; Task { await Diagramm.sorge(t); if seite == s { vorschauLaufen() } }; return }
        lauf += 1
        let mein = lauf
        if vorschau.bilder.isEmpty { laedt = true; ladeStart = CACurrentMediaTime() }
        let datei = tmp.appendingPathComponent("text.md"), png = tmp.appendingPathComponent("seiten")
        do { try Data(text.utf8).write(to: datei) } catch { return }
        // Unveränderte Seiten (gleiche Kennung) bleiben, wie sie sind; geänderte im Blick kommen fertig entpackt an, damit nichts aufblitzt
        let alt = Dictionary(vorschau.bilder.map { ($0.kennung, $0) }, uniquingKeysWith: { a, _ in a })
        let bekannt = Set(alt.keys), hier = aktuelleSeite - 1, raum = NSApp.mainWindow?.colorSpace?.cgColorSpace ?? NSScreen.main?.colorSpace?.cgColorSpace
        // Setzen und Lesen in einem Zug, eins nach dem anderen: sonst liest ein Lauf Seiten, die der nächste gerade überschreibt
        Self.vorschauReihe.async {
            guard DispatchQueue.main.sync(execute: { mein == self.lauf }) else { return }   // inzwischen überholt
            let r = Kern.rufe(["seiten", s.path, png.path, "--text", datei.path])
            let kennung = r["kennung"] as? [String] ?? [], bloecke = Markierung.liste(r)
            let neu = zip(kennung, r["dateien"] as? [String] ?? []).enumerated().compactMap { i, x -> (String, Data, CGImage?)? in
                guard !bekannt.contains(x.0) else { return nil }
                let d = (try? Data(contentsOf: URL(fileURLWithPath: x.1))) ?? Data()
                return (x.0, d, abs(i - hier) < 2 ? A4Seite.entpackt(d, raum) : nil)
            }
            Task { @MainActor in
                guard mein == self.lauf else { return }
                var blaetter = alt
                for (k, d, b) in neu {   // ohne Kennung, wenn nicht lesbar: der nächste Lauf holt sie neu
                    let s = A4Seite(d.isEmpty ? "" : k, d); s.bild = b; blaetter[k] = s
                }
                var v = Vorschau(bilder: kennung.compactMap { blaetter[$0] })
                if r["ok"] as? Bool == true {
                    v.schrift = r["schrift"] as? String ?? ""; v.groesse = r["groesse"] as? String ?? ""; v.zeilenabstand = r["zeilenabstand"] as? Double ?? 1
                    Markierung.eins.bloecke = bloecke
                } else { v.fehler = r["error"] as? String ?? T("Setzen fehlgeschlagen.", "Layout failed.") ; v.bilder = self.vorschau.bilder }
                self.vorschau = v
                Markierung.eins.geaendert?()
                let rest = max(0, 0.25 - (CACurrentMediaTime() - self.ladeStart))
                if self.laedt { DispatchQueue.main.asyncAfter(deadline: .now() + rest) { if mein == self.lauf { withAnimation(Bewegung.ueber) { self.laedt = false } } } }
                if self.aktuelleSeite > max(v.bilder.count, 1) { self.aktuelleSeite = 1 }
            }
        }
    }

    func pdfSichern() {
        guard let s = seite, pdf == .ruhe else { return }
        sichern()
        guard !ungesichert else { return }
        let ziel = s.deletingLastPathComponent().appendingPathComponent("PDF").appendingPathComponent(s.deletingPathExtension().lastPathComponent + ".pdf")
        withAnimation(Bewegung.auf) { pdf = .laeuft }
        let t = text
        Task {
            await Diagramm.sorge(t)
            let (von, nach) = (s.path, ziel.path)
            let r = await Task.detached { Kern.rufe(["pdf", von, nach]) }.value
            if r["ok"] as? Bool == true {
                meldung = nil
                if !testbetrieb && !demoModus { NSWorkspace.shared.activateFileViewerSelecting([ziel]) }
                withAnimation(Bewegung.auf) { pdf = .fertig }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            } else { meldung = r["error"] as? String ?? T("PDF fehlgeschlagen.", "PDF failed."); fehlerN += 1 }
            withAnimation(Bewegung.zu) { pdf = .ruhe }
        }
    }
}
