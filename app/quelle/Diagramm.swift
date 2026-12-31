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

    private static var gesichtet: URL?
    /// Bilder früherer Fassungen tragen ihr Aussehen noch in <style>, was Typst nur teils versteht: weg damit, sie entstehen neu.
    static func sichte(neu: Bool = false) {
        guard neu || gesichtet != ordner else { return }
        gesichtet = ordner
        for f in (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "svg" {
            if let d = try? Data(contentsOf: f), d.range(of: Data("<style".utf8)) != nil { try? FileManager.default.removeItem(at: f) }
        }
    }

    static func fehlend(_ text: String) -> [String] {
        let b = bloecke(text)
        if !b.isEmpty { sichte() }
        return b.filter { !FileManager.default.fileExists(atPath: datei($0).path) && !gescheitert.contains(hash($0)) }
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

    /// Schreibt das von WebKit ausgerechnete Aussehen an die Elemente und lässt CSS, HTML-Kästen und Grundlinien-Angaben weg, die Typst nicht oder anders versteht.
    private static let festschreiben = """
        const h = document.createElement('div'); h.innerHTML = r.svg; document.body.append(h);
        try {
          const s = h.querySelector('svg'), stil = e => getComputedStyle(e);
          for (const f of s.querySelectorAll('switch > foreignObject')) {   // daneben steht derselbe Text als <text>, nur in der Farbe des Kastens
            const farbe = stil(f.querySelector('.label') || f).color;
            for (const t of f.parentNode.querySelectorAll('text, tspan')) t.style.fill = farbe;
            f.remove();
          }
          for (const l of s.querySelectorAll('.mindmap-node > .label')) {   // runde Knoten: Mermaid setzt den Text an die Mitte, statt ihn dort zu zentrieren
            if (l.transform.baseVal.consolidate()?.matrix.e == 0) l.querySelectorAll('text').forEach(t => t.style.textAnchor = 'middle');
          }
          for (const t of s.querySelectorAll('text')) {
            const lage = stil(t).dominantBaseline, d = { middle: 0.35, central: 0.35, hanging: 0.78, 'text-before-edge': 0.9 }[lage] || 0;
            for (const e of [t, ...t.querySelectorAll('*')]) for (const p of ['dominant-baseline', 'alignment-baseline']) e.removeAttribute(p);
            if (d) t.setAttribute('transform', (t.getAttribute('transform') || '') + ' translate(0,' + (d * parseFloat(stil(t).fontSize)).toFixed(2) + ')');
          }
          const b = s.getBBox(), v = s.viewBox.baseVal, rand = 8;   // Zeitleiste und Journey lassen viel leer: enger fassen, dann wird die Schrift lesbar
          const x0 = Math.max(v.x, b.x - rand), y0 = Math.max(v.y, b.y - rand), x1 = Math.min(v.x + v.width, b.x + b.width + rand), y1 = Math.min(v.y + v.height, b.y + b.height + rand);
          const immer = ['opacity', 'display', 'visibility'], form = ['fill', 'fill-opacity', 'stroke', 'stroke-width', 'stroke-opacity', 'stroke-dasharray', 'stroke-linecap', 'stroke-linejoin'];
          const schrift = ['font-size', 'font-weight', 'font-style', 'text-anchor'];
          const alle = [...s.querySelectorAll('*')].filter(e => e.localName != 'style').map(e => {
            const c = stil(e), text = e.localName == 'text' || e.localName == 'tspan';
            const p = text ? [...immer, ...form, ...schrift] : e.localName == 'g' ? immer : [...immer, ...form];
            return [e, text, p.map(n => [n, c.getPropertyValue(n)])];
          });
          for (const [e, text, werte] of alle) {
            e.removeAttribute('style');
            for (const [n, w] of werte) if (w) e.setAttribute(n, w);
            if (text) e.setAttribute('font-family', 'Helvetica, Arial, sans-serif');
          }
          s.querySelectorAll('style').forEach(e => e.remove());
          if (v.width > 0 && x1 > x0 && y1 > y0) {
            s.setAttribute('viewBox', [x0, y0, x1 - x0, y1 - y0].join(' '));
            s.setAttribute('width', x1 - x0); s.setAttribute('height', y1 - y0);
          }
          s.removeAttribute('style');
          return new XMLSerializer().serializeToString(s);
        } finally { h.remove(); }
        """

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
          themeVariables: { fontFamily: 'Helvetica, Arial, sans-serif', fontSize: '14px', cScale1: '#D4D4D4', cScale4: '#A6A6A6', cScale7: '#C6C6C6', cScale11: '#A6A6A6' },   // sonst fast weiß auf weiß oder Dunkel auf Dunkel
          flowchart: { htmlLabels: false, useMaxWidth: false }, sequence: { useMaxWidth: false }, gantt: { useMaxWidth: false }, class: { htmlLabels: false, useMaxWidth: false }, state: { useMaxWidth: false }, er: { useMaxWidth: false }, pie: { useMaxWidth: false } });
        const r = await mermaid.render('d' + Date.now(), code);
        \(festschreiben)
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
