// Markierter Absatz in "Seiten": Blockliste (Byte-Bereiche, Seite, Rechteck) aus dem Vorschau-Lauf (Modell.swift), Block zur Cursorposition.
import AppKit

nonisolated struct Block {
    var von = 0, bis = 0, seite = 1
    var x0 = 0.0, x1 = 0.0, y0 = 0.0, y1 = 0.0, breite = 1.0, hoehe = 1.0
}

final class Markierung {
    static let eins = Markierung()
    var bloecke: [Block] = []
    /// Byte-Position im Text. Erst auf Nachfrage gerechnet: jede Cursorbewegung ginge sonst durch die ganze Seite (1 MB: 5 ms).
    var cursor: Int { String((ansicht?.string ?? "").utf16.prefix(pos))?.utf8.count ?? 0 }
    private weak var ansicht: NSTextView?
    private var pos = 0
    var geaendert: (() -> Void)?            // Block oder Liste neu

    init() {
        NotificationCenter.default.addObserver(forName: Notification.Name("HeftCursor"), object: nil, queue: .main) { [self] n in
            MainActor.assumeIsolated {
                pos = n.userInfo?["pos"] as? Int ?? 0
                ansicht = n.object as? NSTextView
                geaendert?()
            }
        }
    }

    /// Der Block, in dem der Cursor steht (in einer Leerzeile: der davor).
    var aktuell: Block? { let c = cursor; return bloecke.last { $0.von <= c } ?? bloecke.first }

    nonisolated static func liste(_ r: [String: Any]) -> [Block] {
        func d(_ b: [String: Any], _ k: String) -> Double { (b[k] as? NSNumber)?.doubleValue ?? 0 }
        return ((r["bloecke"] as? [[String: Any]]) ?? []).map { Block(von: Int(d($0, "von")), bis: Int(d($0, "bis")), seite: Int(d($0, "seite")), x0: d($0, "x0"), x1: d($0, "x1"), y0: d($0, "y0"), y1: d($0, "y1"), breite: d($0, "breite"), hoehe: d($0, "hoehe")) }
    }
}
