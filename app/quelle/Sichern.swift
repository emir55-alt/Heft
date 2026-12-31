// Sicher sichern nach dem Blatt-Muster: Temp-Datei schreiben, zurücklesen, prüfen, dann atomar ersetzen.
import Foundation

struct SichernFehler: Error { let text: String }

enum Sichern {
    /// Reine CRLF-Dateien liegen im Speicher mit LF, beim Schreiben kommen die CRLF zurück. Gemischte bleiben, wie sie sind.
    static func lf(_ t: String) -> (text: String, crlf: Bool) {
        let ohne = t.replacingOccurrences(of: "\r\n", with: "")
        guard ohne.utf16.count != t.utf16.count, !ohne.utf16.contains(10) else { return (t, false) }
        return (t.replacingOccurrences(of: "\r\n", with: "\n"), true)
    }

    /// Die eine Stelle, an der sich zwei Texte unterscheiden (vorn und hinten Gleiches bleibt weg), und was dort neu steht.
    static func unterschied(_ alt: String, _ neu: String) -> (bereich: NSRange, neu: String) {
        // getCharacters statt Array(utf16): der Editor-Text ist ein NSString, Zeichen für Zeichen dauert das bei 1 MB 9 ms
        func zeichen(_ s: String) -> [unichar] { let n = s as NSString; return [unichar](unsafeUninitializedCapacity: n.length) { p, z in z = n.length; if z > 0 { n.getCharacters(p.baseAddress!) } } }
        let a = zeichen(alt), n = zeichen(neu), kurz = min(a.count, n.count)
        var p = 0
        while p < kurz, a[p] == n[p] { p += 1 }
        if p > 0, UTF16.isLeadSurrogate(a[p - 1]) { p -= 1 }   // nie mitten in einem Emoji schneiden
        var e = 0
        while e < kurz - p, a[a.count - 1 - e] == n[n.count - 1 - e] { e += 1 }
        if e > 0, UTF16.isTrailSurrogate(a[a.count - e]) { e -= 1 }
        return (NSRange(location: p, length: a.count - p - e), String(decoding: n[p..<(n.count - e)], as: UTF16.self))
    }

    static func schreibe(_ text: String, nach url: URL) throws {
        let daten = Data(text.utf8)
        let url = url.resolvingSymlinksInPath()   // ein Symlink bleibt einer, geschrieben wird sein Ziel
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".heft-tmp-\(UUID().uuidString)")   // ohne den Seitennamen: der darf selbst schon 255 Zeichen lang sein
        defer { try? FileManager.default.removeItem(at: tmp) }
        try daten.write(to: tmp)
        guard try Data(contentsOf: tmp) == daten else { throw SichernFehler(text: T("Die geschriebene Datei weicht vom Text ab.", "The written file differs from the text.")) }
        if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } else { try FileManager.default.moveItem(at: tmp, to: url) }
    }
}
