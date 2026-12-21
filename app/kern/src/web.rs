// Website-Export: jede Seite wird eine HTML-Datei, dazu index.html mit Baum und stil.css. Keine Skripte, keine fremden Adressen.
// Verweise [[Seite]] werden relative Links, Bilder werden mitkopiert, Mermaid-Diagramme kommen als SVG aus dem Cache.
use crate::links::{falte, links, Index};
use crate::{md, tresor};
use pulldown_cmark::{html, CodeBlockKind, CowStr, Event, Options, Parser, Tag, TagEnd};
use std::collections::BTreeMap;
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
    format!("<!doctype html>\n<html lang=\"de\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>{}</title><link rel=\"stylesheet\" href=\"{w}stil.css\"></head><body><nav><a href=\"{w}index.html\">&larr; Start</a></nav><main>\n{inhalt}\n</main></body></html>\n", esc(titel))
}

/// Seitentext -> HTML. `rel` = Pfad der Seite im Tresor (mit .md), `namen` = alle exportierten Seiten ohne .md.
fn rendere(text: &str, rel: &str, wurzel: &Path, ziel: &Path, namen: &[String], ix: &Index) -> String {
    let ordner = ordner_von(rel);
    let eigen = rel.strip_suffix(".md").unwrap_or(rel);
    // [[Verweise]] -> normale Markdown-Links (von hinten, damit die Bereiche stimmen)
    let mut t = text.to_string();
    for l in links(text).into_iter().rev() {
        let anzeige = l.text.clone().unwrap_or_else(|| l.ziel.clone());
        let neu = match ix.loese(&l.ziel, eigen, namen) {
            Some(i) => format!("[{}]({})", anzeige.replace(']', "\\]"), kodiere(&relativ(ordner, &format!("{}.html", namen[i])))),
            None => anzeige,
        };
        t.replace_range(l.bereich, &neu);
    }
    let opt = Options::ENABLE_TABLES | Options::ENABLE_TASKLISTS | Options::ENABLE_STRIKETHROUGH | Options::ENABLE_YAML_STYLE_METADATA_BLOCKS | Options::ENABLE_MATH;
    let seitenordner = wurzel.join(ordner);
    let mut ev: Vec<Event> = vec![];
    let (mut meta, mut bild, mut code): (bool, bool, Option<(bool, String)>) = (false, false, None);
    for e in Parser::new_ext(&t, opt) {
        match e {
            Event::Start(Tag::MetadataBlock(_)) => meta = true,
            Event::End(TagEnd::MetadataBlock(_)) => meta = false,
            _ if meta => {}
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
            // Roh-HTML aus Notizen wird als Text gezeigt (keine Skripte); Kommentare wie <!-- seitenumbruch --> verschwinden
            Event::Html(s) | Event::InlineHtml(s) => if !s.trim_start().starts_with("<!--") { ev.push(Event::Text(s)) },
            Event::Start(Tag::Image { link_type, dest_url, title, id }) => {
                bild = true;
                let r = dest_url.replace("%20", " ");
                let r = r.trim_start_matches('/');
                let p = seitenordner.join(r);
                let ok = !r.contains("://") && p.canonicalize().ok().zip(wurzel.canonicalize().ok()).is_some_and(|(a, w)| a.starts_with(w) && a.is_file());
                let d = if ok {
                    let z = ziel.join(ordner).join(r);
                    if let Some(o) = z.parent() { let _ = std::fs::create_dir_all(o); }
                    let _ = std::fs::copy(&p, &z);
                    CowStr::from(kodiere(r))
                } else { dest_url };
                ev.push(Event::Start(Tag::Image { link_type, dest_url: d, title, id }));
            }
            Event::End(TagEnd::Image) => { bild = false; ev.push(e) }
            // Alt-Text "Beschriftung|klein": Größenangabe gehört nicht in den Text
            Event::Text(s) if bild => {
                let n = match s.rsplit_once('|') { Some((c, g)) if g.trim() == "klein" || g.trim() == "halb" || g.trim().parse::<u32>().is_ok() => c.trim().to_string(), _ => s.to_string() };
                ev.push(Event::Text(n.into()))
            }
            Event::Start(Tag::Link { link_type, dest_url, title, id }) => {
                let d = match dest_url.strip_suffix(".md") { Some(b) if !dest_url.contains("://") => CowStr::from(format!("{b}.html")), _ => dest_url };
                ev.push(Event::Start(Tag::Link { link_type, dest_url: d, title, id }));
            }
            e => ev.push(e),
        }
    }
    let mut o = String::new();
    html::push_html(&mut o, ev.into_iter());
    o
}

/// `heft-kern website <tresor> <ziel>`: gibt die Zahl der Seiten zurück. Schreibt nur in `ziel`, löscht nichts.
pub fn exportiere(wurzel: &Path, ziel: &Path) -> Result<usize, String> {
    let w = wurzel.canonicalize().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(ziel).map_err(|e| e.to_string())?;
    let z: PathBuf = ziel.canonicalize().map_err(|e| e.to_string())?;
    if z == w { return Err("Ziel darf nicht der Tresor selbst sein".into()); }
    let alle: Vec<_> = tresor::lade(&w).into_iter().filter(|s| !["Vorlagen", "Templates"].contains(&s.pfad.split('/').next().unwrap_or(""))).collect();
    let namen: Vec<String> = alle.iter().map(|s| s.pfad.trim_end_matches(".md").to_string()).collect();
    let ix = Index::neu(&namen);
    let mut baum = Knoten::default();
    for (s, n) in alle.iter().zip(&namen) {
        let t = tresor::titel(s);
        let body = rendere(&s.text, &s.pfad, &w, &z, &namen, &ix);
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
    Ok(alle.len())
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
        assert_eq!(exportiere(&v, &o).unwrap(), 2);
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
        assert!(exportiere(&v, &v).is_err());
        let _ = std::fs::remove_dir_all(&t);
    }
}
