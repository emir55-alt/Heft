// Heft-Kern: ein Aufruf pro Auftrag, Antwort ist genau ein JSON-Objekt auf stdout.
// shortcut: Jeder Aufruf lädt Schriften und Welt neu (kalt ca. 150 ms, warm im Dauerprozess ca. 3 ms).
// Die App entprellt deshalb 300 ms. Upgrade: ein Dauerprozess, der die World behält und Aufträge über stdin liest.
mod docx;
mod links;
mod md;
mod tresor;
mod vorlage;
mod web;

use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use typst::diag::{FileError, FileResult};
use typst::foundations::{Bytes, Datetime};
use typst::syntax::{FileId, RootedPath, Source, VirtualPath, VirtualRoot};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};
use typst_kit::fonts::{self, FontStore};
use typst_layout::PagedDocument;

struct HeftWorld { library: LazyHash<Library>, fonts: &'static FontStore, main: FileId, source: Mutex<Source>, root: PathBuf }

impl HeftWorld {
    fn new(root: &Path, text: String) -> Self {
        static FONTS: std::sync::OnceLock<FontStore> = std::sync::OnceLock::new();
        let fs = FONTS.get_or_init(|| {
            let mut fs = FontStore::new();
            fs.extend(fonts::system());
            fs.extend(fonts::scan(Path::new("/Applications/Microsoft Word.app/Contents/Resources/DFonts")));
            fs
        });
        let main = FileId::new(RootedPath::new(VirtualRoot::Project, VirtualPath::new("/main.typ").unwrap()));
        // Die Quelle des letzten Laufs ändern statt neu lesen: Unverändertes behält seine Spans, Typst setzt nur den Rest neu,
        // und die Prüfsumme einer unveränderten Seite bleibt gleich (siehe `seiten`)
        thread_local! { static QUELLE: std::cell::RefCell<Option<Source>> = const { std::cell::RefCell::new(None) } }
        let source = match QUELLE.take() { Some(mut s) => { s.replace(&text); s } None => Source::new(main, text) };
        QUELLE.set(Some(source.clone()));
        Self { library: LazyHash::new(Library::default()), fonts: fs, main, source: Mutex::new(source), root: root.to_path_buf() }
    }
}

impl World for HeftWorld {
    fn library(&self) -> &LazyHash<Library> { &self.library }
    fn book(&self) -> &LazyHash<FontBook> { self.fonts.book() }
    fn main(&self) -> FileId { self.main }
    fn source(&self, id: FileId) -> FileResult<Source> {
        if id == self.main { Ok(self.source.lock().unwrap().clone()) } else { Err(FileError::NotFound(id.get().vpath().get_with_slash().into())) }
    }
    fn file(&self, id: FileId) -> FileResult<Bytes> {
        let p = id.get().vpath().realize(&self.root).map_err(|_| FileError::AccessDenied)?;
        std::fs::read(&p).map(Bytes::new).map_err(|e| FileError::from_io(e, &p))
    }
    fn font(&self, i: usize) -> Option<Font> { self.fonts.font(i) }
    fn today(&self, _: Option<typst::foundations::Duration>) -> Option<Datetime> { None }
}

struct Fehler(&'static str, String);

// Sprache der Meldungen: im Dienst je Auftrag (`en`), sonst aus $HEFT_EN. Nur Fehlerwege und die Website lesen sie.
thread_local! { static ENGLISCH: std::cell::Cell<bool> = const { std::cell::Cell::new(false) } }
fn englisch() -> bool { ENGLISCH.with(|e| e.get()) }

/// `text_aus`: Inhalt kommt aus dieser Datei (noch ungesicherter Editorstand), Ordner und Vorlage gelten für `md_pfad`.
fn setze(md_pfad: &Path, text_aus: Option<&Path>, marken: bool) -> Result<(PagedDocument, vorlage::Vorlage, Vec<(usize, usize)>), Fehler> {
    let quelle = text_aus.unwrap_or(md_pfad);
    let text = std::fs::read_to_string(quelle).map_err(|e| Fehler("io", if englisch() { format!("{} cannot be read: {e}", quelle.display()) } else { format!("{} lässt sich nicht lesen: {e}", quelle.display()) }))?;
    let ordner = md_pfad.parent().and_then(|o| o.canonicalize().ok()).unwrap_or_default();
    let v = vorlage::lade(&ordner).map_err(|e| Fehler("vorlage", e))?;
    let titel = md::titel(&text).unwrap_or_else(|| md_pfad.file_stem().map(|n| n.to_string_lossy().to_string()).unwrap_or_default());
    let (body, bloecke) = md::to_typst_marken(&text, marken, &ordner);
    let kopf = if md::beginnt_mit_h1(&text) { String::new() } else { format!("#heading(level: 1)[#{}]\n\n", md::lit(&titel)) };
    let src = format!("{}\n{}\n{}\n{}{}", vorlage::regeln(&v), md::BILD_HELFER, md::MATHE_HELFER, kopf, body);
    let w = HeftWorld::new(&ordner, src);
    // Sonst wächst Typsts Zwischenspeicher im Dauerprozess mit jeder Vorschau
    typst::comemo::evict(1);
    match typst::compile::<PagedDocument>(&w).output {
        Ok(d) => Ok((d, v, bloecke)),
        // Sicherheitsnetz: scheitert die Seite mit Formeln, setzen wir sie noch einmal mit allen Formeln als Code
        Err(_) if text.contains('$') && md::MATHE_AN.with(|m| m.get()) => {
            md::MATHE_AN.with(|m| m.set(false));
            let r = setze(md_pfad, text_aus, marken);
            md::MATHE_AN.with(|m| m.set(true));
            r
        }
        Err(e) => Err(Fehler("setzen", e.iter().map(|x| x.message.to_string()).collect::<Vec<_>>().join("; "))),
    }
}

fn io(e: std::io::Error) -> Fehler { Fehler("io", e.to_string()) }

/// Schreibt in eine Temp-Datei im Zielordner und benennt erst dann um.
fn schreibe_atomar(ziel: &Path, bytes: &[u8]) -> Result<(), Fehler> {
    let tmp = ziel.with_extension("pdf.tmp");
    std::fs::write(&tmp, bytes).map_err(io)?;
    if std::fs::read(&tmp).map_err(io)? != bytes { let _ = std::fs::remove_file(&tmp); return Err(Fehler("verify", if englisch() { "The written file differs from the original." } else { "Die geschriebene Datei weicht ab." }.into())); }
    std::fs::rename(&tmp, ziel).map_err(|e| { let _ = std::fs::remove_file(&tmp); io(e) })
}

fn pdf_bytes(d: &PagedDocument) -> Result<Vec<u8>, Fehler> {
    typst_pdf::pdf(d, &typst_pdf::PdfOptions::default()).map_err(|e| Fehler("pdf", format!("{e:?}")))
}

/// `kennung`: Prüfsumme je Seite. Gleiche Kennung = gleiches Bild, die App behält es dann.
fn seiten(md: &Path, ordner: &Path, text_aus: Option<&Path>) -> Result<Value, Fehler> {
    let (d, v, bloecke) = setze(md, text_aus, true)?;
    use image::{codecs::png::{CompressionType, FilterType, PngEncoder}, ImageEncoder};
    std::fs::create_dir_all(ordner).map_err(io)?;
    let pfade: Vec<PathBuf> = (1..=d.pages().len()).map(|i| ordner.join(format!("seite-{i:03}.png"))).collect();
    for e in std::fs::read_dir(ordner).map_err(io)?.flatten() {
        let n = e.file_name().to_string_lossy().to_string();
        if n.starts_with("seite-") && n.ends_with(".png") && !pfade.contains(&e.path()) { let _ = std::fs::remove_file(e.path()); }
    }
    // Beim Tippen ändert sich meist nur eine Seite: die übrigen Bilder des letzten Laufs liegen noch da
    thread_local! { static GEMALT: std::cell::RefCell<Option<(PathBuf, Vec<u128>)>> = const { std::cell::RefCell::new(None) } }
    let summen: Vec<u128> = d.pages().iter().map(typst::utils::hash128).collect();
    let alt = GEMALT.take().filter(|(o, _)| o == ordner).map(|(_, s)| s).unwrap_or_default();
    let offen: Vec<usize> = (0..pfade.len()).filter(|&i| alt.get(i) != Some(&summen[i]) || !pfade[i].exists()).collect();
    let male = |i: usize| -> Result<(), Fehler> {
        let bild = typst_render::render(&d.pages()[i], &typst_render::RenderOptions { pixel_per_pt: 1.5f64.into(), ..Default::default() });
        let (b, h) = (bild.width(), bild.height());
        let mut png = vec![];
        // Schnell gepackt: das Packen war zwei Drittel der ganzen Vorschau
        PngEncoder::new_with_quality(&mut png, CompressionType::Fast, FilterType::Adaptive)
            .write_image(&bild.take_demultiplied(), b, h, image::ExtendedColorType::Rgba8).map_err(|e| Fehler("png", e.to_string()))?;
        std::fs::write(&pfade[i], png).map_err(io)
    };
    // Vier Kerne: so viele schnelle hat schon der M1, der Rest bleibt der Oberfläche
    let naechste = std::sync::atomic::AtomicUsize::new(0);
    let arbeite = || -> Result<(), Fehler> {
        while let Some(&i) = offen.get(naechste.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) { male(i)?; }
        Ok(())
    };
    std::thread::scope(|s| {
        let helfer: Vec<_> = (1..offen.len().min(4)).map(|_| s.spawn(arbeite)).collect();
        let selbst = arbeite();
        helfer.into_iter().fold(selbst, |r, h| r.and(h.join().unwrap_or_else(|_| Err(Fehler("png", if englisch() { "Page could not be drawn" } else { "Seite ließ sich nicht malen" }.into())))))
    })?;
    let kennung: Vec<String> = summen.iter().map(|s| format!("{s:032x}")).collect();
    GEMALT.set(Some((ordner.to_path_buf(), summen)));
    let dateien: Vec<_> = pfade.iter().map(|p| p.to_string_lossy()).collect();
    let bl = block_positionen(&d, &v, &bloecke);
    Ok(json!({"ok": true, "bloecke": bl, "seiten": dateien.len(), "dateien": dateien, "kennung": kennung, "format": "A4", "schrift": v.text.schrift, "groesse": v.text.groesse, "zeilenabstand": v.text.zeilenabstand}))
}

/// "2.5cm" / "12pt" / "5mm" / "1in" in Punkt.
fn pt(s: &str) -> f64 {
    let s = s.trim();
    for (e, f) in [("cm", 28.3465), ("mm", 2.83465), ("pt", 1.0), ("in", 72.0)] {
        if let Some(z) = s.strip_suffix(e) { return z.trim().parse::<f64>().unwrap_or(0.0) * f; }
    }
    0.0
}

/// Pro Block der Quelle: Seite und Rechteck (Punkt, von oben links). Aus den unsichtbaren Marken `<bN>`; Ende = End-Marke `<eN>` (andere Seite: unterer Rand).
fn block_positionen(d: &PagedDocument, v: &vorlage::Vorlage, bloecke: &[(usize, usize)]) -> Vec<Value> {
    use typst::introspection::Introspector;
    let ii = &**d.introspector();
    let mut pos: Vec<Option<(usize, f64, f64)>> = vec![None; bloecke.len() + 1];
    let mut ende: Vec<Option<(usize, f64)>> = vec![None; bloecke.len() + 1];
    for c in ii.query_labelled() {
        let (Some(l), Some(loc)) = (c.label(), c.location()) else { continue };
        let l = l.resolve();
        let Some(n) = l.as_str().get(1..).and_then(|n| n.parse::<usize>().ok()).filter(|&n| n < pos.len()) else { continue };
        let Some(p) = ii.position(loc) else { continue };
        match l.as_str().as_bytes()[0] {
            b'b' => pos[n] = Some((p.page.get(), p.point.x.to_pt(), p.point.y.to_pt())),
            b'e' => ende[n] = Some((p.page.get(), p.point.y.to_pt())),
            _ => {}
        }
    }
    let Some(f) = d.pages().first().map(|p| p.frame.size()) else { return vec![] };
    let (w, h) = (f.x.to_pt(), f.y.to_pt());
    let (rl, rr, ru) = (pt(&v.seite.rand_links), pt(&v.seite.rand_rechts), pt(&v.seite.rand_unten));
    bloecke.iter().enumerate().filter_map(|(i, b)| {
        let (seite, _, y0) = pos[i]?;
        let y1 = match ende[i] { Some((s, y)) if s == seite => y.max(y0), _ => h - ru };
        Some(json!({"von": b.0, "bis": b.1, "seite": seite, "x0": rl, "x1": w - rr, "y0": y0, "y1": y1, "breite": w, "hoehe": h}))
    }).collect()
}

fn pdf(md: &Path, ziel: &Path) -> Result<Value, Fehler> {
    let (d, _, _) = setze(md, None, false)?;
    if let Some(o) = ziel.parent() { std::fs::create_dir_all(o).map_err(io)?; }
    schreibe_atomar(ziel, &pdf_bytes(&d)?)?;
    Ok(json!({"ok": true, "seiten": d.pages().len(), "datei": ziel.to_string_lossy()}))
}

fn fuehre(a: &[&str]) -> Result<Value, Fehler> {
    match a {
        ["seiten", md, ordner] => seiten(Path::new(md), Path::new(ordner), None),
        ["seiten", md, ordner, "--text", t] => seiten(Path::new(md), Path::new(ordner), Some(Path::new(t))),
        ["pdf", md, ziel] => pdf(Path::new(md), Path::new(ziel)),
        ["code", md] => {   // Code-Bereiche in UTF-16, wie die Oberfläche sie zählt (Umbenennen lässt sie in Ruhe)
            let t = std::fs::read_to_string(md).map_err(io)?;
            let t = t.strip_prefix('\u{feff}').unwrap_or(&t);
            let u = |i: usize| t[..i].encode_utf16().count();
            Ok(json!({"ok": true, "bereiche": links::code(t).into_iter().map(|r| [u(r.start), u(r.end)]).collect::<Vec<_>>()}))
        }
        ["vorlage-docx", docx, ziel] => {
            let v = docx::vorlage(&docx::lies(Path::new(docx)).map_err(|e| Fehler("docx", e))?).map_err(|e| Fehler("docx", e))?;
            let t = toml::to_string(&v).map_err(|e| Fehler("docx", e.to_string()))?;
            let name = Path::new(docx).file_name().unwrap_or_default().to_string_lossy();
            schreibe_atomar(Path::new(ziel), format!("# Formatierung übernommen aus \"{name}\"\n\n{t}").as_bytes())?;
            Ok(json!({"ok": true, "datei": ziel}))
        }
        // Dienst-Auftrag "Wird verlinkt von": `md` = Tresor-Pfad, `out` = Seite wie in einem Verweis.
        ["verweise", wurzel, seite] => {
            let s = tresor::lade(Path::new(wurzel));
            let Some(i) = tresor::finde(&s, seite) else { return Ok(json!({"ok": true, "ein": []})) };
            let mut ein: Vec<String> = vec![];
            for v in tresor::verweise(&s, i) { if v["richtung"] == "ein" { let p = v["pfad"].as_str().unwrap_or_default().to_string(); if !ein.contains(&p) { ein.push(p); } } }
            Ok(json!({"ok": true, "ein": ein}))
        }
        // Dienst-Auftrag für die Graph-Ansicht: `md` trägt hier den Tresor-Pfad.
        ["graph", wurzel, _] => { let mut g = tresor::graph(&tresor::lade(Path::new(wurzel))); g["ok"] = true.into(); Ok(g) }
        ["website", wurzel, ziel] => web::exportiere(Path::new(wurzel), Path::new(ziel)).map(|(n, fehlt)| json!({"ok": true, "seiten": n, "ziel": ziel, "fehlt": fehlt})).map_err(|e| Fehler("website", e)),
        _ => Err(Fehler("other", "Aufruf: heft-kern seiten <md> <png-ordner> [--text <datei>] | pdf <md> <ziel.pdf> | vorlage-docx <datei.docx> <formatvorlage.toml> | website <tresor> <ziel-ordner> | dienst".into())),
    }
}

fn antwort(r: Result<Value, Fehler>) -> Value {
    match r { Ok(j) => j, Err(Fehler(c, e)) => json!({"ok": false, "code": c, "error": e}) }
}

/// Dienst: pro stdin-Zeile ein JSON-Auftrag, pro Auftrag genau eine JSON-Zeile auf stdout.
fn dienst(ein: impl std::io::BufRead, mut aus: impl std::io::Write) {
    for zeile in ein.lines() {
        let Ok(zeile) = zeile else { break };
        if zeile.trim().is_empty() { continue }
        let j = match serde_json::from_str::<Value>(&zeile) {
            Ok(v) => {
                ENGLISCH.with(|e| e.set(v["en"] == true));
                let f = |k: &str| v[k].as_str().map(String::from);
                let (cmd, md, out, text) = (f("cmd").unwrap_or_default(), f("md").unwrap_or_default(), f("out").unwrap_or_default(), f("text"));
                let mut a = vec![cmd.as_str(), md.as_str(), out.as_str()];
                if let Some(t) = &text { a.extend(["--text", t.as_str()]); }
                antwort(fuehre(&a))
            }
            Err(e) => json!({"ok": false, "code": "other", "error": format!("Ungültiger Auftrag: {e}")}),
        };
        if writeln!(aus, "{j}").and_then(|_| aus.flush()).is_err() { break }
    }
}

/// Lese-Befehle für KI und Terminal: JSON Lines (graph: ein Objekt), Tresor aus --tresor, $HEFT_ROOT oder ~/Heft.
fn abfrage(mut a: Vec<String>) -> Result<Vec<Value>, Fehler> {
    let mut opt = |k: &str| a.iter().position(|x| x == k).filter(|&i| i + 1 < a.len()).map(|i| { let v = a.remove(i + 1); a.remove(i); v });
    let (t, max) = (opt("--tresor"), opt("--max"));
    let w = t.or_else(|| std::env::var("HEFT_ROOT").ok()).map(PathBuf::from).unwrap_or_else(|| PathBuf::from(std::env::var("HOME").unwrap_or_default()).join("Heft"));
    if !w.is_dir() { return Err(Fehler("tresor", format!("Tresor {} nicht gefunden", w.display()))); }
    let s = tresor::lade(&w);
    let seite = |n: &str| tresor::finde(&s, n).ok_or_else(|| Fehler("keine-seite", format!("Seite {n} nicht gefunden")));
    let a: Vec<&str> = a.iter().map(String::as_str).collect();
    match a.as_slice() {
        ["liste"] => Ok(tresor::liste(&s, None)),
        ["liste", o] => Ok(tresor::liste(&s, Some(o))),
        ["suche", t] => Ok(tresor::suche(&s, t, max.and_then(|m| m.parse().ok()).unwrap_or(50))),
        ["verweise", n] => Ok(tresor::verweise(&s, seite(n)?)),
        ["gliederung", n] => Ok(tresor::gliederung(&s[seite(n)?])),
        ["graph"] => Ok(vec![tresor::graph(&s)]),
        _ => Err(Fehler("other", "Aufruf: heft-kern liste [ordner] | suche <text> [--max N] | verweise <seite> | graph | gliederung <seite> [--tresor <pfad>]".into())),
    }
}

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    if a.first().is_some_and(|c| ["liste", "suche", "verweise", "graph", "gliederung"].contains(&c.as_str())) {
        match abfrage(a) {
            Ok(z) => z.iter().for_each(|j| println!("{j}")),
            Err(Fehler(c, e)) => { println!("{}", json!({"ok": false, "code": c, "error": e})); std::process::exit(1); }
        }
        return;
    }
    let a: Vec<&str> = a.iter().map(String::as_str).collect();
    if a == ["dienst"] { return dienst(std::io::stdin().lock(), std::io::stdout().lock()); }
    ENGLISCH.with(|e| e.set(std::env::var("HEFT_EN").is_ok_and(|v| v == "1")));
    let r = fuehre(&a);
    let ok = r.is_ok();
    println!("{}", antwort(r));
    if !ok { std::process::exit(1); }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pdf_hat_die_richtige_seitenzahl() {
        let d = std::env::temp_dir().join(format!("heft-test-pdf-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let kurz = d.join("kurz.md");
        std::fs::write(&kurz, "# Titel\n\nEin Absatz.\n").unwrap();
        let lang = d.join("lang.md");
        std::fs::write(&lang, "Wort ".repeat(3000)).unwrap();
        let (k, l) = (d.join("k.pdf"), d.join("l.pdf"));
        assert_eq!(pdf(&kurz, &k).ok().unwrap()["seiten"], 1);
        let n = pdf(&lang, &l).ok().unwrap()["seiten"].as_u64().unwrap();
        assert!(n >= 3);
        let b = std::fs::read(&l).unwrap();
        assert!(b.starts_with(b"%PDF"));
        assert!(!d.join("l.pdf.tmp").exists());
        let s = seiten(&lang, &d.join("png"), None).ok().unwrap();
        assert_eq!(s["seiten"].as_u64().unwrap(), n);
    }

    #[test]
    fn umbruch_titel_und_blockpositionen() {
        let d = std::env::temp_dir().join(format!("heft-test-blk-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let f = d.join("Dateiname.md");
        std::fs::write(&f, "---\ntitel: Mein Titel\n---\n## A\n\nEins\n\n<!-- seitenumbruch -->\n\nZwei\n").unwrap();
        let s = seiten(&f, &d.join("png"), None).ok().unwrap();
        assert_eq!(s["seiten"], 2); // Umbruch gesetzt, Kopf nicht als Text
        let b = s["bloecke"].as_array().unwrap();
        assert!(b.len() >= 3);
        assert_eq!(b.last().unwrap()["seite"], 2);
        assert!(b[0]["y1"].as_f64().unwrap() > b[0]["y0"].as_f64().unwrap());
        // Tabelle am Seitenende: eng, nicht bis zum unteren Rand
        let t = d.join("Tab.md");
        std::fs::write(&t, "Text\n\n| a | b |\n|---|---|\n| 1 | 2 |\n").unwrap();
        let s = seiten(&t, &d.join("png2"), None).ok().unwrap();
        let tb = s["bloecke"].as_array().unwrap().last().unwrap().clone();
        let tb = s["bloecke"].as_array().unwrap().iter().rev().find(|x| x["von"].as_u64().unwrap() > 5).unwrap_or(&tb).clone();
        assert!(tb["y1"].as_f64().unwrap() < tb["hoehe"].as_f64().unwrap() - 40.0, "{tb}");
        // Marken ändern das Layout nicht
        let (a, _, _) = setze(&f, None, true).ok().unwrap();
        let (c, _, _) = setze(&f, None, false).ok().unwrap();
        let png = |d: &PagedDocument| typst_render::render(&d.pages()[0], &typst_render::RenderOptions::default()).encode_png().unwrap();
        assert_eq!(png(&a), png(&c));
        // Titel: titel: gewinnt, sonst Dateiname
        let q = |t: &Path| { let (dk, _, _) = setze(t, None, false).ok().unwrap(); format!("{:?}", dk.pages()[0].frame) };
        let n = d.join("Nur.md");
        std::fs::write(&n, "Text\n").unwrap();
        assert!(q(&n).len() > 100);
        assert_ne!(q(&f), q(&n));
        // eigene H1 -> kein zusätzlicher Titel: gleiche Seite wie ohne Kopf-Titel
        let h = d.join("H1.md");
        std::fs::write(&h, "# Eigene\n\nText\n").unwrap();
        let g = d.join("H1b.md");
        std::fs::write(&g, "---\ntitel: Anders\n---\n# Eigene\n\nText\n").unwrap();
        assert_eq!(q(&h).len(), q(&g).len());
    }

    #[test]
    fn dienst_meldet_fehler_in_der_sprache_des_auftrags() {
        let mut aus = vec![];
        let job = |en: bool| json!({"cmd": "pdf", "md": "/gibt/es/nicht.md", "out": "/tmp/x.pdf", "en": en});
        dienst(format!("{}\n{}\n", job(true), job(false)).as_bytes(), &mut aus);
        let z = String::from_utf8(aus).unwrap();
        let z: Vec<&str> = z.lines().collect();
        assert!(z[0].contains("cannot be read") && z[1].contains("lässt sich nicht lesen"), "{z:?}");
    }

    #[test]
    fn dienst_beantwortet_zwei_auftraege() {
        let d = std::env::temp_dir().join(format!("heft-test-dienst-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let f = d.join("a.md");
        std::fs::write(&f, "# A\n\nText\n").unwrap();
        let job = json!({"cmd": "seiten", "md": f, "out": d.join("png")}).to_string();
        let mut aus = Vec::new();
        dienst(format!("{job}\n{job}\n").as_bytes(), &mut aus);
        let z: Vec<Value> = String::from_utf8(aus).unwrap().lines().map(|l| serde_json::from_str(l).unwrap()).collect();
        assert_eq!(z.len(), 2);
        assert!(z.iter().all(|r| r["ok"] == true), "{z:?}");
    }

    /// Zweiter Lauf malt nur die geänderte Seite neu, und das Ergebnis ist dasselbe wie frisch gemalt.
    #[test]
    fn seiten_malt_nur_geaendertes_neu() {
        let d = std::env::temp_dir().join(format!("heft-test-teil-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let (f, aus, frisch) = (d.join("a.md"), d.join("png"), d.join("frisch"));
        let absatz = "Ein langer Absatz mit genug Wörtern, damit er mehrere Zeilen füllt und die Seite voll wird.\n\n".repeat(120);
        std::fs::write(&f, format!("# A\n\n{absatz}Ende\n")).unwrap();
        let a = seiten(&f, &aus, None).ok().unwrap();
        let n = a["seiten"].as_u64().unwrap() as usize;
        assert!(n > 2);
        let zeit = |i: usize| std::fs::metadata(aus.join(format!("seite-{i:03}.png"))).unwrap().modified().unwrap();
        let (erste, letzte) = (zeit(1), zeit(n));
        std::thread::sleep(std::time::Duration::from_millis(20));
        std::fs::write(&f, format!("# A\n\n{absatz}Schluss\n")).unwrap();
        let b = seiten(&f, &aus, None).ok().unwrap();
        assert_eq!((zeit(1) == erste, zeit(n) == letzte), (true, false));
        assert_eq!((a["kennung"][0] == b["kennung"][0], a["kennung"][n - 1] == b["kennung"][n - 1]), (true, false));
        seiten(&f, &frisch, None).ok().unwrap();
        for i in 1..=n {
            let p = format!("seite-{i:03}.png");
            assert_eq!(std::fs::read(aus.join(&p)).unwrap(), std::fs::read(frisch.join(&p)).unwrap(), "{p}");
        }
        let _ = std::fs::remove_dir_all(&d);
    }
}

#[cfg(test)]
mod bilder {
    use super::*;

    /// Wegwerf-Ordner mit den Testbildern unter `bilder/` und der Datei `t.md`.
    fn ordner(name: &str, md: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("heft-test-{name}-{}", std::process::id()));
        let b = d.join("bilder");
        std::fs::create_dir_all(&b).unwrap();
        for f in ["quer", "hoch", "breit"] {
            std::fs::copy(Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../test/bilder/{f}.png")), b.join(format!("{f}.png"))).unwrap();
        }
        std::fs::write(d.join("t.md"), md).unwrap();
        d.join("t.md")
    }

    /// Alle Bild-Rechtecke (Breite, Höhe in pt) der ersten Seite aus dem Frame.
    fn bildgroessen(d: &PagedDocument) -> Vec<(f64, f64)> {
        fn lauf(f: &typst::layout::Frame, o: &mut Vec<(f64, f64)>) {
            for (_, it) in f.items() {
                match it {
                    typst::layout::FrameItem::Image(_, s, _) => o.push((s.x.to_pt(), s.y.to_pt())),
                    typst::layout::FrameItem::Group(g) => lauf(&g.frame, o),
                    _ => {}
                }
            }
        }
        let mut o = vec![];
        for p in d.pages() { lauf(&p.frame, &mut o); }
        o
    }

    #[test]
    fn einzelbild_stufe_und_unterschrift() {
        let f = ordner("einzel", "Text\n\n![Eine Unterschrift|halb](bilder/quer.png)\n\n![](bilder/quer.png)\n\n![|klein](bilder/quer.png)\n");
        let (d, _, _) = setze(&f, None, false).ok().unwrap();
        let g = bildgroessen(&d);
        assert_eq!(g.len(), 3);
        assert!((g[0].0 / g[1].0 - 0.5).abs() < 0.02, "{g:?}");
        assert!((g[2].0 / g[1].0 - 0.33).abs() < 0.02, "{g:?}");
        assert!((g[0].0 / g[0].1 - 4.0 / 3.0).abs() < 0.01);
    }

    #[test]
    fn reihe_gleich_hoch_und_marken() {
        let f = ordner("reihe", "Vor\n\n![a|halb](bilder/quer.png)\n![b](bilder/hoch.png)\n![](bilder/breit.png)\n\nNach\n");
        let (d, _, bl) = setze(&f, None, true).ok().unwrap();
        let g = bildgroessen(&d);
        assert_eq!(g.len(), 3);
        assert!(g.iter().all(|x| (x.1 - g[0].1).abs() < 0.01), "{g:?}");
        let br: f64 = g.iter().map(|x| x.0).sum::<f64>() + 16.0;
        let (_, voll, _) = (0, bildgroessen(&setze(&ordner("voll", "![](bilder/quer.png)\n"), None, false).ok().unwrap().0)[0].0, 0);
        assert!(br <= voll * 1.01 && br > voll * 0.98, "{br} {voll}");
        assert_eq!(bl.len(), 3); // Vor, Reihe, Nach
        let s = seiten(&f, &f.parent().unwrap().join("png"), None).ok().unwrap();
        assert!(s["bloecke"].as_array().unwrap().iter().any(|b| b["y1"].as_f64().unwrap() - b["y0"].as_f64().unwrap() > 30.0));
    }

    #[test]
    fn kaputtes_bild_wird_platzhalter() {
        let f = ordner("kaputt", "Text\n\n![a](bilder/muell.png)\n\n![b](bilder/halb.png)\n\n![c](bilder/quer.png)\n");
        let b = f.parent().unwrap().join("bilder");
        std::fs::write(b.join("muell.png"), b"kein bild").unwrap();
        let ganz = std::fs::read(b.join("quer.png")).unwrap();
        std::fs::write(b.join("halb.png"), &ganz[..ganz.len() / 2]).unwrap();
        let (d, _, _) = setze(&f, None, false).ok().unwrap();
        assert_eq!(bildgroessen(&d).len(), 1); // nur das heile Bild
        assert!(md::to_typst_marken("![a](bilder/muell.png)", false, f.parent().unwrap()).0.contains("muell.png (beschädigt)"));
    }

    #[test]
    fn bildpfad_mit_prozentzeichen() {
        let f = ordner("prozent", "![](bilder/%C3%9Cb%201.png)\n\n![](bilder/a%20b.png)\n");
        let b = f.parent().unwrap().join("bilder");
        for n in ["Üb 1.png", "a%20b.png"] { std::fs::copy(b.join("quer.png"), b.join(n)).unwrap(); }
        let (d, _, _) = setze(&f, None, false).ok().unwrap();
        assert_eq!(bildgroessen(&d).len(), 2);
    }

    #[test]
    fn fehlendes_bild_wird_platzhalter() {
        let f = ordner("fehlt", "![weg|halb](bilder/gibt-es-nicht.png)\n\n![x](../ausserhalb.png)\n\n![](http://x/y.png)\n\nText ![inline](bilder/quer.png) und ![k](nix.png) im Satz\n");
        assert!(pdf(&f, &f.parent().unwrap().join("o.pdf")).is_ok());
        let (d, _, _) = setze(&f, None, false).ok().unwrap();
        assert_eq!(bildgroessen(&d).len(), 1); // nur das Inline-Bild ist echt
    }

    #[test]
    fn bild_wird_nie_geteilt() {
        let mut t = String::new();
        for i in 0..14 { t.push_str(&format!("Absatz {i} mit etwas Text, der Platz braucht. {}\n\n![u|halb](bilder/hoch.png)\n\n", "wort ".repeat(30))); }
        let f = ordner("teilen", &t);
        let (d, _, _) = setze(&f, None, false).ok().unwrap();
        let n: usize = bildgroessen(&d).len();
        assert_eq!(n, 14);
    }
}
