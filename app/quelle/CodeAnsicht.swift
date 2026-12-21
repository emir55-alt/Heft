// Skripte im Schulordner nur ansehen: Monospace, Zeilennummern, nicht änderbar. Zum Abschreiben ins Protokoll (Cmd+C).
import SwiftUI
import AppKit

struct CodeAnsicht: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView()
        let alt = s.documentView as! NSTextView
        let tv = OhneNummern(frame: alt.frame, textContainer: alt.textContainer!)
        tv.autoresizingMask = alt.autoresizingMask; tv.isVerticallyResizable = true; tv.maxSize = alt.maxSize
        s.documentView = tv
        tv.isEditable = false; tv.isSelectable = true; tv.drawsBackground = false; s.drawsBackground = false
        tv.textContainerInset = NSSize(width: 40, height: 20)
        return s
    }

    func updateNSView(_ s: NSScrollView, context: Context) {
        let tv = s.documentView as! NSTextView
        guard context.coordinator.geladen != url else { return }
        context.coordinator.geladen = url
        let schrift = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        // shortcut: Dateien über 2 MB werden abgeschnitten, reicht für Schulskripte
        let daten = (try? FileHandle(forReadingFrom: url).readData(ofLength: 2_000_000)) ?? Data()
        guard let text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .isoLatin1) else { return }
        let zeilen = text.components(separatedBy: "\n"), breite = String(zeilen.count).count
        let a = NSMutableAttributedString()
        for (i, z) in zeilen.enumerated() {
            a.append(NSAttributedString(string: String(repeating: " ", count: breite - String(i + 1).count) + "\(i + 1)   ", attributes: [.font: schrift, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.3)]))
            a.append(NSAttributedString(string: z + (i < zeilen.count - 1 ? "\n" : ""), attributes: [.font: schrift, .foregroundColor: NSColor.labelColor]))
        }
        tv.textStorage?.setAttributedString(a)
        tv.scroll(.zero)
    }

    func makeCoordinator() -> Koord { Koord() }
    final class Koord { var geladen: URL? }
}

/// Kopieren ohne die vorangestellten Zeilennummern.
final class OhneNummern: NSTextView {
    override func copy(_ sender: Any?) {
        let t = selectedRanges.map { (string as NSString).substring(with: $0.rangeValue) }.joined(separator: "\n")
        let rein = t.replacingOccurrences(of: #"(?m)^ *\d+   "#, with: "", options: .regularExpression)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(rein, forType: .string)
    }
}
