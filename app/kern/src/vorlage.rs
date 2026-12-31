use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

#[derive(Deserialize, Serialize)]
pub struct Seite { pub rand_oben: String, pub rand_rechts: String, pub rand_unten: String, pub rand_links: String, pub kopf_abstand: String, pub fuss_abstand: String }
#[derive(Deserialize, Serialize)]
pub struct Text { pub schrift: String, pub groesse: String, pub sprache: String, pub region: String, pub silbentrennung: bool, pub blocksatz: bool, pub zeilenabstand: f64, pub zeilenhoehe_schrift: f64, pub oberkante_schrift: f64, pub absatzabstand: String, pub erstzeileneinzug: String }
#[derive(Deserialize, Serialize)]
pub struct Titel { pub groesse: String, pub fett: bool, pub zentriert: bool }
#[derive(Deserialize, Serialize)]
pub struct Ueberschrift { pub groessen: Vec<String>, pub kursiv_ab: usize }
#[derive(Deserialize, Serialize)]
pub struct Liste { pub einzug: String, pub haengend: String }
#[derive(Deserialize, Serialize)]
pub struct Kopf { pub text: String, pub tab_rechts: String }
#[derive(Deserialize, Serialize)]
pub struct Fuss { pub seitenzahl: String }
#[derive(Deserialize, Serialize)]
pub struct Code { pub schrift: String, pub groesse: String }
#[derive(Deserialize, Serialize)]
pub struct Tabelle { pub zeilenabstand: f64 }
#[derive(Deserialize, Serialize)]
pub struct Vorlage { pub seite: Seite, pub text: Text, pub titel: Titel, pub ueberschrift: Ueberschrift, pub liste: Liste, pub kopf: Kopf, pub fuss: Fuss, pub code: Code, pub tabelle: Tabelle }

const STANDARD: &str = include_str!("../standard.toml");

pub fn standard() -> Vorlage { toml::from_str(STANDARD).expect("eingebaute Vorlage") }

/// Sucht `formatvorlage.toml` vom Ordner `start` aufwärts bis einschließlich `wurzel`.
/// Liegt `start` nicht unter `wurzel`, wird nur `start` selbst geprüft.
pub fn finde(start: &Path, wurzel: &Path) -> Option<PathBuf> {
    let unter = start.starts_with(wurzel);
    for d in start.ancestors() {
        let f = d.join("formatvorlage.toml");
        if f.is_file() { return Some(f); }
        if !unter || d == wurzel { break; }
    }
    None
}

pub fn wurzel() -> PathBuf {
    std::env::var_os("HEFT_ROOT").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join("Heft"))
}

/// Was in der Datei fehlt, kommt aus der Standardvorlage.
fn lies(t: &str) -> Result<Vorlage, toml::de::Error> {
    fn lege(auf: &mut toml::Table, neu: toml::Table) {
        for (k, n) in neu {
            match (auf.get_mut(&k), n) { (Some(toml::Value::Table(a)), toml::Value::Table(n)) => lege(a, n), (_, n) => { auf.insert(k, n); } }
        }
    }
    let mut a: toml::Table = toml::from_str(STANDARD)?;
    lege(&mut a, toml::from_str(t)?);
    let mut v: Vorlage = toml::Value::Table(a).try_into()?;
    let n = v.ueberschrift.groessen.len();
    v.ueberschrift.groessen.extend(standard().ueberschrift.groessen.into_iter().skip(n));
    Ok(v)
}

/// TOML meldet mehrzeilig mit Quelltext und Pfeil; in Hefts einer Zeile zählen Ordner, Zeile und Grund.
fn kurz(f: &Path, fehler: &str) -> String {
    let ordner = f.parent().and_then(Path::file_name).unwrap_or_default().to_string_lossy();
    let zeile = fehler.lines().next().and_then(|z| z.split_once("at line ")).and_then(|(_, r)| r.split(',').next()).map(|n| if crate::englisch() { format!(", line {n}") } else { format!(", Zeile {n}") }).unwrap_or_default();
    let grund = fehler.lines().rev().find(|z| !z.trim().is_empty()).unwrap_or_default();
    if crate::englisch() { format!("Format template in “{ordner}”{zeile}: {grund}") } else { format!("Formatvorlage in „{ordner}“{zeile}: {grund}") }
}

pub fn lade(md_ordner: &Path) -> Result<Vorlage, String> {
    match finde(md_ordner, &wurzel()) {
        Some(f) => {
            let t = std::fs::read_to_string(&f).map_err(|e| format!("{}: {e}", f.display()))?;
            lies(&t).map_err(|e| kurz(&f, &e.to_string()))
        }
        None => Ok(standard()),
    }
}

pub fn regeln(v: &Vorlage) -> String {
    let (s, t) = (&v.seite, &v.text);
    // Nur Zahl + Einheit landet im Typst-Code; alles andere (Tippfehler im Panel) fällt auf "leerzeile" zurück.
    let a = t.absatzabstand.trim().replace(',', ".");
    let gueltig = ["pt", "cm", "mm", "em"].iter().any(|e| a.strip_suffix(e).is_some_and(|z| z.trim().parse::<f64>().is_ok_and(|x| x >= 0.0)));
    let spacing = if gueltig { a } else { "2 * pitch - cap".to_string() };
    let tit_w = if v.titel.fett { "bold" } else { "regular" };
    let tit_a = if v.titel.zentriert { "center" } else { "left" };
    let fuss = if v.fuss.seitenzahl == "rechts" { "right" } else { "center" };
    let h_it = v.ueberschrift.kursiv_ab;
    format!(
r#"#let size = {sz}
#let pitch = {za} * {zh} * size
#let cap = {ok} * size
#let tpitch = {tza} * {zh} * size
#set page(paper: "a4",
  margin: (top: {mo}, right: {mr}, bottom: {mu}, left: {ml}),
  header-ascent: {mo} - {ka} - {zh} * size,
  footer-descent: {mu} - {fa} - {zh} * size,
  header: context block(width: calc.min(({kt}).to-absolute(), (21cm - {ml} - 1cm).to-absolute()), align(right, {kopf})),
  footer: context align({fuss}, counter(page).display("1")))
#set text(font: ({font}, "Carlito", "Helvetica Neue", "Arial"), size: size, lang: "{lang}", region: "{reg}", hyphenate: {hy})
#set par(leading: pitch - cap, spacing: {spacing}, justify: {just}, first-line-indent: {ein})
#set list(marker: [•], indent: {li} - {lh}, body-indent: {lh})
#set enum(indent: {li} - {lh}, body-indent: {lh})
#let aufgabe-einzug = {li} - {lh} - {lh}
#let liste-einzug = {li} - {lh}
#show heading: set block(above: 2 * pitch - cap, below: pitch - cap)
#show heading.where(level: 1): set text(size: {tg}, weight: "{tw}")
#show heading.where(level: 1): set align({ta})
#show heading.where(level: 2): set text(size: {h2}, weight: "bold")
#show heading.where(level: 3): set text(size: {h3}, weight: "bold", style: "{h3s}")
#show raw: set text(font: "{cf}", size: {cs})
#show raw.where(block: true): set par(justify: false, leading: 0.65em)
#show raw.where(block: true): it => block(width: 100%, fill: luma(245), inset: 8pt, radius: 3pt, it)
#show table: set par(justify: false, leading: tpitch - cap)
#set table(inset: 5pt, stroke: 0.5pt)
#show link: underline
#let cb(done) = box(width: 0.75em, height: 0.75em, stroke: 0.6pt, baseline: 0.1em, align(center + horizon, if done {{ text(size: 0.65em)[#sym.checkmark] }}))
"#,
        sz = t.groesse, za = t.zeilenabstand, zh = t.zeilenhoehe_schrift, ok = t.oberkante_schrift, tza = v.tabelle.zeilenabstand,
        mo = s.rand_oben, mr = s.rand_rechts, mu = s.rand_unten, ml = s.rand_links, ka = s.kopf_abstand, fa = s.fuss_abstand,
        kt = v.kopf.tab_rechts, kopf = crate::md::lit(&v.kopf.text), fuss = fuss, font = crate::md::lit(&t.schrift), lang = t.sprache, reg = t.region,
        hy = t.silbentrennung, just = t.blocksatz, ein = t.erstzeileneinzug, li = v.liste.einzug, lh = v.liste.haengend,
        tg = v.titel.groesse, tw = tit_w, ta = tit_a,
        h2 = v.ueberschrift.groessen[0], h3 = v.ueberschrift.groessen[1], h3s = if h_it <= 3 { "italic" } else { "normal" },
        cf = v.code.schrift, cs = v.code.groesse,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(n: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("heft-test-{}-{n}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn sucht_aufwaerts_bis_zur_wurzel() {
        let w = tmp("sucht");
        let tief = w.join("a/b");
        std::fs::create_dir_all(&tief).unwrap();
        assert_eq!(finde(&tief, &w), None);
        std::fs::write(w.join("a/formatvorlage.toml"), "").unwrap();
        assert_eq!(finde(&tief, &w), Some(w.join("a/formatvorlage.toml")));
        std::fs::write(tief.join("formatvorlage.toml"), "").unwrap();
        assert_eq!(finde(&tief, &w), Some(tief.join("formatvorlage.toml")));
    }

    #[test]
    fn sucht_nicht_ueber_die_wurzel_hinaus() {
        let aussen = tmp("aussen");
        std::fs::write(aussen.join("formatvorlage.toml"), "").unwrap();
        let w = aussen.join("heft");
        std::fs::create_dir_all(w.join("x")).unwrap();
        assert_eq!(finde(&w.join("x"), &w), None);
        assert_eq!(finde(&aussen, &w), Some(aussen.join("formatvorlage.toml")));
    }

    #[test]
    fn standard_ist_gueltig() {
        assert_eq!(standard().text.groesse, "12pt");
    }

    #[test]
    fn unvollstaendige_vorlage_wird_ergaenzt() {
        assert_eq!(lies("").unwrap().seite.rand_links, "2.5cm");
        let v = lies("seite.rand_oben = \"3cm\"\n[ueberschrift]\ngroessen = [\"20pt\"]\n[tabelle]\nzeilenabstand = 2\n").unwrap();
        assert_eq!((v.seite.rand_oben.as_str(), v.seite.rand_unten.as_str(), v.tabelle.zeilenabstand), ("3cm", "2.5cm", 2.0));
        assert_eq!(v.ueberschrift.groessen, ["20pt", "12pt"]);
        assert!(lies("[seite\n").is_err() && lies("[seite]\nrand_oben = 3\n").is_err());
    }

    #[test]
    fn fehlende_schrift_hat_ersatz() {
        // Ohne Word fehlt Calibri; ohne Ersatzliste setzt Typst den Text in Apple Symbols.
        assert!(regeln(&standard()).contains(r#"font: ("Calibri", "Carlito", "Helvetica Neue", "Arial")"#));
    }

    #[test]
    fn fehlerhafte_vorlage_meldet_ordner_und_zeile_in_einer_zeile() {
        let f = Path::new("/a/POS/vorlage.toml");
        let e = lies("[text]\ngroesse = = 3\n").err().map(|e| kurz(f, &e.to_string())).unwrap_or_default();
        assert!(e.starts_with("Formatvorlage in „POS“, Zeile 2: ") && !e.contains('\n') && e.len() > 40, "{e}");
        assert_eq!(kurz(f, "kaputt"), "Formatvorlage in „POS“: kaputt");
    }

    #[test]
    fn ungueltiger_absatzabstand_faellt_zurueck() {
        let mut v = standard();
        for (ein, erw) in [("6pt", "6pt"), ("0,5 cm", "0.5 cm"), (") #panic()", "2 * pitch - cap"), ("abc", "2 * pitch - cap")] {
            v.text.absatzabstand = ein.into();
            assert!(regeln(&v).contains(erw), "{ein}");
        }
    }
}
