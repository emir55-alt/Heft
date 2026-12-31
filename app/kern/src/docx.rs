// Liest die Formatierung einer Word-Datei (.docx) und baut daraus eine Formatvorlage.
// Text der Datei wird nicht übernommen, nur Seite, Schrift, Absätze, Titel, Kopf und Fuß.
use crate::vorlage::{self, Vorlage};
use roxmltree::{Document, Node};
use std::collections::HashMap;
use std::path::Path;

/// Eine Datei aus dem .docx-Archiv (fehlt sie, None).
fn teil(docx: &Path, name: &str) -> Option<String> {
    // shortcut: nutzt /usr/bin/unzip (Heft ist nur für macOS), Zip-Crate erst bei anderem System
    let o = std::process::Command::new("/usr/bin/unzip").arg("-p").arg(docx).arg(name).output().ok()?;
    (o.status.success() && !o.stdout.is_empty()).then(|| String::from_utf8_lossy(&o.stdout).into_owned())
}

pub struct Teile { pub styles: String, pub document: String, pub settings: String, pub theme: String, pub kopf: String, pub fuss: String }

pub fn lies(docx: &Path) -> Result<Teile, String> {
    let document = teil(docx, "word/document.xml").ok_or(if crate::englisch() { "This is not a Word file (.docx), or it is damaged." } else { "Das ist keine Word-Datei (.docx) oder sie ist beschädigt." })?;
    let rels = teil(docx, "word/_rels/document.xml.rels").unwrap_or_default();
    // Ziel von Kopf- und Fußzeile "default" aus sectPr über die Beziehungen auflösen.
    let ref_ziel = |art: &str| -> String {
        let (Ok(d), Ok(r)) = (Document::parse(&document), Document::parse(&rels)) else { return String::new() };
        let id = d.descendants().filter(|n| n.tag_name().name() == art && at(*n, "type") == Some("default")).last().and_then(|n| at(n, "id")).unwrap_or("");
        r.descendants().find(|n| at(*n, "Id") == Some(id)).and_then(|n| at(n, "Target")).and_then(|t| teil(docx, &format!("word/{t}"))).unwrap_or_default()
    };
    Ok(Teile {
        styles: teil(docx, "word/styles.xml").unwrap_or_default(),
        settings: teil(docx, "word/settings.xml").unwrap_or_default(),
        theme: teil(docx, "word/theme/theme1.xml").unwrap_or_default(),
        kopf: ref_ziel("headerReference"),
        fuss: ref_ziel("footerReference"),
        document,
    })
}

fn at<'a>(n: Node<'a, '_>, k: &str) -> Option<&'a str> { n.attributes().find(|a| a.name() == k).map(|a| a.value()) }
fn kind<'a, 'i>(n: Node<'a, 'i>, k: &str) -> Option<Node<'a, 'i>> { n.children().find(|c| c.tag_name().name() == k) }
fn pfad<'a, 'i>(n: Node<'a, 'i>, p: &[&str]) -> Option<Node<'a, 'i>> { p.iter().try_fold(n, |n, k| kind(n, k)) }
fn zahl(n: Option<Node>, k: &str) -> Option<f64> { n.and_then(|n| at(n, k)).and_then(|v| v.parse().ok()) }
/// <w:b/> ohne val oder val true/1 heißt an.
fn an(n: Option<Node>) -> Option<bool> { n.map(|n| !matches!(at(n, "val"), Some("0" | "false" | "none"))) }
/// Eigenschaft eines Stils, sonst die seines basedOn-Stils (höchstens 10 Stufen).
fn erbe<'a, 'i>(stile: &HashMap<&str, Node<'a, 'i>>, mut s: Option<Node<'a, 'i>>, p: &[&str]) -> Option<Node<'a, 'i>> {
    for _ in 0..10 {
        let n = s?;
        if let Some(x) = pfad(n, p) { return Some(x) }
        s = kind(n, "basedOn").and_then(|b| at(b, "val")).and_then(|id| stile.get(id).copied());
    }
    None
}
fn text(n: Node) -> String { n.descendants().filter(|t| t.tag_name().name() == "t").filter_map(|t| t.text()).collect() }

fn cm(tw: f64) -> String { format!("{}cm", (tw / 567.0 * 100.0).round() / 100.0) }
fn pt(halb: f64) -> String { format!("{}pt", halb / 2.0) }

/// Formatvorlage aus den Teilen einer .docx; was fehlt, kommt aus der Standard-Vorlage.
pub fn vorlage(t: &Teile) -> Result<Vorlage, String> {
    let mut v = vorlage::standard();
    let doc = Document::parse(&t.document).map_err(|e| format!("document.xml: {e}"))?;
    let sty = Document::parse(&t.styles).unwrap_or_else(|_| Document::parse("<x/>").unwrap());
    let set = Document::parse(&t.settings).unwrap_or_else(|_| Document::parse("<x/>").unwrap());
    let thm = Document::parse(&t.theme).unwrap_or_else(|_| Document::parse("<x/>").unwrap());

    // Stile nach Id und nach Name ("Normal", "Title", "heading 2" …), Eigenschaft über basedOn vererbt.
    let stile: HashMap<&str, Node> = sty.descendants().filter(|n| n.tag_name().name() == "style").filter_map(|n| Some((at(n, "styleId")?, n))).collect();
    let nach_name = |name: &str| stile.values().find(|n| kind(**n, "name").and_then(|x| at(x, "val")).is_some_and(|v| v.eq_ignore_ascii_case(name))).copied();
    let normal = nach_name("Normal");
    let dflt_r = sty.descendants().find(|n| n.tag_name().name() == "rPrDefault").and_then(|n| kind(n, "rPr"));
    let dflt_p = sty.descendants().find(|n| n.tag_name().name() == "pPrDefault").and_then(|n| kind(n, "pPr"));
    let r_prop = |k: &str| erbe(&stile, normal, &["rPr", k]).or_else(|| dflt_r.and_then(|r| kind(r, k)));
    let p_prop = |k: &str| erbe(&stile, normal, &["pPr", k]).or_else(|| dflt_p.and_then(|r| kind(r, k)));

    // Seite: letzter Abschnitt (sectPr) im Dokument.
    if let Some(m) = doc.descendants().filter(|n| n.tag_name().name() == "sectPr").last().and_then(|s| kind(s, "pgMar")) {
        let s = &mut v.seite;
        for (k, f) in [("top", &mut s.rand_oben), ("right", &mut s.rand_rechts), ("bottom", &mut s.rand_unten), ("left", &mut s.rand_links), ("header", &mut s.kopf_abstand), ("footer", &mut s.fuss_abstand)] {
            if let Some(x) = zahl(Some(m), k) { *f = cm(x.abs()) }   // negativ heißt in Word "fester Rand"
        }
    }

    // Schrift: rFonts direkt oder über das Theme (minorHAnsi → Theme-Grundschrift).
    if let Some(f) = r_prop("rFonts") {
        let name = at(f, "ascii").map(String::from).or_else(|| {
            let art = if at(f, "asciiTheme")?.starts_with("major") { "majorFont" } else { "minorFont" };
            let lat = thm.descendants().find(|n| n.tag_name().name() == art).and_then(|n| kind(n, "latin"))?;
            at(lat, "typeface").filter(|s| !s.is_empty()).map(String::from)
        });
        if let Some(n) = name {
            if n != v.text.schrift {
                // shortcut: Zeilenmaße grob für typische Textschriften, genau nur für Calibri (Standard); bei sichtbarer Abweichung aus der Schriftdatei lesen
                v.text.zeilenhoehe_schrift = 1.15;
                v.text.oberkante_schrift = 0.7;
            }
            v.text.schrift = n;
        }
    }
    if let Some(s) = zahl(r_prop("sz"), "val") { v.text.groesse = pt(s) }
    if let Some(l) = r_prop("lang").and_then(|l| at(l, "val")) {
        let mut it = l.split('-');
        if let Some(s) = it.next().filter(|s| s.len() == 2) { v.text.sprache = s.to_lowercase() }
        if let Some(r) = it.next().filter(|r| r.len() == 2) { v.text.region = r.to_uppercase() }
    }
    v.text.silbentrennung = an(set.descendants().find(|n| n.tag_name().name() == "autoHyphenation")).unwrap_or(false);

    // Absätze: was die meisten Textabsätze im Standard-Stil wirklich tragen (Lehrer formatieren oft direkt).
    let body: Vec<Node> = doc.descendants().find(|n| n.tag_name().name() == "body").map(|b| b.children().filter(|n| n.tag_name().name() == "p").collect()).unwrap_or_default();
    let ist_normal = |p: Node| pfad(p, &["pPr", "pStyle"]).and_then(|s| at(s, "val")).is_none_or(|id| normal.and_then(|n| at(n, "styleId")) == Some(id));
    let mit_text: Vec<Node> = body.iter().copied().filter(|p| !text(*p).trim().is_empty()).collect();
    let titel = mit_text.first().copied();
    let absaetze: Vec<Node> = mit_text.iter().copied().skip(1).filter(|p| ist_normal(*p)).collect();
    let haeufig = |f: &dyn Fn(Node) -> Option<String>| -> Option<String> {
        let mut z: HashMap<String, usize> = HashMap::new();
        for p in &absaetze { if let Some(x) = f(*p) { *z.entry(x).or_default() += 1 } }
        z.into_iter().max_by_key(|(_, n)| *n).map(|(x, _)| x)
    };
    let p_wert = |p: Node, k: &str, a: &str| pfad(p, &["pPr", k]).and_then(|n| at(n, a)).or_else(|| p_prop(k).and_then(|n| at(n, a))).map(String::from);

    let jc = haeufig(&|p| p_wert(p, "jc", "val")).or_else(|| p_prop("jc").and_then(|n| at(n, "val")).map(String::from));
    v.text.blocksatz = matches!(jc.as_deref(), Some("both" | "distribute"));
    let regel = haeufig(&|p| p_wert(p, "spacing", "lineRule")).or_else(|| p_prop("spacing").and_then(|n| at(n, "lineRule")).map(String::from));
    let zeile = haeufig(&|p| p_wert(p, "spacing", "line")).or_else(|| p_prop("spacing").and_then(|n| at(n, "line")).map(String::from));
    if let (Some(z), None | Some("auto")) = (zeile.and_then(|z| z.parse::<f64>().ok()), regel.as_deref()) { v.text.zeilenabstand = z / 240.0 }
    else { v.text.zeilenabstand = 1.0 }
    let nach = haeufig(&|p| p_wert(p, "spacing", "after")).and_then(|x| x.parse::<f64>().ok()).unwrap_or(0.0);
    // Leere Absätze zwischen Textabsätzen = "Leerzeile" als Absatzabstand.
    let leere = body.windows(3).filter(|w| !text(w[0]).trim().is_empty() && text(w[1]).trim().is_empty() && !text(w[2]).trim().is_empty()).count();
    v.text.absatzabstand = if nach > 0.0 { format!("{}pt", nach / 20.0) } else if leere * 3 >= absaetze.len().max(1) { "leerzeile".into() } else { "0pt".into() };
    let einzug = haeufig(&|p| p_wert(p, "ind", "firstLine")).and_then(|x| x.parse::<f64>().ok()).unwrap_or(0.0);
    v.text.erstzeileneinzug = if einzug > 0.0 { cm(einzug) } else { "0pt".into() };

    // Titel: die erste Zeile mit Text (direkt formatiert oder über ihren Stil).
    if let Some(p) = titel {
        let r = p.descendants().find(|n| n.tag_name().name() == "r" && !text(*n).trim().is_empty()).and_then(|r| kind(r, "rPr"));
        let stil = pfad(p, &["pPr", "pStyle"]).and_then(|s| at(s, "val")).and_then(|id| stile.get(id).copied());
        let r_wert = |k: &str| r.and_then(|r| kind(r, k)).or_else(|| erbe(&stile, stil, &["rPr", k]));
        if let Some(s) = zahl(r_wert("sz"), "val") { v.titel.groesse = pt(s) }
        v.titel.fett = an(r_wert("b")).unwrap_or(false);
        v.titel.zentriert = pfad(p, &["pPr", "jc"]).or_else(|| erbe(&stile, stil, &["pPr", "jc"])).and_then(|j| at(j, "val")) == Some("center");
    }

    // Überschriften 2 und 3 aus den Stilen "heading 1/2" (Ebene 1 in Heft ist der Titel).
    for (i, name) in ["heading 1", "heading 2"].iter().enumerate() {
        let h = nach_name(name);
        if let Some(s) = zahl(erbe(&stile, h, &["rPr", "sz"]), "val") { v.ueberschrift.groessen[i] = pt(s) }
        if i == 1 && h.is_some() { v.ueberschrift.kursiv_ab = if an(erbe(&stile, h, &["rPr", "i"])).unwrap_or(false) { 3 } else { 4 } }
    }

    // Liste: Einzug des Stils "List Paragraph".
    if let Some(x) = zahl(erbe(&stile, nach_name("List Paragraph"), &["pPr", "ind"]), "left") { v.liste.einzug = cm(x) }

    // Kopfzeile: Text und rechter Tabstopp; Fußzeile: Seitenzahl rechts oder mittig.
    if let Ok(k) = Document::parse(&t.kopf) {
        v.kopf.text = k.descendants().filter(|n| n.tag_name().name() == "p").map(text).map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect::<Vec<_>>().join(" ");
    }
    if let Some(x) = erbe(&stile, nach_name("header"), &["pPr", "tabs"]).and_then(|t| t.children().filter(|n| at(*n, "val") == Some("right")).filter_map(|n| zahl(Some(n), "pos")).last()) { v.kopf.tab_rechts = cm(x) }
    if let Ok(f) = Document::parse(&t.fuss) {
        let rechts = f.descendants().any(|n| (n.tag_name().name() == "framePr" && at(n, "xAlign") == Some("right")) || (n.tag_name().name() == "jc" && matches!(at(n, "val"), Some("right" | "end"))));
        let seite = f.descendants().any(|n| n.text().is_some_and(|s| s.contains("PAGE")) || (n.tag_name().name() == "fldSimple" && at(n, "instr").is_some_and(|s| s.contains("PAGE"))));
        if seite { v.fuss.seitenzahl = if rechts { "rechts" } else { "mitte" }.into() }
    }
    Ok(v)
}

#[cfg(test)]
mod tests {
    use super::*;
    const W: &str = r#"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main""#;

    #[test]
    fn liest_lehrer_vorlage() {
        let t = Teile {
            styles: format!(r#"<w:styles {W}><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:asciiTheme="minorHAnsi"/><w:sz w:val="22"/><w:lang w:val="de-DE"/></w:rPr></w:rPrDefault></w:docDefaults>
                <w:style w:styleId="Standard"><w:name w:val="Normal"/><w:rPr><w:lang w:val="de-AT"/></w:rPr></w:style>
                <w:style w:styleId="Listenabsatz"><w:name w:val="List Paragraph"/><w:basedOn w:val="Standard"/><w:pPr><w:ind w:left="720"/></w:pPr></w:style>
                <w:style w:styleId="Kopfzeile"><w:name w:val="header"/><w:pPr><w:tabs><w:tab w:val="center" w:pos="4536"/><w:tab w:val="right" w:pos="9072"/></w:tabs></w:pPr></w:style></w:styles>"#),
            document: format!(r#"<w:document {W}><w:body>
                <w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="28"/></w:rPr><w:t>Titel</w:t></w:r></w:p>
                <w:p><w:pPr><w:spacing w:line="360" w:lineRule="auto"/><w:jc w:val="both"/></w:pPr><w:r><w:t>Eins</w:t></w:r></w:p><w:p/>
                <w:p><w:pPr><w:spacing w:line="360" w:lineRule="auto"/><w:jc w:val="both"/></w:pPr><w:r><w:t>Zwei</w:t></w:r></w:p>
                <w:sectPr><w:pgMar w:top="1134" w:right="2552" w:bottom="1418" w:left="1418" w:header="709" w:footer="709"/></w:sectPr></w:body></w:document>"#),
            settings: format!("<w:settings {W}/>"),
            theme: r#"<a:theme xmlns:a="x"><a:minorFont><a:latin typeface="Arial"/></a:minorFont></a:theme>"#.into(),
            kopf: format!(r#"<w:hdr {W}><w:p><w:r><w:t>Max Muster</w:t></w:r></w:p></w:hdr>"#),
            fuss: format!(r#"<w:ftr {W}><w:p><w:pPr><w:framePr w:xAlign="right"/></w:pPr><w:r><w:instrText> PAGE </w:instrText></w:r></w:p></w:ftr>"#),
        };
        let v = vorlage(&t).unwrap();
        assert_eq!((v.seite.rand_oben.as_str(), v.seite.rand_rechts.as_str(), v.seite.kopf_abstand.as_str()), ("2cm", "4.5cm", "1.25cm"));
        assert_eq!((v.text.schrift.as_str(), v.text.groesse.as_str(), v.text.region.as_str()), ("Arial", "11pt", "AT"));
        assert!(v.text.blocksatz && !v.text.silbentrennung);
        assert_eq!(v.text.zeilenabstand, 1.5);
        assert_eq!(v.text.absatzabstand, "leerzeile");
        assert_eq!((v.titel.groesse.as_str(), v.titel.fett, v.titel.zentriert), ("14pt", true, true));
        assert_eq!((v.liste.einzug.as_str(), v.kopf.text.as_str(), v.kopf.tab_rechts.as_str(), v.fuss.seitenzahl.as_str()), ("1.27cm", "Max Muster", "16cm", "rechts"));
    }
}
