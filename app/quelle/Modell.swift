import SwiftUI
import AppKit
import QuartzCore

enum Modus { case schreiben, seiten, graph }
enum PdfStand { case ruhe, laeuft, fertig }

struct Vorschau {
    var bilder: [NSImage] = []
    var schrift = "", groesse = "", zeilenabstand = 1.0
    var fehler: String?
}

/// NSImage entpackt das PNG sonst erst beim ersten Zeichnen, also auf dem Hauptthread mitten im Wechsel zu den Seiten.
nonisolated func entpackt(_ b: NSImage) -> NSImage {
    guard let cg = b.cgImage(forProposedRect: nil, context: nil, hints: nil), let f = cg.colorSpace, f.model == .rgb,
          let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0, space: f,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return b }
    c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    return c.makeImage().map { NSImage(cgImage: $0, size: b.size) } ?? b
}

final class Heft: ObservableObject {
    @Published var baum: [Knoten] = []
    @Published var auswahl: URL?              // Seite oder Ordner
    @Published var aufgeklappt: Set<String> = []
    @Published var modus: Modus = .schreiben { didSet { if modus == .seiten { vorschauPlanen(sofort: true) }; if modus == .graph { sichern() } } }
    let graph = GraphModell()
    @Published var ungesichert = false
    @Published var verlauf = false            // Verlauf-Panel (⌘Y)
    let verlaufModell = VerlaufModell()
    @Published var vorschau = Vorschau()
    @Published var aktuelleSeite = 1
    @Published var meldung: String?
    @Published var pdf = PdfStand.ruhe
    @Published var fehlerN = 0               // zählt PDF-Fehler: löst das Schütteln aus
    @Published var laedt = false             // Seitenvorschau wird gesetzt (Skelett, mind. 250 ms)
    private var ladeStart = 0.0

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
        aufgeklappt = Set(baum.filter(\.ordner).map(\.id))
        beobachter = Beobachter(Tresor.wurzel) { [weak self] in self?.neuLesenHinten() }
        // Undo/Redo ändern nur den Textspeicher; didChangeNotification kommt dabei nicht verlässlich. Danach Modell nachziehen.
        NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, let ts = n.object as? NSTextStorage, ts.editedMask.contains(.editedCharacters) else { return }
                DispatchQueue.main.async {
                    guard let tv = NSApp.windows.lazy.compactMap({ self.textansicht($0.contentView) }).first, tv.textStorage === ts, !(tv.string as NSString).isEqual(to: self.text) else { return }
                    NotificationCenter.default.post(name: NSText.didChangeNotification, object: tv)
                }
            }
        }
    }

    deinit { try? FileManager.default.removeItem(at: tmp) }

    func neuLesen() {
        leseLauf += 1   // ein noch laufendes Lesen im Hintergrund ist damit überholt
        baum = Tresor.lies(); _ = pruefeExtern(voll: false)
        verweiseNeu(Verweise.liste(baum, Tresor.wurzel))
    }

    /// Meldung vom Dateisystem (auch nach jedem eigenen Sichern): Ordner im Hintergrund lesen, bei vielen Dateien stünde sonst beim Tippen alles.
    private func neuLesenHinten() {
        _ = pruefeExtern(voll: false)
        leseLauf += 1
        let mein = leseLauf, w = Tresor.wurzel, alt = baum
        Task.detached(priority: .userInitiated) {
            let b = Tresor.lies(w), l = Verweise.liste(b, w), gleich = b == alt
            await MainActor.run { [weak self] in
                guard let self, mein == self.leseLauf else { return }
                if !gleich { self.baum = b }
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
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url) } } catch { meldung = error.localizedDescription; return }
        aufgeklappt.insert(url.deletingLastPathComponent().path)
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

    private func konfliktSichern(neu: Bool) {
        guard let s = seite else { return }
        if neu || konfliktZiel == nil { konfliktZiel = konfliktDatei(s) }
        do { try Sichern.schreibe(text, nach: konfliktZiel!); ungesichert = false } catch { meldung = T("Konfliktdatei fehlgeschlagen: ", "Conflict file failed: ") + error.localizedDescription }
    }

    /// Prüft Änderungsdatum (und beim Sichern immer den Inhalt) der offenen Datei. true = es wurde etwas behandelt.
    @discardableResult
    func pruefeExtern(voll: Bool) -> Bool {
        guard let s = seite, !verwaist else { return false }
        guard FileManager.default.fileExists(atPath: s.path) else {
            verwaist = true
            meldung = T("„\(s.deletingPathExtension().lastPathComponent)“ wurde gelöscht oder umbenannt. Heft legt sie nicht neu an.", "“\(s.deletingPathExtension().lastPathComponent)” was deleted or renamed. Heft will not recreate it.")
            if ungesichert { konfliktSichern(neu: true) }
            return true
        }
        let d = datum(s)
        if !voll, d == stand?.datum { return false }
        guard let daten = try? Data(contentsOf: s) else { return false }
        if daten == stand?.daten { stand = (d, daten); return false }
        guard let fremd = String(data: daten, encoding: .utf8) else { return false }
        if ungesichert {
            konfliktSichern(neu: true)
            meldung = T("Die Datei wurde außerhalb geändert. Deine Fassung liegt als „\(konfliktZiel!.deletingPathExtension().lastPathComponent)“ daneben.", "The file was changed outside Heft. Your version is saved next to it as “\(konfliktZiel!.deletingPathExtension().lastPathComponent)”.")
            konfliktZiel = nil
        } else { meldung = nil }
        text = fremd; stand = (d, daten); ungesichert = false; sichernTimer?.invalidate()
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
        let alt = text
        guard neu != alt else { return }
        let a = Array(alt.utf16), n = Array(neu.utf16)
        var p = 0
        while p < min(a.count, n.count), a[p] == n[p] { p += 1 }
        var e = 0
        while e < min(a.count, n.count) - p, a[a.count - 1 - e] == n[n.count - 1 - e] { e += 1 }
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

    /// Titel geändert: benennt die Datei um. `/` und `:` sowie vorhandene Namen werden abgelehnt. Gibt den gültigen Namen zurück (zum Zurücksetzen des Feldes).
    @discardableResult
    func umbenennen(_ roh: String) -> String {
        guard let s = seite, !verwaist else { return roh }
        let alt = s.deletingPathExtension().lastPathComponent
        let n = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != alt else { return alt }
        guard !n.contains("/"), !n.contains(":"), !n.hasPrefix(".") else { meldung = T("Im Titel sind „/“ und „:“ nicht erlaubt, und er darf nicht mit „.“ beginnen.", "“/” and “:” are not allowed in the title, and it must not start with “.”."); return alt }
        sichern()
        let ziel = s.deletingLastPathComponent().appendingPathComponent(n + ".md")
        let nurSchreibweise = ziel.path.lowercased() == s.path.lowercased()   // Mac-Dateisystem: "notiz" und "Notiz" sind dieselbe Datei
        guard nurSchreibweise || !FileManager.default.fileExists(atPath: ziel.path) else { meldung = T("„\(n)“ gibt es schon.", "“\(n)” already exists."); return alt }
        let altRel = Verweise.rel(s)
        do { try FileManager.default.moveItem(at: s, to: ziel) } catch { meldung = error.localizedDescription; return alt }
        seite = ziel; auswahl = ziel; meldung = nil
        let z = verweiseNachziehen(von: altRel, auf: n)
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
            var out = t, n = 0
            for m in muster.matches(in: t, range: NSRange(location: 0, length: ns.length)).reversed() {
                let ziel = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                var zf = Verweise.falte(ziel); if zf.hasSuffix(".md") { zf.removeLast(3) }
                guard altF == zf || altF.hasSuffix("/" + zf) else { continue }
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

    /// Neuen Ordner im Ordner der Auswahl anlegen, Name per Dialog.
    func neuerOrdner() {
        let a = NSAlert(); a.messageText = T("Neuer Ordner", "New Folder"); a.addButton(withTitle: T("Anlegen", "Create")); a.addButton(withTitle: T("Abbrechen", "Cancel"))
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); f.placeholderString = T("Name", "Name"); a.accessoryView = f
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let n = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !n.contains("/"), !n.contains(":"), !n.hasPrefix(".") else { meldung = T("Ungültiger Ordnername.", "Invalid folder name."); return }
        let u = ordnerDerAuswahl.appendingPathComponent(n, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: u.path) else { meldung = T("„\(n)“ gibt es schon.", "“\(n)” already exists."); return }
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false) } catch { meldung = error.localizedDescription; return }
        aufgeklappt.insert(ordnerDerAuswahl.path); aufgeklappt.insert(u.path); auswahl = u; meldung = nil
        neuLesen()
    }

    var ordnerDerAuswahl: URL {
        guard let a = auswahl else { return Tresor.wurzel }
        return (try? a.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? a : a.deletingLastPathComponent()
    }

    // MARK: Auswahl

    func waehle(_ k: Knoten) {
        if k.ordner {
            auswahl = k.url
            if aufgeklappt.contains(k.id) { aufgeklappt.remove(k.id) } else { aufgeklappt.insert(k.id) }
        } else { oeffne(k.url) }
    }

    func oeffne(_ url: URL) {
        sichern()
        if url.pathExtension.lowercased() != "md" { code = url; auswahl = url; meldung = nil; return }
        code = nil
        guard let daten = try? Data(contentsOf: url), let t = String(data: daten, encoding: .utf8) else { meldung = T("„\(url.lastPathComponent)“ lässt sich nicht lesen.", "“\(url.lastPathComponent)” cannot be read."); return }
        meldung = nil
        let reihe = flach(baum).map { $0.url.resolvingSymlinksInPath() }
        if let a = seite.flatMap({ reihe.firstIndex(of: $0.resolvingSymlinksInPath()) }), let b = reihe.firstIndex(of: url.resolvingSymlinksInPath()) { richtung = b < a ? -1 : 1 } else { richtung = 1 }
        seite = url; auswahl = url; text = t; ladeBehalten = false; ladeId += 1; ungesichert = false
        verwaist = false; konfliktZiel = nil; stand = (datum(url), daten)
        eigenschaftenLesen()
        vorschauPlanen(sofort: true)
    }

    /// Seite, Skript oder Ordner in den Papierkorb (im Finder "Zurücklegen"). Vorher sichern, damit der Papierkorb die letzte Fassung hat.
    @discardableResult
    func loeschen(_ k: Knoten) -> URL? {
        sichern()
        let drin = { (u: URL?) in u.map { $0.path == k.url.path || $0.path.hasPrefix(k.url.path + "/") } ?? false }
        var weg: NSURL?
        do { try FileManager.default.trashItem(at: k.url, resultingItemURL: &weg) } catch { meldung = T("Löschen fehlgeschlagen: ", "Delete failed: ") + error.localizedDescription; return nil }
        if drin(seite) || drin(code) {
            sichernTimer?.invalidate(); vorschauTimer?.invalidate(); lauf += 1; laedt = false
            seite = nil; code = nil; text = ""; ungesichert = false; vorschau = Vorschau(); ladeId += 1
        }
        if drin(auswahl) { auswahl = nil }
        meldung = T("„\(k.name)“ liegt im Papierkorb.", "“\(k.name)” is in the Trash.")
        neuLesen()
        return weg as URL?
    }

    /// Anderen Ordner als Tresor nehmen (Ablage > Ordner wählen… oder Klick auf den Pfad links oben). Bleibt über Neustarts.
    func ordnerWaehlen() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = Tresor.wurzel; p.prompt = T("Als Heft-Ordner nehmen", "Use as Heft Folder")
        p.message = T("Welcher Ordner soll in Heft erscheinen? Notizen und Skripte darin werden angezeigt.", "Which folder should appear in Heft? Notes and scripts inside it are shown.")
        guard p.runModal() == .OK, let u = p.url else { return }
        sichern()
        UserDefaults.standard.set(u.path, forKey: "wurzel")
        sichernTimer?.invalidate(); vorschauTimer?.invalidate(); lauf += 1; laedt = false   // laufende Vorschau des alten Ordners verwerfen
        seite = nil; code = nil; auswahl = nil; text = ""; ungesichert = false; meldung = nil; modus = .schreiben; vorschau = Vorschau()
        neuLesen()
        aufgeklappt = Set(baum.filter(\.ordner).map(\.id))
        beobachter = Beobachter(Tresor.wurzel) { [weak self] in self?.neuLesenHinten() }
        ladeId += 1
    }

    /// ⌥⌘↑/↓: vorige/nächste Seite in der sichtbaren Reihenfolge der Seitenleiste (zugeklappte Ordner übersprungen).
    private func flach(_ ks: [Knoten]) -> [Knoten] { ks.flatMap { $0.ordner ? (aufgeklappt.contains($0.id) ? flach($0.kinder) : []) : [$0] } }

    func blaettere(_ d: Int) {
        let l = flach(baum)
        guard !l.isEmpty else { return }
        let jetzt = (code ?? seite)?.resolvingSymlinksInPath()   // bei offenem Skript bleibt `seite` auf der letzten Seite stehen
        let i = l.firstIndex { $0.url.resolvingSymlinksInPath() == jetzt }
        let ziel = i.map { max(0, min(l.count - 1, $0 + d)) } ?? (d > 0 ? 0 : l.count - 1)
        if ziel != i { oeffne(l[ziel].url) }
    }

    func neueSeite() {
        if let url = neueDatei() { oeffne(url) }
    }

    /// Legt "Unbenannt.md" (oder "Unbenannt 2.md" ...) im gewählten Ordner an, ohne sie zu öffnen.
    private func neueDatei(_ inhalt: String = "") -> URL? {
        let fm = FileManager.default
        let ordner = ordnerDerAuswahl
        var url = ordner.appendingPathComponent("Unbenannt.md")
        var n = 2
        while fm.fileExists(atPath: url.path) { url = ordner.appendingPathComponent("Unbenannt \(n).md"); n += 1 }
        do { try Data(inhalt.utf8).write(to: url) } catch { meldung = error.localizedDescription; return nil }
        aufgeklappt.insert(ordner.path)
        neuLesen()
        return url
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
        do { try Data().write(to: seite) } catch { meldung = error.localizedDescription; return }
        meldung = nil
        aufgeklappt.insert(ordner.path)
        neuLesen()
        oeffne(seite)
    }

    // MARK: Text und Sichern

    func textGeaendert(_ neu: String) {
        // Getippt, ohne dass eine Seite offen ist: sofort eine Seite dafür anlegen, sonst geht der Text verloren.
        // Editor nicht neu laden (kein oeffne), damit Cursor und Text bleiben, wo sie sind.
        if seite == nil, code == nil, !neu.isEmpty {
            guard let url = neueDatei(neu) else { return }
            seite = url; auswahl = url; verwaist = false; konfliktZiel = nil; stand = (datum(url), Data(neu.utf8)); eigenschaftenLesen()
        }
        text = neu
        // @Published meldet auch gleiche Werte: ohne Vergleich baute jede Taste die ganze Oberfläche neu auf
        let a = Kopf.feld("abgabe", in: neu)
        if abgabe != a { abgabe = a }
        if !ungesichert { ungesichert = true }
        sichernTimer?.invalidate()
        sichernTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.sichern() } }
        vorschauPlanen()
        Git.planeAuto(self)
    }

    func sichern() {
        sichernTimer?.invalidate()
        guard ungesichert, let s = seite else { return }
        if pruefeExtern(voll: true) { return }
        if verwaist { konfliktSichern(neu: false); return }
        do { try Sichern.schreibe(text, nach: s); ungesichert = false; if meldung != nil { meldung = nil }; stand = (datum(s), Data(text.utf8)) }
        catch { meldung = T("Sichern fehlgeschlagen: ", "Saving failed: ") + error.localizedDescription }
    }

    // MARK: Vorschau und PDF

    func vorschauPlanen(sofort: Bool = false) {
        guard modus == .seiten, seite != nil else { return }
        vorschauTimer?.invalidate()
        // Entprellung 300 ms: ein Kernaufruf pro Pause (siehe Kern.swift).
        vorschauTimer = Timer.scheduledTimer(withTimeInterval: sofort ? 0 : 0.3, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.vorschauLaufen() } }
    }

    private func vorschauLaufen() {
        guard let s = seite else { return }
        // Mermaid-Diagramme zuerst in den Cache rendern, dann dieselbe Vorschau noch einmal
        if !Diagramm.fehlend(text).isEmpty { let t = text; Task { await Diagramm.sorge(t); if seite == s { vorschauLaufen() } }; return }
        lauf += 1
        let mein = lauf
        if vorschau.bilder.isEmpty { laedt = true; ladeStart = CACurrentMediaTime() }
        let datei = tmp.appendingPathComponent("text.md"), png = tmp.appendingPathComponent("seiten")
        do { try Data(text.utf8).write(to: datei) } catch { return }
        Task.detached {
            let r = Kern.rufe(["seiten", s.path, png.path, "--text", datei.path])
            let bilder = ((r["dateien"] as? [String]) ?? []).compactMap { p in (try? Data(contentsOf: URL(fileURLWithPath: p))).flatMap { NSImage(data: $0) }.map(entpackt) }
            await MainActor.run {
                guard mein == self.lauf else { return }
                var v = Vorschau(bilder: bilder)
                if r["ok"] as? Bool == true {
                    v.schrift = r["schrift"] as? String ?? ""; v.groesse = r["groesse"] as? String ?? ""; v.zeilenabstand = r["zeilenabstand"] as? Double ?? 1
                } else { v.fehler = r["error"] as? String ?? T("Setzen fehlgeschlagen.", "Layout failed.") ; v.bilder = self.vorschau.bilder }
                self.vorschau = v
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
