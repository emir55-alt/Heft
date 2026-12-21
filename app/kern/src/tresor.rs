// Nur-Lesen-Abfragen auf den Tresor für die CLI (JSON Lines) und den Graphen der App.
use crate::links::{falte, links, loese};
use crate::md;
use pulldown_cmark::{Event, Options, Parser, Tag, TagEnd};
use serde_json::{json, Value};
use std::path::{Path, PathBuf};

pub struct Seite { pub pfad: String, pub text: String, pub geaendert: std::time::SystemTime }

/// Wie die App: `PDF/`, `bilder/` und Punktdateien bleiben draußen.
pub fn lade(wurzel: &Path) -> Vec<Seite> {
    fn lauf(w: &Path, d: &Path, o: &mut Vec<Seite>) {
        let Ok(rd) = std::fs::read_dir(d) else { return };
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            let p = e.path();
            if n.starts_with('.') { continue }
            if p.is_dir() { if !["node_modules", "bin", "obj", "dist", "build", "target", "__pycache__", "venv"].contains(&n.as_str()) { lauf(w, &p, o) } }
            else if p.extension().is_some_and(|x| x.eq_ignore_ascii_case("md")) {
                let Ok(text) = std::fs::read_to_string(&p) else { continue };
                let rel = p.strip_prefix(w).unwrap_or(&p).to_string_lossy().to_string();
                let geaendert = e.metadata().and_then(|m| m.modified()).unwrap_or(std::time::UNIX_EPOCH);
                o.push(Seite { pfad: rel, text, geaendert });
            }
        }
    }
    let mut o = vec![];
    lauf(wurzel, wurzel, &mut o);
    o.sort_by(|a, b| a.pfad.cmp(&b.pfad));
    o
}

fn ohne_endung(p: &str) -> String { p.strip_suffix(".md").unwrap_or(p).to_string() }
fn ordner(p: &str) -> String { p.rsplit_once('/').map(|x| x.0.to_string()).unwrap_or_default() }
fn namen(s: &[Seite]) -> Vec<String> { s.iter().map(|x| ohne_endung(&x.pfad)).collect() }

pub fn titel(s: &Seite) -> String {
    md::titel(&s.text).or_else(|| s.text.lines().find_map(|l| l.strip_prefix("# ").map(|t| t.trim().to_string()))).unwrap_or_else(|| ohne_endung(s.pfad.rsplit('/').next().unwrap()))
}

fn kopffeld(text: &str, k: &str) -> Option<String> {
    let r = text.strip_prefix("---\n")?;
    let e = r.find("\n---")?;
    r[..e].lines().find_map(|l| l.strip_prefix(k)?.strip_prefix(':')).map(|v| v.trim().trim_matches(['"', '\'']).to_string()).filter(|v| !v.is_empty())
}

/// UTC-ISO ohne Zusatzpaket (Tageszählung nach Howard Hinnant).
fn iso(t: std::time::SystemTime) -> String {
    let s = t.duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) as i64;
    let (z, r) = (s.div_euclid(86400) + 719468, s.rem_euclid(86400));
    let (era, doe) = (z.div_euclid(146097), z.rem_euclid(146097));
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let (d, m) = (doy - (153 * mp + 2) / 5 + 1, if mp < 10 { mp + 3 } else { mp - 9 });
    format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}Z", yoe + era * 400 + (m <= 2) as i64, m, d, r / 3600, r % 3600 / 60, r % 60)
}

pub fn liste(s: &[Seite], teil: Option<&str>) -> Vec<Value> {
    let t = teil.map(|t| t.trim_matches('/').to_string());
    s.iter().filter(|x| t.as_ref().is_none_or(|t| ordner(&x.pfad) == *t || ordner(&x.pfad).starts_with(&format!("{t}/")))).map(|x| {
        let mut j = json!({"pfad": x.pfad, "titel": titel(x), "ordner": ordner(&x.pfad), "geaendert": iso(x.geaendert), "woerter": x.text.split_whitespace().count()});
        for k in ["abgabe", "vorlage"] { if let Some(v) = kopffeld(&x.text, k) { j[k] = v.into(); } }
        j
    }).collect()
}

pub fn suche(s: &[Seite], text: &str, max: usize) -> Vec<Value> {
    let q = falte(text);
    let mut o = vec![];
    if q.is_empty() { return o }
    'a: for x in s {
        for (i, l) in x.text.lines().enumerate() {
            if falte(l).contains(&q) {
                o.push(json!({"pfad": x.pfad, "zeile": i + 1, "ausschnitt": l.trim().chars().take(160).collect::<String>()}));
                if o.len() >= max { break 'a }
            }
        }
    }
    o
}

/// `seite`: Pfad oder Name wie in einem Verweis.
pub fn finde(s: &[Seite], seite: &str) -> Option<usize> { loese(seite, "", &namen(s)) }

pub fn verweise(s: &[Seite], idx: usize) -> Vec<Value> {
    let n = namen(s);
    let ix = crate::links::Index::neu(&n);
    let mut o = vec![];
    for l in links(&s[idx].text) {
        let ziel = ix.loese(&l.ziel, &n[idx], &n);
        o.push(json!({"richtung": "aus", "ziel": l.ziel, "pfad": ziel.map(|i| s[i].pfad.clone()), "zeile": l.zeile}));
    }
    for (i, x) in s.iter().enumerate().filter(|(i, _)| *i != idx) {
        for l in links(&x.text) {
            if ix.loese(&l.ziel, &n[i], &n) == Some(idx) { o.push(json!({"richtung": "ein", "pfad": x.pfad, "zeile": l.zeile})); }
        }
    }
    o
}

pub fn graph(s: &[Seite]) -> Value {
    let n = namen(s);
    let ix = crate::links::Index::neu(&n);
    let (mut kanten, mut gesehen, mut g) = (vec![], std::collections::HashSet::new(), vec![0usize; s.len()]);
    for (i, x) in s.iter().enumerate() {
        for l in links(&x.text) {
            if let Some(j) = ix.loese(&l.ziel, &n[i], &n).filter(|&j| j != i) { if gesehen.insert((i, j)) { kanten.push((i, j)); g[i] += 1; g[j] += 1; } }
        }
    }
    let grad = |i: usize| g[i];
    json!({
        "knoten": s.iter().enumerate().map(|(i, x)| json!({"id": x.pfad, "titel": titel(x), "ordner": ordner(&x.pfad), "grad": grad(i)})).collect::<Vec<_>>(),
        "kanten": kanten.iter().map(|k| json!({"von": s[k.0].pfad, "nach": s[k.1].pfad})).collect::<Vec<_>>(),
    })
}

pub fn gliederung(s: &Seite) -> Vec<Value> {
    let mut o = vec![];
    let mut cur: Option<(usize, usize, String)> = None;
    let o_ = Options::ENABLE_YAML_STYLE_METADATA_BLOCKS;
    for (e, r) in Parser::new_ext(&s.text, o_).into_offset_iter() {
        match e {
            Event::Start(Tag::Heading { level, .. }) => cur = Some((level as usize, s.text[..r.start].matches('\n').count() + 1, String::new())),
            Event::Text(t) | Event::Code(t) => if let Some(c) = cur.as_mut() { c.2.push_str(&t) },
            Event::End(TagEnd::Heading(_)) => if let Some((e, z, t)) = cur.take() { o.push(json!({"ebene": e, "zeile": z, "text": t})) },
            _ => {}
        }
    }
    o
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tresor() -> PathBuf {
        let d = std::env::temp_dir().join(format!("heft-test-tresor-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        for (p, t) in [
            ("Deutsch/Gedicht.md", "---\ntitel: Das Gedicht\nabgabe: 2026-01-09\n---\n# Kopf\nSiehe [[Mathe/Formeln]] und [[Nix]].\n\n```\n[[Code]]\n```\n"),
            ("Mathe/Formeln.md", "# Formeln\n## Unter\nZurück zu [[gedicht|Gedichte]]. Äpfel\n"),
            ("Mathe/Gedicht.md", "Waise\n"),
            ("Waise.md", "nichts\n"),
            ("node_modules/x.md", "[[Gedicht]]"),
        ] {
            let f = d.join(p);
            std::fs::create_dir_all(f.parent().unwrap()).unwrap();
            std::fs::write(f, t).unwrap();
        }
        d
    }

    #[test]
    fn liste_suche_verweise_graph() {
        let s = lade(&tresor());
        assert_eq!(s.len(), 4); // node_modules/ bleibt draußen
        let l = liste(&s, Some("Deutsch"));
        assert_eq!((l.len(), l[0]["titel"].as_str(), l[0]["abgabe"].as_str()), (1, Some("Das Gedicht"), Some("2026-01-09")));
        assert!(l[0]["geaendert"].as_str().unwrap().ends_with('Z'));
        assert_eq!(suche(&s, "APFEL", 10).len(), 1);
        assert_eq!(suche(&s, "wort", 1).len(), 0);
        let g = finde(&s, "Mathe/Formeln").unwrap();
        let v = verweise(&s, g);
        // Mathe/Formeln -> [[gedicht]] löst im eigenen Ordner auf; eingehend kommt vom Deutsch/Gedicht
        assert_eq!(v.iter().filter(|x| x["richtung"] == "aus" && x["pfad"] == "Mathe/Gedicht.md").count(), 1);
        assert_eq!(v.iter().filter(|x| x["richtung"] == "ein" && x["pfad"] == "Deutsch/Gedicht.md").count(), 1);
        let gr = graph(&s);
        assert_eq!(gr["knoten"].as_array().unwrap().len(), 4);
        assert_eq!(gr["kanten"].as_array().unwrap().len(), 2);
        let grad = |id: &str| gr["knoten"].as_array().unwrap().iter().find(|k| k["id"] == id).unwrap()["grad"].as_u64().unwrap();
        assert_eq!((grad("Waise.md"), grad("Mathe/Formeln.md")), (0, 2));
        let gl = gliederung(&s[0]);
        assert_eq!((gl.len(), gl[0]["zeile"].as_u64(), gl[0]["ebene"].as_u64()), (1, Some(5), Some(1)));
    }

    #[test]
    fn iso_datum() { assert_eq!(iso(std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_700_000_000)), "2023-11-14T22:13:20Z"); }
}
