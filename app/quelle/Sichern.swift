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
