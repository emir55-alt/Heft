use std::path::Path;
use pulldown_cmark::{TextMergeWithOffset, Alignment, CodeBlockKind, Event, HeadingLevel, Options, Parser, Tag, TagEnd};

fn esc(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 8);
    for c in s.chars() {
        if "\\#$*_`@<>[]~/=-+".contains(c) {
            o.push('\\');
        }
        o.push(c);
    }
    o
}

pub fn lit(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '\\' => o.push_str("\\\\"),
            '"' => o.push_str("\\\""),
            '\n' => o.push_str("\\n"),
            '\r' => {}
            '\t' => o.push_str("\\t"),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

fn indent_rest(s: &str) -> String {
    s.trim_end().lines().enumerate().map(|(i, l)| if i == 0 { l.to_string() } else { format!("  {l}") }).collect::<Vec<_>>().join("\n")
}

/// `titel:` aus dem YAML-Kopf (`---` ... `---`), sonst None.
pub fn titel(md: &str) -> Option<String> {
    let r = md.strip_prefix("---\n")?;
    let end = r.find("\n---")?;
    r[..end].lines().find_map(|l| l.strip_prefix("titel:")).map(|v| v.trim().trim_matches(|c| c == '"' || c == '\'').to_string()).filter(|v| !v.is_empty())
}

/// Beginnt der Inhalt nach dem Kopf mit einer `# `-Überschrift? Dann setzt der Kern keinen eigenen Titel davor.
pub fn beginnt_mit_h1(md: &str) -> bool {
    let rest = match md.strip_prefix("---\n").and_then(|r| r.find("\n---").map(|i| &r[i + 4..])) { Some(r) => r, None => md };
    rest.trim_start().starts_with("# ")
}

pub const UMBRUCH: &str = "<!-- seitenumbruch -->";

pub fn to_typst(md: &str) -> String { to_typst_marken(md, false, Path::new("")).0 }

/// Typst-Hilfe für Bilder: eine Reihe (1 Bild = Stufe, mehrere = gleich hoch, füllen die Breite), nie geteilt.
pub const BILD_HELFER: &str = r##"#set raw(theme: bytes(```xml
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>settings</key><array>
<dict><key>settings</key><dict><key>foreground</key><string>#000000</string><key>background</key><string>#FFFFFF</string></dict></dict>
<dict><key>scope</key><string>keyword, storage, keyword.control, storage.type</string><key>settings</key><dict><key>fontStyle</key><string>bold</string></dict></dict>
<dict><key>scope</key><string>string</string><key>settings</key><dict><key>foreground</key><string>#666666</string></dict></dict>
<dict><key>scope</key><string>comment</string><key>settings</key><dict><key>foreground</key><string>#999999</string><key>fontStyle</key><string>italic</string></dict></dict>
</array></dict></plist>
```.text))
#let heft-reihe(items) = block(breakable: false, width: 100%, layout(size => {
  let lueck = 8pt
  let r = items.map(i => if i.p == none { 4 / 3 } else { let m = measure(image(i.p)); m.width / m.height })
  let n = items.len()
  let h = if n == 1 { size.width * items.at(0).f / r.at(0) } else { (size.width - lueck * (n - 1)) / r.sum() }
  let h = calc.min(h, 22cm) * 0.9995
  let ws = r.map(x => x * h)
  align(center, grid(columns: ws, column-gutter: lueck, row-gutter: 4pt, align: center,
    ..items.zip(ws).map(((i, w)) => if i.p == none { box(width: w, height: h, fill: luma(235), stroke: 0.5pt + luma(190), align(center + horizon, text(size: 0.8em, fill: luma(110), i.n))) } else { image(i.p, width: w, height: h) }),
    ..items.zip(ws).map(((i, w)) => if i.c == "" { [] } else { text(size: 0.85em, fill: luma(110), i.c) })))
}))
#let heft-inline(i) = if i.p == none { box(fill: luma(235), inset: 2pt, text(size: 0.8em, i.n)) } else { box(image(i.p, width: i.f * 100%)) }
"##;

/// Lässt sich die Datei dekodieren? Ergebnis je Pfad+mtime gemerkt (der Dienst-Prozess lebt lange). svg wird nicht geprüft.
fn dekodierbar(p: &Path) -> bool {
    use std::{collections::HashMap, sync::Mutex, time::SystemTime};
    static CACHE: Mutex<Option<HashMap<(std::path::PathBuf, Option<SystemTime>), bool>>> = Mutex::new(None);
    if p.extension().and_then(|e| e.to_str()).map(|e| e.eq_ignore_ascii_case("svg")).unwrap_or(false) { return true; }
    let k = (p.to_path_buf(), std::fs::metadata(p).and_then(|m| m.modified()).ok());
    if let Some(&b) = CACHE.lock().unwrap().get_or_insert_with(HashMap::new).get(&k) { return b; }
    let ok = image::ImageReader::open(p).and_then(|r| r.with_guessed_format()).ok().map(|r| r.decode().is_ok()).unwrap_or(false);
    CACHE.lock().unwrap().get_or_insert_with(HashMap::new).insert(k, ok);
    ok
}

fn stufe(s: &str) -> f64 { match s.trim() { "klein" => 0.33, "halb" => 0.5, _ => 1.0 } }

/// Typst-Wörterbuch für ein Bild; Pfad nur, wenn die Datei im Ordner liegt und ein Bildformat hat, sonst Platzhalter.
fn bild_dict(dest: &str, alt: &str, ordner: &Path) -> String {
    let (cap, st) = match alt.rsplit_once('|') { Some((c, s)) => (c.trim(), stufe(s)), None => (alt.trim(), 1.0) };
    let rel = dest.trim().replace("%20", " ");
    let rel = rel.trim_start_matches('/');
    let ok_ext = Path::new(rel).extension().and_then(|e| e.to_str()).map(|e| matches!(e.to_lowercase().as_str(), "png" | "jpg" | "jpeg" | "gif" | "svg" | "webp")).unwrap_or(false);
    let da = !rel.contains("://") && ok_ext && ordner.join(rel).canonicalize().map(|p| p.starts_with(ordner) && p.is_file() && dekodierbar(&p)).unwrap_or(false);
    let mut name = Path::new(rel).file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_else(|| rel.to_string());
    if !da && !rel.contains("://") && ok_ext && ordner.join(rel).is_file() { name.push_str(" (beschädigt)"); }
    let p = if da { lit(rel) } else { "none".into() };
    format!("(p: {p}, n: {}, c: {}, f: {st})", lit(&name), lit(cap))
}

/// Obsidian-Callout `> [!typ]± Titel`: umrandeter Block mit fettem Titel (immer offen). Eingabe ist der schon gesetzte Typst-Text des Zitats.
fn callout(body: &str) -> Option<String> {
    let r = body.trim().strip_prefix("\\[!")?;
    let (typ, r) = r.split_once("\\]")?;
    if typ.is_empty() || !typ.chars().all(|c| c.is_alphabetic() || c == '-') { return None; }
    let r = r.strip_prefix("\\-").or_else(|| r.strip_prefix("\\+")).unwrap_or(r);
    let (titel, inhalt) = r.split_once(" \\\n").or_else(|| r.split_once('\n')).unwrap_or((r, ""));
    let titel = titel.trim();
    let titel = if titel.is_empty() { let mut c = typ.chars(); c.next().map(|f| f.to_uppercase().collect::<String>() + c.as_str()).unwrap_or_default() } else { titel.to_string() };
    let inhalt = inhalt.trim();
    let tail = if inhalt.is_empty() { String::new() } else { format!(" \\\n{inhalt}\n") };
    Some(format!("#block(width: 100%, stroke: 0.6pt + luma(110), inset: 8pt, radius: 3pt)[#strong[{titel}]{tail}]\n\n"))
}

/// Mit `marken`: vor jedem Block der obersten Ebene steht ein unsichtbares `<bN>`; Rückgabe sind die Byte-Bereiche der Blöcke.
pub fn to_typst_marken(md: &str, marken: bool, ordner: &Path) -> (String, Vec<(usize, usize)>) {
    let opts = Options::ENABLE_TABLES | Options::ENABLE_TASKLISTS | Options::ENABLE_STRIKETHROUGH | Options::ENABLE_YAML_STYLE_METADATA_BLOCKS;
    let mut st: Vec<String> = vec![String::new()];
    let mut lists: Vec<bool> = vec![]; // true = nummeriert
    let mut zitat = 0usize; // Tiefe verschachtelter Zitate
    let mut starts: Vec<Option<u64>> = vec![]; // je Liste: Nummer des ersten Punkts, wenn nicht 1
    let mut aufgaben: Vec<(usize, bool)> = vec![]; // je Liste: Startposition, nur Aufgaben?
    let mut items: Vec<Option<bool>> = vec![]; // Aufgabe: Some(erledigt)
    let mut aligns: Vec<Vec<Alignment>> = vec![];
    let mut cells: Vec<Vec<String>> = vec![];
    let mut head_len = 0usize;
    let mut in_head = false;
    let mut code: Option<String> = None;
    let mut lang = String::new();
    let mut after_call = false;
    let mut meta = false;
    let mut dests: Vec<String> = vec![];
    let mut blocks: Vec<(usize, usize)> = vec![];
    let mut depth = 0usize;
    let mut alts: Vec<String> = vec![];
    let mut imgs: Vec<String> = vec![]; // Bilder des laufenden Absatzes
    let mut andere = false; // Absatz hat auch anderen Inhalt als Bilder

    for (ev, rng) in TextMergeWithOffset::new(Parser::new_ext(md, opts).into_offset_iter()) {
        let mut call = false;
        let mut ende = false;
        if !meta && !matches!(ev, Event::Start(Tag::MetadataBlock(_))) {
            let mut neu = false;
            match &ev {
                Event::Start(_) => { neu = depth == 0; depth += 1; }
                Event::End(_) => { depth = depth.saturating_sub(1); ende = depth == 0; }
                Event::Rule => { neu = depth == 0; ende = neu; }
                _ => {}
            }
            if neu {
                if marken { st.last_mut().unwrap().push_str(&format!("#metadata(none) <b{}>\n", blocks.len())); }
                blocks.push((rng.start, rng.end));
            }
        }
        match &ev { Event::Start(Tag::BlockQuote(_)) => zitat += 1, Event::End(TagEnd::BlockQuote(_)) => zitat -= 1, _ => {} }
        match ev {
            Event::Start(Tag::MetadataBlock(_)) => meta = true,
            Event::End(TagEnd::MetadataBlock(_)) => meta = false,
            _ if meta => {}
            Event::Start(t) => match t {
                Tag::CodeBlock(k) => {
                    lang = match k { CodeBlockKind::Fenced(l) => l.split_whitespace().next().unwrap_or("").to_string(), _ => String::new() };
                    code = Some(String::new());
                }
                Tag::List(n) => {
                    let o = st.last_mut().unwrap();
                    if !o.is_empty() && !o.ends_with('\n') { o.push('\n'); }
                    // Unterliste einer Aufgabe: normaler Einzug, nicht der verkürzte der Aufgabenliste.
                    if matches!(items.last(), Some(Some(_))) { o.push_str("#set list(indent: liste-einzug)\n"); }
                    aufgaben.push((o.len(), true));
                    starts.push(n.filter(|&n| n != 1));
                    lists.push(n.is_some());
                }
                Tag::Paragraph => { imgs.clear(); andere = false; st.push(String::new()); }
                Tag::Image { dest_url, .. } => { dests.push(dest_url.to_string()); alts.push(String::new()); st.push(String::new()); }
                Tag::Link { dest_url, .. } => { andere = true; dests.push(dest_url.to_string()); st.push(String::new()); }
                Tag::Item => { items.push(None); st.push(String::new()); }
                Tag::Table(a) => { aligns.push(a); cells.push(vec![]); head_len = 0; }
                Tag::TableHead => in_head = true,
                _ => { andere = true; st.push(String::new()); }
            },
            Event::End(t) => match t {
                TagEnd::CodeBlock => {
                    let c = code.take().unwrap_or_default();
                    let l = if lang.is_empty() { String::new() } else { format!("lang: {}, ", lit(&lang)) };
                    let o = st.last_mut().unwrap();
                    o.push_str(&format!("#raw(block: true, {l}{})\n\n", lit(c.trim_end_matches('\n'))));
                }
                TagEnd::Table => {
                    let a = aligns.pop().unwrap();
                    let c = cells.pop().unwrap();
                    let al: Vec<&str> = a.iter().map(|x| match x { Alignment::Center => "center", Alignment::Right => "right", _ => "left" }).collect();
                    let mut o = format!("#table(columns: {}, align: ({},), table.header(", a.len(), al.join(", "));
                    for (i, x) in c.iter().enumerate() {
                        if i == head_len { o.push_str("), "); }
                        if i < head_len { o.push_str(&format!("strong[{x}], ")); } else { o.push_str(&format!("[{x}], ")); }
                    }
                    if c.len() <= head_len { o.push(')'); }
                    o.push_str(")\n\n");
                    st.last_mut().unwrap().push_str(&o);
                }
                TagEnd::TableHead => { in_head = false; head_len = cells.last().unwrap().len(); }
                TagEnd::List(_) => {
                    lists.pop();
                    starts.pop();
                    // Reine Aufgabenliste (oberste Ebene): Kästchen statt Punkt, Unterlisten behalten ihren Punkt.
                    if let Some((a, true)) = aufgaben.pop() { if lists.is_empty() {
                        let o = st.last_mut().unwrap();
                        o.insert_str(a, "#[#set list(marker: l => if l == 0 [] else [•], indent: aufgabe-einzug)\n");
                        o.push_str("]\n");
                    } }
                    if lists.is_empty() { st.last_mut().unwrap().push('\n'); }
                }
                TagEnd::Item => {
                    let body = st.pop().unwrap();
                    let kind = *lists.last().unwrap_or(&false);
                    let task = match items.pop().flatten() {
                        Some(d) => format!("#cb({d}) "),
                        None => { if let Some(l) = aufgaben.last_mut() { l.1 = false; } String::new() }
                    };
                    let line = format!("{} {task}{}\n", match (kind, starts.last_mut().and_then(Option::take)) { (true, Some(n)) => format!("{n}."), (true, None) => "+".into(), _ => "-".into() }, indent_rest(&body));
                    st.last_mut().unwrap().push_str(&line);
                }
                _ => {
                    let body = st.pop().unwrap();
                    let o = match t {
                        TagEnd::Paragraph if !andere && !imgs.is_empty() => format!("#heft-reihe(({},))\n\n", std::mem::take(&mut imgs).join(", ")),
                        TagEnd::Paragraph => if items.is_empty() { format!("{body}\n\n") } else { format!("{body}\n") },
                        TagEnd::Heading(l) => format!("{} {body}\n\n", "=".repeat(match l { HeadingLevel::H1 => 1, HeadingLevel::H2 => 2, _ => 3 })),
                        TagEnd::Strong => { call = true; format!("#strong[{body}]") }
                        TagEnd::Emphasis => { call = true; format!("#emph[{body}]") }
                        TagEnd::Strikethrough => { call = true; format!("#strike[{body}]") }
                        TagEnd::Link => { call = true; format!("#link({})[{body}]", lit(&dests.pop().unwrap())) }
                        TagEnd::Image => {
                            let d = bild_dict(&dests.pop().unwrap(), &alts.pop().unwrap_or_default(), ordner);
                            imgs.push(d.clone());
                            call = true;
                            format!("#heft-inline({d})")
                        }
                        TagEnd::BlockQuote(_) if callout(&body).is_some() => callout(&body).unwrap(),
                        TagEnd::BlockQuote(_) => format!("#block(inset: (left: 0.6cm), stroke: (left: 1.5pt + gray))[{}]\n\n", body.trim_end()),
                        TagEnd::TableCell => { cells.last_mut().unwrap().push(body.trim().to_string()); String::new() }
                        TagEnd::TableRow => String::new(),
                        // HTML-Block (`<details>` ...): Inhalt als Text zeigen statt verschlucken; reine Kommentare bleiben unsichtbar.
                        TagEnd::HtmlBlock if !body.contains("#pagebreak()") => {
                            let mut rest = body.clone();   // Kommentare raus, Text daneben ("<!-- x --> sichtbar") bleibt
                            while let Some(a) = rest.find("<!--") { let e = rest[a..].find("-->").map_or(rest.len(), |e| a + e + 3); rest.replace_range(a..e, ""); }
                            let zeilen: Vec<String> = rest.lines().map(str::trim_end).filter(|z| !z.trim().is_empty()).map(esc).collect();
                            if zeilen.is_empty() { String::new() } else { format!("{}\n\n", zeilen.join(" \\\n")) }
                        }
                        _ => body,
                    };
                    st.last_mut().unwrap().push_str(&o);
                }
            },
            Event::Text(s) if !alts.is_empty() => alts.last_mut().unwrap().push_str(&s),
            Event::Text(s) => {
                if !s.trim().is_empty() { andere = true; }
                if let Some(c) = code.as_mut() { c.push_str(&s); } else {
                    let mut e = esc(&crate::links::ersetze(&s));
                    if after_call && e.starts_with(['(', '[', '.']) { e.insert(0, '\\'); }
                    st.last_mut().unwrap().push_str(&e);
                }
            }
            Event::Code(s) => { andere = true; call = true; st.last_mut().unwrap().push_str(&format!("#raw({})", lit(&s))); }
            Event::Html(h) if h.trim() == UMBRUCH => st.last_mut().unwrap().push_str("#pagebreak()\n\n"),
            // `List<String>`, `a <b> c`: als Text zeigen statt verschlucken; Kommentare bleiben unsichtbar, <br> bricht um.
            Event::Html(h) => { andere = true; st.last_mut().unwrap().push_str(&h); }   // roh sammeln, TagEnd::HtmlBlock entscheidet
            Event::InlineHtml(h) if h.starts_with("<!--") => {}
            Event::InlineHtml(h) if matches!(h.to_ascii_lowercase().replace(' ', "").as_str(), "<br>" | "<br/>") => st.last_mut().unwrap().push_str(" \\\n"),
            Event::InlineHtml(h) => { andere = true; st.last_mut().unwrap().push_str(&esc(&h)); }
            // Im Zitat bleibt jede Zeile eine Zeile, wie im Editor (⇧Return).
            Event::SoftBreak => st.last_mut().unwrap().push_str(if zitat > 0 { " \\\n" } else { "\n" }),
            Event::HardBreak => st.last_mut().unwrap().push_str(" \\\n"),
            Event::Rule => st.last_mut().unwrap().push_str("#line(length: 100%)\n\n"),
            Event::TaskListMarker(d) => { if let Some(i) = items.last_mut() { *i = Some(d); } }
            _ => {}
        }
        if marken && ende { st.last_mut().unwrap().push_str(&format!("#metadata(none) <e{}>\n", blocks.len() - 1)); }
        after_call = call;
    }
    let _ = in_head;
    if marken { st[0].push_str(&format!("#metadata(none) <b{}>\n", blocks.len())); }
    (st.pop().unwrap(), blocks)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn spitze_klammern_bleiben_sichtbar() {
        let t = to_typst("Typ List<String> und <b>x</b>, Zeile<br>zwei <!-- weg -->\n");
        let b = to_typst("Vorher\n\n<details>\nWichtig\n</details>\n\n<!--\nweg\n-->\n\n<!-- seitenumbruch -->\n");
        let a = to_typst("- [ ] offen\n- [x] fertig\n  - unter\n\nText\n\n- normal\n");
        assert!(a.matches("marker: l =>").count() == 1 && a.contains("- normal"), "{a}");
        assert!(to_typst("3. drei\n4. vier\n").starts_with("3. drei\n+ vier"));
        assert!(to_typst("3. drei\n   - unter\n4. vier\n").starts_with("3. drei"));
        let c = to_typst("<!-- kommentar --> sichtbar\n");
        assert!(c.contains("sichtbar") && !c.contains("kommentar"), "{c}");
        assert!(b.contains("\\<details\\> \\\nWichtig") && !b.contains("weg") && b.contains("#pagebreak()"), "{b}");
        assert!(t.contains("List\\<String\\>") && t.contains("\\<b\\>") && t.contains(" \\\n") && !t.contains("weg"), "{t}");
    }

    #[test]
    fn verweise_im_pdf_ohne_klammern() {
        let t = to_typst("Siehe [[Seite|Anzeige]] und [[Ordner/Z]].\n");
        assert!(t.contains("Anzeige") && t.contains("Ordner\\/Z") && !t.contains("Seite") && !t.contains("\\["), "{t}");
    }

    #[test]
    fn callout_toggle_code() {
        let t = to_typst("> [!hinweis] Merke\n> Inhalt hier\n\n> [!info]- Zu\n> x\n\n> [!tip]+\n> y\n\n> normal\n\n```python\ndef f(): return 1  # k\n```\n");
        assert!(t.contains("#strong[Merke]") && t.contains("Inhalt hier") && t.contains("#strong[Zu]") && t.contains("#strong[Tip]"), "{t}");
        let z = to_typst("> eins\n> zwei\n\n> [!hinweis] T\n> a\n> b\n");
        assert!(z.contains("eins \\\nzwei") && z.contains("#strong[T] \\\na \\\nb"), "{z}");
        assert!(!t.contains("hinweis") && t.contains("left: 1.5pt") && t.contains("lang: \"python\""), "{t}");
    }

    #[test]
    fn umbruch_und_titel() {
        assert!(to_typst("a\n\n<!-- seitenumbruch -->\n\nb\n").contains("#pagebreak()"));
        assert_eq!(titel("---\ntitel: \"Mein Text\"\nabgabe: 2026-01-09\n---\nx").as_deref(), Some("Mein Text"));
        assert_eq!(titel("# x"), None);
        assert!(beginnt_mit_h1("---\ntitel: x\n---\n\n# Kopf\nText"));
        assert!(beginnt_mit_h1("# Kopf"));
        assert!(!beginnt_mit_h1("---\ntitel: x\n---\nText\n# spaeter"));
        assert!(!beginnt_mit_h1("## Zwei"));
    }
}
