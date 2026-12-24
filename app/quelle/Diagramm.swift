// Mermaid-Diagramme offline: Code-Block mit Sprache "mermaid" wird in einer unsichtbaren WKWebView zu SVG gerendert
// (nur die mitgelieferte mermaid.min.js, kein Netz) und unter <Tresor>/.heft/diagramme/<hash>.svg gemerkt. Der Kern liest das SVG von dort.
// shortcut: nur Zäune ganz links (kein Einzug in Listen), ein Diagramm nach dem anderen, bei vielen Diagrammen parallel rendern.
import AppKit
import WebKit
import CryptoKit

enum Diagramm {
    /// Muss dem Kern entsprechen (md.rs `diagramm_hash`): SHA-256 des getrimmten Codes, hex, 16 Zeichen.
    nonisolated static func hash(_ code: String) -> String {
        SHA256.hash(data: Data(code.trimmingCharacters(in: .whitespacesAndNewlines).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Code aller ```mermaid-Blöcke des Textes.
    static func bloecke(_ text: String) -> [String] {
        var r: [String] = [], aktuell: [String]? = nil
        for z in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if aktuell != nil {
                if z.hasPrefix("```") { r.append(aktuell!.joined(separator: "\n")); aktuell = nil } else { aktuell!.append(String(z)) }
            } else if z.hasPrefix("```"), z.dropFirst(3).trimmingCharacters(in: .whitespaces).split(separator: " ").first == "mermaid" { aktuell = [] }
        }
        return r
    }

    static var ordner: URL { Tresor.wurzel.appendingPathComponent(".heft/diagramme") }
    static func datei(_ code: String) -> URL { ordner.appendingPathComponent(hash(code) + ".svg") }
    nonisolated(unsafe) static var gescheitert = Set<String>()   // Code, der sich nicht rendern ließ: bleibt Code, wird nicht endlos neu versucht

    static func fehlend(_ text: String) -> [String] {
        bloecke(text).filter { !FileManager.default.fileExists(atPath: datei($0).path) && !gescheitert.contains(hash($0)) }
    }

    /// Rendert alle noch fehlenden Diagramme des Textes in den Cache.
    static func sorge(_ text: String) async {
        for code in fehlend(text) {
            if let svg = await rendere(code) {
                try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
                try? Data(svg.utf8).write(to: datei(code), options: .atomic)
            } else { gescheitert.insert(hash(code)) }
        }
    }

    private static var quelle: String? = {
        let u = Bundle.main.resourceURL?.appendingPathComponent("mermaid.min.js")
        return u.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }()
    private static var web: WKWebView?
    private static var bereit = false
    private static let loader = Lader()

    private final class Lader: NSObject, WKNavigationDelegate {
        var weiter: CheckedContinuation<Void, Never>?
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) { weiter?.resume(); weiter = nil }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { weiter?.resume(); weiter = nil }
        // Nichts außer der eigenen leeren Seite laden.
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.scheme == "about" ? .allow : .cancel }
    }

    /// SVG für einen Mermaid-Code oder nil (Syntaxfehler, Skript fehlt, Zeitüberschreitung).
    static func rendere(_ code: String) async -> String? {
        guard code.utf16.count <= 50_000, let js = quelle else { return nil }   // darüber zeichnet Mermaid statt des Diagramms ein rotes Fehlerbild
        if web == nil {
            let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
            let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: c)
            w.navigationDelegate = loader
            web = w
        }
        let w = web!
        if !bereit {
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in loader.weiter = k; w.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: URL(string: "about:blank")) }
            do { _ = try await w.evaluateJavaScript(js) } catch { return nil }
            bereit = true
        }
        // Schwarz-weiß; htmlLabels aus, weil Typst (SVG-Renderer) kein foreignObject zeichnet.
        let skript = """
        mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: 'neutral', htmlLabels: false,
          themeVariables: { fontFamily: 'Helvetica, Arial, sans-serif', fontSize: '14px' },
          flowchart: { htmlLabels: false, useMaxWidth: false }, sequence: { useMaxWidth: false }, gantt: { useMaxWidth: false }, class: { htmlLabels: false, useMaxWidth: false }, state: { useMaxWidth: false }, er: { useMaxWidth: false }, pie: { useMaxWidth: false } });
        const r = await mermaid.render('d' + Date.now(), code);
        return r.svg;
        """
        let ergebnis: String? = await withTaskGroup(of: String?.self) { g in
            g.addTask { @MainActor in try? await w.callAsyncJavaScript(skript, arguments: ["code": code], contentWorld: .page) as? String }
            g.addTask { try? await Task.sleep(for: .seconds(15)); return nil }
            let e = await g.next() ?? nil
            g.cancelAll()
            return e
        }
        guard let svg = ergebnis, svg.contains("<svg"), !svg.contains("Syntax error") else { return nil }
        return svg
    }
}
