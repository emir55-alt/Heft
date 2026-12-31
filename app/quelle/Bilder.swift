// Bilder: `![Unterschrift|stufe](bilder/datei.png)`, stufe = klein|halb|voll. Zeilen direkt untereinander = eine Reihe.
// Die Datei bleibt Markdown: die Zeile wird nur versteckt, Platz kommt über paragraphSpacingBefore, gemalt wird in Textansicht.draw().
import AppKit
import QuartzCore
import UniformTypeIdentifiers

struct BildElement {
    var voll: NSRange        // ganze Zeile inkl. Zeilenende
    var zeile: NSRange       // ohne Zeilenende
    var alt: NSRange         // Inhalt zwischen "![" und "]"
    var unterschrift: String
    var stufe: String
    var pfad: String
    var aktiv: Bool          // Cursor in der Zeile: Markdown sichtbar
}

struct BildReihe { var elemente: [BildElement] = [] }

struct BildMass { var h: CGFloat; var b: [CGFloat]; var reserviert: CGFloat; var unterschrift: Bool }

enum Bilder {
    static var ordner: URL?                  // Ordner der geöffneten Seite
    static var breite: CGFloat = 670         // Textbreite, setzt die Textansicht
    static var cache: [String: NSImage] = [:]
    static var ploppt: (namen: Set<String>, start: Double)?
    static let anteil: [String: CGFloat] = ["klein": 0.33, "halb": 0.5, "voll": 1]
    static let luecke: CGFloat = 10, maxH: CGFloat = 420
    private static let regex = try! NSRegularExpression(pattern: "^!\\[([^\\]\\n]*)\\]\\(([^)\\n]+)\\)[ \\t]*$")

    static func element(_ t: String, voll: NSRange, zeile: NSRange, aktiv: Bool) -> BildElement? {
        let ns = t as NSString
        guard let m = regex.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let inhalt = ns.substring(with: m.range(at: 1))
        var cap = inhalt, st = "voll"
        if let i = inhalt.lastIndex(of: "|"), anteil[String(inhalt[inhalt.index(after: i)...])] != nil {
            st = String(inhalt[inhalt.index(after: i)...]); cap = String(inhalt[..<i])
        }
        return BildElement(voll: voll, zeile: zeile, alt: NSRange(location: zeile.location + m.range(at: 1).location, length: m.range(at: 1).length),
                           unterschrift: cap, stufe: st, pfad: ns.substring(with: m.range(at: 2)), aktiv: aktiv)
    }

    static func istBildzeile(_ s: NSString, bei ort: Int) -> Bool {
        guard ort >= 0, ort < s.length else { return false }
        var z = s.lineRange(for: NSRange(location: ort, length: 0))
        while z.length > 0, [10, 13].contains(s.character(at: NSMaxRange(z) - 1)) { z.length -= 1 }
        return regex.firstMatch(in: s as String, range: z) != nil
    }

    static func url(_ pfad: String) -> URL? { ordner.map { URL(fileURLWithPath: pfad, relativeTo: $0).standardizedFileURL } }

    static func bild(_ pfad: String) -> NSImage? {
        for p in [pfad.removingPercentEncoding, pfad] {   // "%C3%9Cbung.png" meint "Übung.png", eine Datei darf aber auch wirklich so heißen
            guard let p, let u = url(p) else { continue }
            if let b = cache[u.path] { return b }
            if let b = NSImage(contentsOf: u) { cache[u.path] = b; return b }
        }
        return nil
    }

    /// Einzelbild: Breite nach Stufe. Reihe: gleich hoch, füllt die Textbreite (Stufen zählen dort nicht).
    static func mass(_ r: BildReihe) -> BildMass {
        let a = r.elemente.map { e -> CGFloat in bild(e.pfad).map { $0.size.height > 0 ? $0.size.width / $0.size.height : 1.5 } ?? 1.5 }
        var h: CGFloat, b: [CGFloat]
        if r.elemente.count == 1 {
            let e = r.elemente[0]
            var w = breite * (anteil[e.stufe] ?? 1)
            h = bild(e.pfad) == nil ? 56 : w / a[0]
            if h > maxH { h = maxH; w = h * a[0] }
            b = [w]
        } else {
            h = min(maxH, (breite - luecke * CGFloat(a.count - 1)) / a.reduce(0, +))
            b = a.map { $0 * h }
        }
        let cap = r.elemente.contains { !$0.unterschrift.trimmingCharacters(in: .whitespaces).isEmpty }
        return BildMass(h: h, b: b, reserviert: 6 + h + (cap ? 21 : 0) + 8, unterschrift: cap)
    }

    static func istBild(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension.lowercased())?.conforms(to: .image) == true }
    static func png(_ d: Data) -> Data? { NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) }
}

extension Bilder {
    static let maxKante = 2000
    /// Verkleinert (längste Kante <= 2000), wandelt HEIC/Fotos in JPEG 0.85. nil = Original unverändert kopieren.
    static func optimiert(_ d: Data, ext: String) -> (Data, String)? {
        guard let q = CGImageSourceCreateWithData(d as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let alpha = (p[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let heic = ["heic", "heif"].contains(ext)
        let gross = max(w, h) > maxKante
        let foto = !alpha && (heic || ["jpg", "jpeg"].contains(ext) || ext == "png") && d.count > 1_000_000
        guard gross || heic || foto else { return nil }
        let opt: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: min(maxKante, max(w, h))]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(q, 0, opt as CFDictionary) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        if alpha { return rep.representation(using: .png, properties: [:]).map { ($0, "png") } }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]).map { ($0, "jpg") }
    }
}

enum BildQuelle { case datei(URL), png(Data) }

extension Textansicht {
    /// Rahmen aller Bilder in Ansichtskoordinaten (tv ist flipped).
    func bildrahmen() -> [(e: BildElement, rahmen: NSRect, m: BildMass)] {
        var aus: [(BildElement, NSRect, BildMass)] = []
        let len = (string as NSString).length, nah = sichtnah
        for r in gestaltung.bildreihen {
            guard let ersteZeile = r.elemente.first?.zeile, NSMaxRange(ersteZeile) <= len, nah.trifft(ersteZeile), let z = rect(ersteZeile) else { continue }
            let m = Bilder.mass(r)
            let gesamt = m.b.reduce(0, +) + Bilder.luecke * CGFloat(m.b.count - 1)
            var x = textContainerOrigin.x + textContainer!.lineFragmentPadding + (Bilder.breite - gesamt) / 2
            let y = z.minY - m.reserviert + 6
            for (i, e) in r.elemente.enumerated() {
                aus.append((e, NSRect(x: x, y: y, width: m.b[i], height: m.h), m))
                x += m.b[i] + Bilder.luecke
            }
        }
        return aus
    }

    static let stufenNamen = ["klein", "halb", "voll"]
    static let leistenSegment = NSSize(width: 56, height: 26)

    func leiste(fuer rahmen: NSRect) -> NSRect {
        let w = Self.leistenSegment.width * 3, h = Self.leistenSegment.height
        let y = rahmen.minY - h - 6
        return NSRect(x: rahmen.midX - w / 2, y: y < 2 ? rahmen.minY + 6 : y, width: w, height: h)
    }

    func zeichneBilder() {
        let alle = bildrahmen()
        for (e, f0, m) in alle {
            var f = f0, a: CGFloat = 1
            if let p = Bilder.ploppt, p.namen.contains((e.pfad as NSString).lastPathComponent), !Bewegung.still {
                let t = CACurrentMediaTime() - p.start, k = 0.92 + 0.08 * Bewegung.wert(Bewegung.aufF, t)
                a = min(1, t / 0.15); f = NSRect(x: f0.midX - f0.width * k / 2, y: f0.midY - f0.height * k / 2, width: f0.width * k, height: f0.height * k)
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(a)
            let pfad = NSBezierPath(roundedRect: f, xRadius: 6, yRadius: 6)
            if let b = Bilder.bild(e.pfad) {
                pfad.addClip()
                b.draw(in: f, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else {
                Farbe.nt(0.08).setFill(); pfad.fill()
                let name = (e.pfad as NSString).lastPathComponent
                let st: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Farbe.nt(0.45), .paragraphStyle: { let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingMiddle; return p }()]
                (name as NSString).draw(in: NSRect(x: f.minX + 8, y: f.midY - 8, width: f.width - 16, height: 17), withAttributes: st)
            }
            NSGraphicsContext.restoreGraphicsState()
            if m.unterschrift {
                let st: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: Farbe.nt(0.45), .paragraphStyle: { let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingTail; return p }()]
                (e.unterschrift as NSString).draw(in: NSRect(x: f.minX, y: f.maxY + 4, width: f.width, height: 16), withAttributes: st)
            }
            if e.zeile.location == gewaehlt {
                Farbe.nt().setStroke()
                let r = NSBezierPath(roundedRect: f.insetBy(dx: -1, dy: -1), xRadius: 7, yRadius: 7); r.lineWidth = 1.5; r.stroke()
            }
        }
        // Leiste: nur für ein einzelnes gewähltes Bild (in einer Reihe füllt die Reihe die Breite, Stufen zählen nicht)
        if let (e, f, m) = alle.first(where: { $0.e.zeile.location == gewaehlt }), m.b.count == 1 {
            let l = leiste(fuer: f)
            Farbe.nf().setFill()
            NSBezierPath(roundedRect: l, xRadius: 9, yRadius: 9).fill()
            Farbe.nt(0.18).setStroke()
            let rand = NSBezierPath(roundedRect: l.insetBy(dx: 0.25, dy: 0.25), xRadius: 9, yRadius: 9); rand.lineWidth = 0.5; rand.stroke()
            for (i, n) in [T("Klein", "Small"), T("Halb", "Half"), T("Voll", "Full")].enumerated() {
                let seg = NSRect(x: l.minX + CGFloat(i) * Self.leistenSegment.width, y: l.minY, width: Self.leistenSegment.width, height: l.height)
                let an = e.stufe == Self.stufenNamen[i]
                if an { Farbe.nt().setFill(); NSBezierPath(roundedRect: seg.insetBy(dx: 3, dy: 3), xRadius: 6, yRadius: 6).fill() }
                let st: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: an ? .semibold : .regular), .foregroundColor: an ? Farbe.ng() : Farbe.nt(0.85)]
                let g = (n as NSString).size(withAttributes: st)
                (n as NSString).draw(at: NSPoint(x: seg.midX - g.width / 2, y: seg.midY - g.height / 2), withAttributes: st)
            }
        }
    }

    /// Klick auf Bild oder Leiste; true = verbraucht.
    func bildKlick(_ p: NSPoint) -> Bool {
        let alle = bildrahmen()
        if let (e, f, m) = alle.first(where: { $0.e.zeile.location == gewaehlt }), m.b.count == 1 {
            let l = leiste(fuer: f)
            if l.contains(p) {
                setzeStufe(e.zeile.location, Self.stufenNamen[min(2, Int((p.x - l.minX) / Self.leistenSegment.width))])
                return true
            }
        }
        let neu = alle.first(where: { $0.rahmen.contains(p) })?.e.zeile.location
        if neu != gewaehlt { gewaehlt = neu; needsDisplay = true }
        if neu != nil { window?.makeFirstResponder(self) }
        return neu != nil
    }

    /// Ändert nur den `|stufe`-Teil, über den Textspeicher (Undo).
    func setzeStufe(_ ort: Int, _ stufe: String) {
        guard let e = gestaltung.bildreihen.flatMap(\.elemente).first(where: { $0.zeile.location == ort }) else { return }
        let neu = e.unterschrift + "|" + stufe
        guard (string as NSString).substring(with: e.alt) != neu, shouldChangeText(in: e.alt, replacementString: neu) else { return }
        replaceCharacters(in: e.alt, with: neu); didChangeText()
    }

    /// Legt die Bilder nach `<Seitenordner>/bilder/` und fügt je eine Zeile ein (mehrere = Reihe). Gibt die Markdown-Zeilen zurück.
    @discardableResult
    func bildEinfuegen(_ quellen: [BildQuelle]) -> [String] {
        guard let seite = modell?.seite else { NSSound.beep(); return [] }
        let fm = FileManager.default
        let ordner = seite.deletingLastPathComponent().appendingPathComponent("bilder")
        let name = seite.deletingPathExtension().lastPathComponent.components(separatedBy: CharacterSet(charactersIn: " ()[]|#")).joined(separator: "-")   // sonst bricht der Markdown-Link
        do { try fm.createDirectory(at: ordner, withIntermediateDirectories: true) } catch { NSSound.beep(); return [] }
        var zeilen: [String] = []
        for q in quellen {
            var ext = "png", daten: Data?, kopie: URL?
            switch q {
            case .png(let d): daten = d; if let (n, e) = Bilder.optimiert(d, ext: "png") { daten = n; ext = e }
            case .datei(let u):
                let e = u.pathExtension.lowercased()
                if ["png", "jpg", "jpeg", "heic", "heif"].contains(e), let d = try? Data(contentsOf: u) {
                    if let (n, e2) = Bilder.optimiert(d, ext: e) { daten = n; ext = e2 } else { ext = e; kopie = u }
                } else if ["gif", "webp", "svg"].contains(e) { ext = e; kopie = u }
                else if let b = NSImage(contentsOf: u)?.tiffRepresentation, let d = Bilder.png(b) { daten = d }
                else { continue }
            }
            var n = 1, ziel: URL
            repeat { ziel = ordner.appendingPathComponent("\(name)-\(n).\(ext)"); n += 1 } while fm.fileExists(atPath: ziel.path)
            do { if let kopie { try fm.copyItem(at: kopie, to: ziel) } else { try daten?.write(to: ziel) } } catch { NSSound.beep(); continue }
            zeilen.append("![|voll](bilder/\(ziel.lastPathComponent))")
        }
        guard !zeilen.isEmpty else { return [] }
        if !Bewegung.still {
            Bilder.ploppt = (Set(zeilen.compactMap { $0.split(separator: "/").last.map { String($0.dropLast()) } }), CACurrentMediaTime())
            Bewegung.takte(0.5, { [weak self] _ in self?.needsDisplay = true }, fertig: { Bilder.ploppt = nil })
        }
        let s = string as NSString, r = selectedRange()
        let anfang = s.lineRange(for: NSRange(location: r.location, length: 0)).location
        let amAnfang = r.location == anfang
        let vorher = amAnfang ? anfang - 1 : anfang         // Zeile davor
        // Ganz oben gilt kein Abstand vor dem ersten Absatz (TextKit): eine Leerzeile davor, sonst liegt das Bild über dem Titel
        var text = amAnfang && r.location > 0 ? "" : "\n"
        if Bilder.istBildzeile(s, bei: vorher) { text += "\n" }   // sonst würde ein einzelnes Bild an die Reihe darüber rutschen
        text += zeilen.joined(separator: "\n") + "\n"
        if amAnfang, NSMaxRange(r) < s.length, Bilder.istBildzeile(s, bei: NSMaxRange(r)) { text += "\n" }
        if shouldChangeText(in: r, replacementString: text) {
            replaceCharacters(in: r, with: text); didChangeText()
            setSelectedRange(NSRange(location: r.location + (text as NSString).length, length: 0))
        }
        return zeilen
    }

    /// ⌘V: Bild in der Zwischenablage (Screenshot) oder Bilddateien. Text hat Vorrang. false = normal einfügen.
    func bildAusZwischenablage(_ pb: NSPasteboard) -> Bool {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty, urls.allSatisfy(Bilder.istBild) {
            return !bildEinfuegen(urls.map { .datei($0) }).isEmpty
        }
        guard pb.string(forType: .string) == nil else { return false }
        if let d = pb.data(forType: .png) ?? pb.data(forType: .tiff).flatMap(Bilder.png) { return !bildEinfuegen([.png(d)]).isEmpty }
        return false
    }

    /// Bild gewählt + Rückwärts-/Vorwärtslöschen: ganze Bildzeile weg (Undo über Textspeicher). Datei in bilder/ bleibt.
    private func loescheGewaehltesBild() -> Bool {
        guard let ort = gewaehlt, let e = gestaltung.bildreihen.flatMap(\.elemente).first(where: { $0.zeile.location == ort }),
              shouldChangeText(in: e.voll, replacementString: "") else { return false }
        replaceCharacters(in: e.voll, with: ""); didChangeText(); gewaehlt = nil; needsDisplay = true
        return true
    }
    override func deleteBackward(_ sender: Any?) { if !loescheGewaehltesBild(), !listeRueckwaerts() { super.deleteBackward(sender) } }
    override func deleteForward(_ sender: Any?) { if !loescheGewaehltesBild() { super.deleteForward(sender) } }

    override func paste(_ sender: Any?) { if !linkUmMarkierung(.general), !bildAusZwischenablage(.general) { super.paste(sender) } }

    /// ⌘V mit markiertem Text und einer Web-Adresse in der Zwischenablage: `[Text](Adresse)` wie in Notion.
    func linkUmMarkierung(_ pb: NSPasteboard) -> Bool {
        let r = selectedRange(), s = string as NSString
        guard r.length > 0, let u = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !u.contains(where: \.isWhitespace), let url = URL(string: u), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? ""),
              s.substring(with: r).rangeOfCharacter(from: .newlines) == nil else { return false }
        let neu = "[" + s.substring(with: r) + "](" + u + ")"
        guard shouldChangeText(in: r, replacementString: neu) else { return true }
        replaceCharacters(in: r, with: neu); didChangeText()
        setSelectedRange(NSRange(location: r.location + (neu as NSString).length, length: 0))
        return true
    }

    private func bilddateien(_ pb: NSPasteboard) -> [URL] {
        let u = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        return u.allSatisfy(Bilder.istBild) ? u : []
    }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { bilddateien(s.draggingPasteboard).isEmpty ? super.draggingEntered(s) : .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { bilddateien(s.draggingPasteboard).isEmpty ? super.draggingUpdated(s) : .copy }
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { bilddateien(s.draggingPasteboard).isEmpty ? super.prepareForDragOperation(s) : true }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let u = bilddateien(s.draggingPasteboard)
        guard !u.isEmpty else { return super.performDragOperation(s) }
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: convert(s.draggingLocation, from: nil)), length: 0))
        return !bildEinfuegen(u.map { .datei($0) }).isEmpty
    }

    /// "/"-Menü "Bild": Dateiauswahl.
    func bildWaehlen() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]; p.allowsMultipleSelection = true; p.message = T("Bilder einfügen", "Insert images")
        let fertig: (NSApplication.ModalResponse) -> Void = { [weak self] r in if r == .OK { self?.bildEinfuegen(p.urls.map { .datei($0) }) } }
        if let w = window { p.beginSheetModal(for: w, completionHandler: fertig) } else { fertig(p.runModal()) }
    }
}
