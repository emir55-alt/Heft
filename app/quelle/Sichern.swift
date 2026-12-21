// Sicher sichern nach dem Blatt-Muster: Temp-Datei schreiben, zurücklesen, prüfen, dann atomar ersetzen.
import Foundation

struct SichernFehler: Error { let text: String }

enum Sichern {
    static func schreibe(_ text: String, nach url: URL) throws {
        let daten = Data(text.utf8)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).heft-tmp")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try daten.write(to: tmp)
        guard try Data(contentsOf: tmp) == daten else { throw SichernFehler(text: T("Die geschriebene Datei weicht vom Text ab.", "The written file differs from the text.")) }
        if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } else { try FileManager.default.moveItem(at: tmp, to: url) }
    }
}
