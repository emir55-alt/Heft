// Markierter Absatz in "Seiten": Blockliste (Byte-Bereiche, Seite, Rechteck) aus dem Kern, Block zur Cursorposition.
// shortcut: eigener zweiter Kernaufruf pro Vorschau (ca. 150 ms im Hintergrund). Upgrade: Blockliste aus dem Vorschau-Lauf in Modell.swift mitliefern.
import AppKit

struct Block {
    var von = 0, bis = 0, seite = 1
    var x0 = 0.0, x1 = 0.0, y0 = 0.0, y1 = 0.0, breite = 1.0, hoehe = 1.0
}

final class Markierung {
    static let eins = Markierung()
    var bloecke: [Block] = []
    var cursor = 0                          // Byte-Position im Text
    var geaendert: (() -> Void)?            // Block oder Liste neu
    private var lauf = 0
    private let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("heft-mark-\(ProcessInfo.processInfo.processIdentifier)")

    init() {
        NotificationCenter.default.addObserver(forName: Notification.Name("HeftCursor"), object: nil, queue: .main) { [self] n in
            MainActor.assumeIsolated {
                let pos = n.userInfo?["pos"] as? Int ?? 0
                let text = (n.object as? NSTextView)?.string ?? ""
                cursor = String(text.utf16.prefix(pos))?.utf8.count ?? 0
                geaendert?()
            }
        }
    }

    deinit { try? FileManager.default.removeItem(at: tmp) }

    /// Der Block, in dem der Cursor steht (in einer Leerzeile: der davor).
    var aktuell: Block? { bloecke.last { $0.von <= cursor } ?? bloecke.first }

    func laden(seite: URL, text: String) {
        guard Diagramm.fehlend(text).isEmpty else { return }   // erst nach dem Rendern der Diagramme (Modell.vorschauLaufen)
        lauf += 1
        let mein = lauf
        let datei = tmp.appendingPathComponent("text.md"), png = tmp.appendingPathComponent("seiten")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        guard (try? Data(text.utf8).write(to: datei)) != nil else { return }
        Task.detached {
            let r = Kern.rufe(["seiten", seite.path, png.path, "--text", datei.path])
            let liste = (r["bloecke"] as? [[String: Any]]) ?? []
            await MainActor.run {
                guard mein == self.lauf, r["ok"] as? Bool == true else { return }
                func d(_ b: [String: Any], _ k: String) -> Double { (b[k] as? NSNumber)?.doubleValue ?? 0 }
                self.bloecke = liste.map { Block(von: Int(d($0, "von")), bis: Int(d($0, "bis")), seite: Int(d($0, "seite")), x0: d($0, "x0"), x1: d($0, "x1"), y0: d($0, "y0"), y1: d($0, "y1"), breite: d($0, "breite"), hoehe: d($0, "hoehe")) }
                self.geaendert?()
            }
        }
    }
}
