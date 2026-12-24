// Verweise `[[Seite]]`, `[[Ordner/Seite]]`, `[[Seite|Text]]` (Obsidian-kompatibel): Parser und Auflösung für CLI, PDF und Graph.
use pulldown_cmark::{Event, Parser, Tag};
use unicode_normalization::UnicodeNormalization;
use std::ops::Range;

#[derive(Debug, PartialEq, Clone)]
pub struct Link { pub ziel: String, pub text: Option<String>, pub zeile: usize, pub bereich: Range<usize> }

/// `[[ziel|text]]` in `s` ab `i` (i zeigt auf "[["): Länge samt Klammern, ziel, text.
fn eins(s: &str) -> Option<(usize, &str, Option<&str>)> {
    let r = s.strip_prefix("[[")?;
    let e = r.find("]]")?;
    let inh = &r[..e];
    if inh.is_empty() || inh.contains(['\n', '[']) { return None; }
    let (z, t) = match inh.split_once('|') { Some((z, t)) => (z, Some(t.trim()).filter(|t| !t.is_empty())), None => (inh, None) };
    let z = z.trim();
    if z.is_empty() { return None; }
    Some((e + 4, z, t))
}

/// Byte-Bereiche, in denen keine Verweise gelten: Code (Zaun und inline) und Kopf.
fn gesperrt(md: &str) -> Vec<Range<usize>> {
    let kopf = crate::md::kopf(md).map(|k| 0..k.1);
    kopf.into_iter().chain(code(md)).collect()
}

/// Byte-Bereiche von Code: Zäune (auch im Zitat), eingerückte Blöcke, Backticks. Der Kopf zählt nicht dazu.
pub fn code(md: &str) -> Vec<Range<usize>> {
    let t = crate::md::ohne_kopf(md);
    Parser::new(&t).into_offset_iter().filter_map(|(e, r)| match e {
        Event::Start(Tag::CodeBlock(_)) | Event::Code(_) => Some(r),
        _ => None,
    }).collect()
}

pub fn links(md: &str) -> Vec<Link> {
    let sperre = gesperrt(md);
    let mut out = vec![];
    let mut i = 0;
    while let Some(p) = md[i..].find("[[") {
        let von = i + p;
        if let Some(r) = sperre.iter().find(|r| r.contains(&von)) { i = r.end.max(von + 2); continue; }
        match eins(&md[von..]) {
            Some((n, z, t)) => {
                let zeile = md[..von].matches('\n').count() + 1;
                out.push(Link { ziel: z.to_string(), text: t.map(String::from), zeile, bereich: von..von + n });
                i = von + n;
            }
            None => i = von + 2,
        }
    }
    out
}

/// Für das PDF: `[[X|Y]]` wird Y, `[[X]]` wird X (ohne Klammern).
pub fn ersetze(s: &str) -> String {
    let mut o = String::new();
    let mut i = 0;
    while let Some(p) = s[i..].find("[[") {
        let von = i + p;
        o.push_str(&s[i..von]);
        match eins(&s[von..]) {
            Some((n, z, t)) => { o.push_str(t.unwrap_or(z)); i = von + n; }
            None => { o.push_str("[["); i = von + 2; }
        }
    }
    o.push_str(&s[i..]);
    o
}

/// Groß/klein und Umlaute egal (für Namen und Suche).
pub fn falte(s: &str) -> String {
    s.nfc().flat_map(|c| {   // zerlegte Umlaute (Dateinamen, Kopiertes) zählen wie zusammengesetzte
        let k: &str = match c {
            'ä' | 'Ä' | 'à' | 'á' | 'â' | 'ã' | 'å' | 'À' | 'Á' | 'Â' => "a",
            'ö' | 'Ö' | 'ò' | 'ó' | 'ô' | 'õ' | 'Ò' | 'Ó' | 'Ô' => "o",
            'ü' | 'Ü' | 'ù' | 'ú' | 'û' | 'Ù' | 'Ú' | 'Û' => "u",
            'è' | 'é' | 'ê' | 'ë' | 'È' | 'É' | 'Ê' => "e",
            'ì' | 'í' | 'î' | 'ï' | 'Ì' | 'Í' | 'Î' => "i",
            'ç' | 'Ç' => "c",
            'ñ' | 'Ñ' => "n",
            'ß' => "ss",
            _ => return c.to_lowercase().collect::<Vec<_>>(),
        };
        k.chars().collect()
    }).collect()
}

/// Löst `ziel` auf eine Seite aus `seiten` (relative Pfade ohne `.md`) auf. Bei Mehrdeutigkeit gewinnt der Ordner von `von`, sonst der erste Pfad.
pub fn loese(ziel: &str, von: &str, seiten: &[String]) -> Option<usize> { Index::neu(seiten).loese(ziel, von, seiten) }

/// Einmal gebautes Verzeichnis aller Seitennamen: jeder Pfad-Schwanz ab einem "/" zeigt auf seine Seiten (aufsteigend).
/// Damit kostet ein Link ein Nachschlagen statt eines Durchgangs über alle Seiten.
pub struct Index(std::collections::HashMap<String, Vec<usize>>);

impl Index {
    pub fn neu(seiten: &[String]) -> Index {
        let mut m: std::collections::HashMap<String, Vec<usize>> = std::collections::HashMap::new();
        for (i, s) in seiten.iter().enumerate() {
            let p = falte(s);
            m.entry(p.clone()).or_default().push(i);
            for (k, _) in p.match_indices('/') { m.entry(p[k + 1..].to_string()).or_default().push(i) }
        }
        Index(m)
    }
    pub fn loese(&self, ziel: &str, von: &str, seiten: &[String]) -> Option<usize> {
        let z = falte(ziel.trim_end_matches(".md")).trim_matches('/').to_string();
        let ordner = |p: &str| p.rsplit_once('/').map(|x| x.0.to_string()).unwrap_or_default();
        let treffer = self.0.get(&z)?;
        treffer.iter().copied().find(|&i| ordner(&seiten[i]) == ordner(von)).or(treffer.first().copied())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parser_ignoriert_code_und_kopf() {
        let md = "---\nx: [[Kopf]]\n---\nText [[A]] und [[Ordner/B|Anzeige]].\n`[[Inline]]`\n\n```\n[[Zaun]]\n```\n[[ ]] [[a\nb]]\n";
        let l = links(md);
        assert_eq!(l.iter().map(|x| x.ziel.as_str()).collect::<Vec<_>>(), ["A", "Ordner/B"]);
        assert_eq!(l[1].text.as_deref(), Some("Anzeige"));
        assert_eq!(l[0].zeile, 4);
        assert_eq!(&md[l[0].bereich.clone()], "[[A]]");
    }

    #[test]
    fn ersetze_ohne_klammern() {
        assert_eq!(ersetze("a [[X|Y]] b [[Z]] [[ ]]"), "a Y b Z [[ ]]");
    }

    #[test]
    fn aufloesung() {
        let s: Vec<String> = ["Deutsch/Gedicht", "Mathe/Gedicht", "Mathe/Ordner/Tief", "Äpfel"].map(String::from).to_vec();
        assert_eq!(loese("gedicht", "Mathe/x", &s), Some(1));
        assert_eq!(loese("gedicht", "Deutsch/x", &s), Some(0));
        assert_eq!(loese("Gedicht", "", &s), Some(0));
        assert_eq!(loese("Ordner/tief", "", &s), Some(2));
        assert_eq!(loese("apfel", "", &s), Some(3));
        assert_eq!(loese("nix", "", &s), None);
    }

    #[test]
    fn zerlegte_umlaute() {
        let (nfc, nfd) = ("\u{c4}rger", "A\u{308}rger");
        assert_eq!(falte(nfc), falte(nfd));
        assert_eq!(loese(nfc, "", &[nfd.to_string()]), Some(0));
        assert_eq!(loese(nfd, "", &[nfc.to_string()]), Some(0));
    }

    #[test]
    fn code_ohne_kopf() {
        let md = "---\nx: \"[[A]]\"\n---\n`[[A]]` [[A]]\n";
        assert_eq!(code(md), vec![19..26]);
    }
}
