// Ablage > "Als Website exportieren…": Ordner wählen, heft-kern schreibt HTML für alle Seiten (Vorlagen/ bleibt draußen).
import AppKit

enum Website {
    /// Ordnerwahl; Tests setzen diese Funktion.
    static var waehle: () -> URL? = {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = T("Hier exportieren", "Export Here")
        p.message = T("In welchen Ordner soll die Website? Vorhandene Dateien mit gleichem Namen werden überschrieben.", "Which folder should get the website? Existing files with the same name are overwritten.")
        return p.runModal() == .OK ? p.url : nil
    }

    static func exportiere(_ h: Heft) async {
        guard let ziel = waehle() else { return }
        h.sichern()
        // Mermaid-Diagramme aller Seiten vorher rendern, damit sie im Export als Bild erscheinen
        func md(_ k: [Knoten]) -> [URL] { k.flatMap { $0.ordner ? md($0.kinder) : ($0.url.pathExtension.lowercased() == "md" ? [$0.url] : []) } }
        for u in md(h.baum) { if let t = try? String(contentsOf: u, encoding: .utf8), !Diagramm.fehlend(t).isEmpty { await Diagramm.sorge(t) } }
        let wurzel = Tresor.wurzel.path
        let r = await Task.detached { Kern.rufe(["website", wurzel, ziel.path]) }.value
        if r["ok"] as? Bool == true {
            h.meldung = T("Website exportiert: \(r["seiten"] as? Int ?? 0) Seiten", "Website exported: \(r["seiten"] as? Int ?? 0) pages")
            if let f = r["fehlt"] as? [String], !f.isEmpty { h.meldung! += T(". Nicht kopiert: ", ". Not copied: ") + f.joined(separator: ", ") }
        }
        else { h.meldung = r["error"] as? String ?? T("Export fehlgeschlagen.", "Export failed.") }
    }
}
