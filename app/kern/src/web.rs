// Website-Export: jede Seite wird eine HTML-Datei, dazu index.html mit Baum und stil.css. Keine Skripte, keine fremden Adressen.
// Verweise [[Seite]] werden relative Links, Bilder werden mitkopiert, Mermaid-Diagramme kommen als SVG aus dem Cache.
use crate::links::{falte, links, Index};
use crate::{md, tresor};
use pulldown_cmark::{html, CodeBlockKind, CowStr, Event, Options, Parser, Tag, TagEnd};
use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};

const CSS: &str = "\
:root{color-scheme:light dark;--fg:#000;--bg:#fff;--grau:#666;--linie:#ddd}
@media(prefers-color-scheme:dark){:root{--fg:#fff;--bg:#000;--grau:#999;--linie:#333}}
body{margin:0;background:var(--bg);color:var(--fg);font:17px/1.6 -apple-system,BlinkMacSystemFont,\"Helvetica Neue\",Helvetica,Arial,sans-serif}
main,nav{max-width:42rem;margin:0 auto;padding:1rem 1.25rem}
nav a{color:var(--grau);text-decoration:none}
a{color:var(--fg)}
h1,h2,h3{line-height:1.25}
img,svg{max-width:100%;height:auto}
pre,code{font:14px/1.5 ui-monospace,Menlo,monospace}
pre{overflow:auto;padding:.8rem 1rem;border:1px solid var(--linie);border-radius:8px}
code.math,pre.math{font-family:\"Times New Roman\",serif;color:var(--grau)}
blockquote{margin:1rem 0;padding:.1rem 1rem;border-left:3px solid var(--linie);color:var(--grau)}
table{border-collapse:collapse}th,td{border:1px solid var(--linie);padding:.3rem .6rem}
figure.diagramm{margin:1rem 0;text-align:center}
ul.baum{list-style:none;padding-left:1.2rem}ul.baum>li{margin:.2rem 0}
";

fn esc(s: &str) -> String { s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;") }

/// Prozent-Kodierung für Pfade in href/src (Schrägstriche bleiben).
fn kodiere(s: &str) -> String {
    s.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-_.~/".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect()
}

/// Gegenstück zu `kodiere`: "%C3%BC" -> "ü". Ungültiges bleibt stehen.
pub fn dekodiere(s: &str) -> String {
    let (b, mut o, mut i) = (s.as_bytes(), vec![], 0);
    while i < b.len() {
        let hex = if b[i] == b'%' { b.get(i + 1..i + 3).filter(|h| h.iter().all(u8::is_ascii_hexdigit)) } else { None };
        match hex.and_then(|h| u8::from_str_radix(std::str::from_utf8(h).ok()?, 16).ok()) { Some(x) => { o.push(x); i += 3 } None => { o.push(b[i]); i += 1 } }
    }
    String::from_utf8(o).unwrap_or_else(|_| s.to_string())
}

/// Name der HTML-Datei je Seite. `index.html` gehört der Übersicht, eine Seite "index" weicht aus (auch "Index": der Mac unterscheidet nicht).
fn ausgabenamen(namen: &[String]) -> Vec<String> {
    let belegt: HashSet<String> = namen.iter().map(|n| n.to_lowercase()).collect();
    namen.iter().map(|n| if n.to_lowercase() == "index" { (2..).map(|i| format!("{n}-{i}")).find(|k| !belegt.contains(&k.to_lowercase())).unwrap() } else { n.clone() }).collect()
}

/// Nimmt `<!-- … -->` aus dem Markdown, auch über mehrere Absätze; in Code und Formeln bleibt es stehen.
/// Ein nie geschlossener Kommentar am Zeilenanfang verbirgt den Rest, wie im Browser.
fn ohne_kommentare(t: &str, opt: Options) -> String {
    let code: Vec<_> = Parser::new_ext(t, opt).into_offset_iter()
        .filter(|(e, _)| matches!(e, Event::Start(Tag::CodeBlock(_)) | Event::Code(_) | Event::InlineMath(_) | Event::DisplayMath(_))).map(|(_, r)| r).collect();
    let (mut o, mut pos) = (String::new(), 0);
    while let Some(a) = t[pos..].find("<!--").map(|x| x + pos) {
        if let Some(r) = code.iter().find(|r| r.contains(&a)) { o.push_str(&t[pos..r.end]); pos = r.end; continue }
        if t[..a].bytes().rev().take_while(|b| *b == b'\\').count() % 2 == 1 { o.push_str(&t[pos..a + 4]); pos = a + 4; continue }
        match t[a + 2..].find("-->") {
            Some(e) => { o.push_str(&t[pos..a]); pos = a + 2 + e + 3 }
            None if t[..a].rsplit('\n').next().unwrap_or("").trim().is_empty() => { o.push_str(&t[pos..a]); pos = t.len() }
            None => break,
        }
    }
    o.push_str(&t[pos..]);
    o
}

/// Relativer Pfad von Ordner `von` ("" = Wurzel) zur Datei `ziel`.
fn relativ(von: &str, ziel: &str) -> String {
    let v: Vec<&str> = von.split('/').filter(|x| !x.is_empty()).collect();
    let z: Vec<&str> = ziel.split('/').collect();
    let n = v.iter().zip(&z).take_while(|(a, b)| a == b).count().min(z.len() - 1);
    let mut o: Vec<&str> = vec![".."; v.len() - n];
    o.extend(&z[n..]);
    o.join("/")
}

fn ordner_von(p: &str) -> &str { p.rsplit_once('/').map(|x| x.0).unwrap_or("") }

#[derive(Default)]
struct Knoten { seiten: Vec<(String, String)>, unter: BTreeMap<String, Knoten> }

fn index_html(k: &Knoten, tief: bool) -> String {
    let mut s = String::new();
    s.push_str(if tief { "<ul class=\"baum\">" } else { "<ul class=\"baum\" style=\"padding-left:0\">" });
    let mut p = k.seiten.clone();
    p.sort_by_key(|(_, t)| falte(t));
    for (href, t) in p { s.push_str(&format!("<li><a href=\"{}\">{}</a></li>", kodiere(&href), esc(&t))); }
    for (n, u) in &k.unter { s.push_str(&format!("<li><strong>{}</strong>{}</li>", esc(n), index_html(u, true))); }
    s.push_str("</ul>");
    s
}

fn seite_html(titel: &str, wurzel_rel: &str, inhalt: &str) -> String {
    let w = if wurzel_rel.is_empty() { String::new() } else { format!("{wurzel_rel}/") };
    format!("<!doctype html>\n<html lang=\"{}\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>{}</title><link rel=\"stylesheet\" href=\"{w}stil.css\"></head><body><nav><a href=\"{w}index.html\">&larr; Start</a></nav><main>\n{inhalt}\n</main></body></html>\n", if crate::englisch() { "en" } else { "de" }, esc(titel))
}

/// Was für alle Seiten eines Exports gleich ist. `namen` = Seiten ohne .md, `aus` = ihre HTML-Dateien ohne .html, `html` = `aus` klein mit Endung.
struct Export<'a> { wurzel: &'a Path, ziel: &'a Path, namen: &'a [String], aus: &'a [String], html: HashSet<String>, ix: Index }

impl Export<'_> {
    /// Datei im Tresor, auf die `d` von `ordner` aus zeigt (Pfad ab Wurzel). Zeigt der Pfad hinaus: None.
    fn datei(&self, ordner: &str, d: &str) -> Option<String> {
        [dekodiere(d), d.to_string()].iter().find_map(|p| {
            let a = self.wurzel.join(ordner).join(p.trim_start_matches('/')).canonicalize().ok().filter(|a| a.is_file())?;
            Some(a.strip_prefix(self.wurzel).ok()?.to_string_lossy().to_string())
        })
    }

    /// Kopiert an denselben Ort im Ziel, nicht an den geschriebenen Pfad: mit "../" läge der sonst außerhalb, im schlimmsten Fall auf dem Original.
    fn kopiere(&self, rel: &str, fehlt: &mut Vec<String>) {
        let z = self.ziel.join(rel);
        let Some(o) = z.parent() else { return };
        let _ = std::fs::create_dir_all(o);
        // liegt der Tresor selbst im Ziel, kann der Ordner wieder in ihm landen: dort nie schreiben
        let frei = o.canonicalize().is_ok_and(|o| !o.starts_with(self.wurzel));
        if (!frei || std::fs::copy(self.wurzel.join(rel), &z).is_err()) && !fehlt.iter().any(|f| f == rel) { fehlt.push(rel.to_string()) }
    }

    /// Adresse eines Links: Seite -> ihre HTML-Datei, Datei im Tresor -> mitkopiert, alles andere bleibt.
    fn link(&self, ordner: &str, d: &str, fehlt: &mut Vec<String>) -> String {
        let schema: String = d.chars().filter(|c| *c > ' ').collect::<String>().to_lowercase();
        if ["javascript:", "vbscript:", "data:"].iter().any(|s| schema.starts_with(s)) { return String::new() }
        let (p, anker) = match (self.datei(ordner, d), d.find('#')) { (None, Some(i)) => d.split_at(i), _ => (d, "") };
        if let Some(rel) = self.datei(ordner, p) {
            if let Some(i) = rel.strip_suffix(".md").and_then(|n| self.namen.iter().position(|x| x == n)) { return kodiere(&relativ(ordner, &format!("{}.html", self.aus[i]))) + anker }
            // Verstecktes und nicht exportierte Seiten bleiben draußen; eine Datei "Seite.html" darf die exportierte Seite nicht ersetzen
            if !rel.ends_with(".md") && !rel.split('/').any(|t| t.starts_with('.')) && !self.html.contains(&rel.to_lowercase()) {
                self.kopiere(&rel, fehlt);
                return kodiere(&relativ(ordner, &rel)) + anker;
            }
        }
        match p.strip_suffix(".md") { Some(b) if !d.contains("://") => format!("{b}.html{anker}"), _ => d.to_string() }
    }
}

/// Seitentext -> HTML. `rel` = Pfad der Seite im Tresor (mit .md). Was sich nicht kopieren ließ, kommt nach `fehlt`.
fn rendere(text: &str, rel: &str, x: &Export, fehlt: &mut Vec<String>) -> String {
    let ordner = ordner_von(rel);
    let eigen = rel.strip_suffix(".md").unwrap_or(rel);
    // [[Verweise]] -> normale Markdown-Links (von hinten, damit die Bereiche stimmen)
    let mut t = text.to_string();
    for l in links(text).into_iter().rev() {
        let anzeige = l.text.clone().unwrap_or_else(|| l.ziel.clone());
        let neu = match x.ix.loese(&l.ziel, eigen, x.namen) {
            Some(i) => format!("[{}]({})", anzeige.replace(']', "\\]"), kodiere(&relativ(ordner, &format!("{}.html", x.aus[i])))),
            None => anzeige,
        };
        t.replace_range(l.bereich, &neu);
    }
    let opt = Options::ENABLE_TABLES | Options::ENABLE_TASKLISTS | Options::ENABLE_STRIKETHROUGH | Options::ENABLE_MATH;
    let t = crate::md::breite_tabellen(&ohne_kommentare(&crate::md::ohne_kopf(&t), opt)).0;
    let seitenordner = x.wurzel.join(ordner);
    let mut ev: Vec<Event> = vec![];
    let (mut bild, mut code): (bool, Option<(bool, String)>) = (false, None);
    for e in Parser::new_ext(&t, opt) {
        match e {
            Event::Start(Tag::CodeBlock(k)) => {
                let m = matches!(&k, CodeBlockKind::Fenced(l) if l.trim() == "mermaid");
                code = Some((m, String::new()));
                if !m { ev.push(Event::Start(Tag::CodeBlock(k))) }
            }
            Event::Text(s) if code.is_some() => code.as_mut().unwrap().1.push_str(&s),
            Event::End(TagEnd::CodeBlock) => {
                let (m, c) = code.take().unwrap_or_default();
                match (m, if m { md::diagramm_svg(&c, &seitenordner) } else { None }) {
                    (true, Some(svg)) => ev.push(Event::Html(format!("<figure class=\"diagramm\">{svg}</figure>\n").into())),
                    (true, None) => { ev.push(Event::Start(Tag::CodeBlock(CodeBlockKind::Fenced("mermaid".into())))); ev.push(Event::Text(c.into())); ev.push(Event::End(TagEnd::CodeBlock)) }
                    _ => { ev.push(Event::Text(c.into())); ev.push(Event::End(TagEnd::CodeBlock)) }
                }
            }
            Event::InlineMath(s) => ev.push(Event::Html(format!("<code class=\"math\">{}</code>", esc(&s)).into())),
            Event::DisplayMath(s) => ev.push(Event::Html(format!("<pre class=\"math\"><code>{}</code></pre>", esc(&s)).into())),
            // Roh-HTML aus Notizen wird als Text gezeigt (keine Skripte); Kommentare sind schon weg
            Event::Html(s) | Event::InlineHtml(s) => ev.push(Event::Text(s)),
            Event::Start(Tag::Image { link_type, dest_url, title, id }) => {
                bild = true;
                let d = match x.datei(ordner, &dest_url) {
                    Some(rel) => { x.kopiere(&rel, fehlt); CowStr::from(kodiere(&relativ(ordner, &rel))) }
                    None => dest_url,
                };
                ev.push(Event::Start(Tag::Image { link_type, dest_url: d, title, id }));
            }
            Event::End(TagEnd::Image) => { bild = false; ev.push(e) }
            // Alt-Text "Beschriftung|klein": Größenangabe gehört nicht in den Text
            Event::Text(s) if bild => {
                let n = match s.rsplit_once('|') { Some((c, g)) if g.trim() == "klein" || g.trim() == "halb" || g.trim().parse::<u32>().is_ok() => c.trim().to_string(), _ => s.to_string() };
                ev.push(Event::Text(n.into()))
            }
            Event::Start(Tag::Link { link_type, dest_url, title, id }) => {
                let d = CowStr::from(x.link(ordner, &dest_url, fehlt));
                ev.push(Event::Start(Tag::Link { link_type, dest_url: d, title, id }));
            }
            e => ev.push(e),
        }
    }
    let mut o = String::new();
    html::push_html(&mut o, ev.into_iter());
    o
}

/// `heft-kern website <tresor> <ziel>`: gibt die Zahl der Seiten zurück und was sich nicht kopieren ließ. Schreibt nur in `ziel`, löscht nichts.
pub fn exportiere(wurzel: &Path, ziel: &Path) -> Result<(usize, Vec<String>), String> {
    let w = wurzel.canonicalize().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(ziel).map_err(|e| e.to_string())?;
    let z: PathBuf = ziel.canonicalize().map_err(|e| e.to_string())?;
    if z.starts_with(&w) { return Err(if crate::englisch() { "The destination must not be inside the vault" } else { "Ziel darf nicht im Tresor liegen" }.into()); }
    let alle: Vec<_> = tresor::lade(&w).into_iter().filter(|s| !["Vorlagen", "Templates"].contains(&s.pfad.split('/').next().unwrap_or(""))).collect();
    let namen: Vec<String> = alle.iter().map(|s| s.pfad.strip_suffix(".md").unwrap_or(&s.pfad).to_string()).collect();
    let aus = ausgabenamen(&namen);
    let x = Export { wurzel: &w, ziel: &z, namen: &namen, aus: &aus, html: aus.iter().map(|n| format!("{}.html", n.to_lowercase())).collect(), ix: Index::neu(&namen) };
    let (mut baum, mut fehlt) = (Knoten::default(), vec![]);
    for (s, n) in alle.iter().zip(&aus) {
        let t = tresor::titel(s);
        let body = rendere(&s.text, &s.pfad, &x, &mut fehlt);
        let datei = z.join(format!("{n}.html"));
        if let Some(o) = datei.parent() { std::fs::create_dir_all(o).map_err(|e| e.to_string())?; }
        let tiefe = n.matches('/').count();
        let hoch = vec![".."; tiefe].join("/");
        std::fs::write(&datei, seite_html(&t, &hoch, &body)).map_err(|e| e.to_string())?;
        let mut k = &mut baum;
        for teil in ordner_von(n).split('/').filter(|x| !x.is_empty()) { k = k.unter.entry(teil.to_string()).or_default(); }
        k.seiten.push((format!("{n}.html"), t));
    }
    let name = w.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
    let name = if name.is_empty() { "Heft".to_string() } else { name };
    std::fs::write(z.join("index.html"), seite_html(&name, "", &format!("<h1>{}</h1>\n{}", esc(&name), index_html(&baum, false)))).map_err(|e| e.to_string())?;
    std::fs::write(z.join("stil.css"), CSS).map_err(|e| e.to_string())?;
    Ok((alle.len(), fehlt))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn website_mini_tresor() {
        let t = std::env::temp_dir().join(format!("heft-web-{}", std::process::id()));
        let (v, o) = (t.join("vault"), t.join("aus"));
        let _ = std::fs::remove_dir_all(&t);
        std::fs::create_dir_all(v.join("Fach/bilder")).unwrap();
        std::fs::create_dir_all(v.join("Vorlagen")).unwrap();
        std::fs::create_dir_all(v.join(".heft/diagramme")).unwrap();
        std::fs::create_dir_all(v.join(".versteckt")).unwrap();
        std::fs::write(v.join("Start.md"), "# Start <b>\n\nSiehe [[Fach/Übung 1]] und [[Fehlt|nirgends]] und [[Start]].\n\n<script>alert(1)</script>\n\nFormel $a^2$ und\n\n$$\\frac{1}{2}$$\n").unwrap();
        std::fs::write(v.join("Fach/Übung 1.md"), "---\nx: y\n---\n# Übung\n\nZurück: [[Start|zum Anfang]]\n\n![Bild|klein](bilder/p.png)\n\n```mermaid\ngraph TD\n  A-->B\n```\n\n```rust\nlet a = 1 < 2;\n```\n").unwrap();
        std::fs::write(v.join("Fach/bilder/p.png"), b"png").unwrap();
        std::fs::write(v.join("Vorlagen/V.md"), "# Vorlage").unwrap();
        std::fs::write(v.join(".versteckt/h.md"), "# Geheim").unwrap();
        std::fs::write(v.join(format!(".heft/diagramme/{}.svg", md::diagramm_hash("graph TD\n  A-->B"))), "<svg id=\"x\"><g>Knoten</g></svg>").unwrap();
        assert_eq!(exportiere(&v, &o).unwrap(), (2, vec![]));
        let start = std::fs::read_to_string(o.join("Start.html")).unwrap();
        assert!(start.contains("href=\"Fach/%C3%9Cbung%201.html\">Fach/Übung 1</a>"), "{start}");
        assert!(start.contains("nirgends") && !start.contains("[["));
        assert!(start.contains("Start &lt;b&gt;") && start.contains("&lt;script&gt;") && !start.contains("<script>"));
        assert!(start.contains("<code class=\"math\">a^2</code>") && start.contains("<pre class=\"math\"><code>\\frac{1}{2}</code></pre>"));
        assert!(start.contains("href=\"stil.css\""));
        let u = std::fs::read_to_string(o.join("Fach/Übung 1.html")).unwrap();
        assert!(u.contains("href=\"../Start.html\">zum Anfang</a>") && u.contains("href=\"../stil.css\""));
        assert!(u.contains("<img src=\"bilder/p.png\" alt=\"Bild\"") && o.join("Fach/bilder/p.png").is_file());
        assert!(u.contains("<figure class=\"diagramm\"><svg id=\"x\">") && u.contains("1 &lt; 2") && !u.contains("x: y"));
        let i = std::fs::read_to_string(o.join("index.html")).unwrap();
        assert!(i.contains("href=\"Fach/%C3%9Cbung%201.html\"") && i.contains("href=\"Start.html\"") && !i.contains("Vorlage") && !i.contains("Geheim"));
        assert!(!o.join("Vorlagen").exists() && !o.join(".versteckt").exists() && o.join("stil.css").is_file());
        for h in [&start, &u, &i] { assert!(!h.contains("http://") && !h.contains("https://") && !h.contains("<script")); }
        assert!(exportiere(&v, &v).is_err() && exportiere(&v, &v.join("Fach")).is_err());
        // "../vault/…" verlässt den Tresor und kommt zurück: Original bleibt heil, Bild landet im Ziel
        std::fs::write(v.join("Umweg.md"), "![x](../vault/Fach/bilder/p.png)").unwrap();
        std::fs::write(v.join("Fach/Hoch.md"), "![x](../oben.png)").unwrap();
        std::fs::write(v.join("oben.png"), b"oben").unwrap();
        exportiere(&v, &o).unwrap();
        assert_eq!(std::fs::read(v.join("Fach/bilder/p.png")).unwrap(), b"png");
        assert!(std::fs::read_to_string(o.join("Umweg.html")).unwrap().contains("src=\"Fach/bilder/p.png\""));
        assert!(std::fs::read_to_string(o.join("Fach/Hoch.html")).unwrap().contains("src=\"../oben.png\"") && o.join("oben.png").is_file());
        // Ziel = Ordner über dem Tresor, darin ein gleichnamiger Unterordner: nichts im Tresor überschreiben
        std::fs::create_dir_all(v.join("vault")).unwrap();
        std::fs::write(v.join("vault/oben.png"), b"anderes").unwrap();
        std::fs::write(v.join("Gleich.md"), "![x](vault/oben.png)").unwrap();
        exportiere(&v, &t).unwrap();
        assert_eq!(std::fs::read(v.join("oben.png")).unwrap(), b"oben");
        let _ = std::fs::remove_dir_all(&t);
    }

    #[test]
    fn index_anhaenge_und_links() {
        let t = std::env::temp_dir().join(format!("heft-web2-{}", std::process::id()));
        let (v, o) = (t.join("vault"), t.join("aus"));
        let _ = std::fs::remove_dir_all(&t);
        std::fs::create_dir_all(v.join("Fach")).unwrap();
        std::fs::create_dir_all(v.join("Vorlagen")).unwrap();
        for (p, s) in [
            ("Index.md", "# Meine Indexseite\n\nINDEXTEXT"), ("index-2.md", "# Zwei"), ("a.md", "NUR A"), ("a.md.md", "NUR AMD"), ("Vorlagen/V.md", "x"), (".geheim", "x"),
            ("S.md", "[[Index]] [i](Index.md#teil) [ü](Fach/%C3%BC.md) ![u](Fach/%C3%BC.png) [pdf](Fach/d%201.pdf#page=2) [roh](Fach/a%zz.txt) [js](JavaScript:alert) [g](.geheim) [v](Vorlagen/V.md) [web](https://example.org/x.md) [selbst](a.html) [weg](fehlt.pdf)"),
            ("a.html", "ANHANG"), ("Fach/ü.md", "# Ü"), ("Fach/ü.png", "png"), ("Fach/d 1.pdf", "pdf"), ("Fach/a%zz.txt", "txt"),
        ] { std::fs::write(v.join(p), s).unwrap(); }
        assert_eq!(exportiere(&v, &o).unwrap(), (6, vec![]));
        let lies = |p: &str| std::fs::read_to_string(o.join(p)).unwrap_or_default();
        assert!(lies("index.html").contains("href=\"Index-3.html\">Meine Indexseite</a>") && lies("Index-3.html").contains("INDEXTEXT") && lies("index-2.html").contains("Zwei"));
        assert!(lies("a.html").contains("NUR A") && !lies("a.html").contains("NUR AMD") && lies("a.md.html").contains("NUR AMD"));
        let s = lies("S.html");
        for h in ["Index-3.html\">Index", "Index-3.html#teil\">i", "Fach/%C3%BC.html\">ü", "Fach/d%201.pdf#page=2\">pdf", "Fach/a%25zz.txt\">roh", "\">js", "https://example.org/x.md\">web", "a.html\">selbst", "fehlt.pdf\">weg"] { assert!(s.contains(&format!("href=\"{h}").replace("href=\"\">js", "href=\"\">js")), "{h}: {s}"); }
        assert!(s.contains("src=\"Fach/%C3%BC.png\"") && !s.to_lowercase().contains("javascript"));
        assert!(o.join("Fach/ü.png").is_file() && o.join("Fach/d 1.pdf").is_file() && o.join("Fach/a%zz.txt").is_file());
        assert!(!o.join(".geheim").exists() && !o.join("Vorlagen").exists());
        // lässt sich ein Anhang nicht kopieren, wird er genannt
        std::fs::remove_file(o.join("Fach/d 1.pdf")).unwrap();
        std::fs::create_dir(o.join("Fach/d 1.pdf")).unwrap();
        assert_eq!(exportiere(&v, &o).unwrap().1, vec!["Fach/d 1.pdf".to_string()]);
        let _ = std::fs::remove_dir_all(&t);
    }

    #[test]
    fn kommentare() {
        let k = |t: &str| ohne_kommentare(t, Options::ENABLE_MATH);
        assert_eq!(k("a\n\n<!--\nPRIVAT\n\n```\nx\n```\n-->\n\nb"), "a\n\n\n\nb");
        assert_eq!(k("<!-- x --> WICHTIG"), " WICHTIG");
        assert_eq!(k("vor <!-- a\n\nb --> nach <!-- c -->ende"), "vor  nach ende");
        assert_eq!(k("a\n<!-- offen\n\nPRIVAT"), "a\n");
        for t in ["`<!-- x -->` da", "```\n<!-- x -->\n```\n", "    <!-- x -->\n", "\\<!-- x -->", "im Satz <!-- offen", "<!-- "] {
            assert_eq!(k(t), if t == "<!-- " { "" } else { t });
        }
    }
}
