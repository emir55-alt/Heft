<p align="center"><img src="app/symbol/Heft.png" width="96" alt=""></p>

<h1 align="center">Heft</h1>

<p align="center">Schreiben wie in Notion, Dateien wie in Obsidian, abgeben wie in Word.<br>
Ein Editor für macOS über einen Ordner voller Markdown-Dateien, mit sauberem PDF über Typst.</p>

![Schreiben links, die fertige A4-Seite live rechts](bilder/seiten.png)

## Funktionen

- **Markdown-Ordner als Tresor**: Jede Seite ist eine `.md`-Datei, jeder Ordner ein Fach oder Projekt. Alles bleibt im Finder lesbar, kein eigenes Format, keine Cloud.
- **Schreiben wie in Notion**: Markdown-Zeichen verschwinden beim Schreiben. Das `/`-Menü fügt Überschriften, Listen, Aufgaben, Zitate, Tabellen, Bilder, Code-Blöcke, Hinweise, Ausklapp-Blöcke, Trennlinien und Seitenumbrüche ein.
- **Live-Seitenansicht**: Neben dem Text steht die fertige A4-Seite, gesetzt mit [Typst](https://typst.app), mit Silbentrennung, Blocksatz, Kopf- und Fußzeile.
- **Formatvorlagen**: Eine `formatvorlage.toml` pro Ordner legt Ränder, Schrift, Zeilenabstand und Kopfzeile fest. Eine Word-Vorlage (`.docx`) lässt sich direkt übernehmen.
- **PDF sichern** mit einem Klick, so wie es abgegeben wird.
- **Verweise** mit `[[Seite]]` und `[[Ordner/Seite|Text]]`, mit Vorschlägen beim Tippen. Beim Umbenennen werden Verweise mitgezogen.
- **Graph** aller Seiten und Verweise als Galaxie, mit Hover, Ziehen und Zoom.
- **Suche** (⌘K) über Titel und Inhalt aller Seiten.
- **Tabellen** wie in Notion: Zeilen und Spalten per Klick hinzufügen.
- **Hell- und Dunkelmodus**.
- **Kommandozeile** `heft-kern` mit JSON-Ausgabe (liste, suche, verweise, graph, gliederung), damit Skripte und KI-Assistenten sich im Tresor zurechtfinden.

| `/`-Menü | Suche |
|---|---|
| ![Slash-Menü](bilder/slash.png) | ![Suche](bilder/suche.png) |

![Graph der Seiten als Galaxie](bilder/graph.png)

## Aufbau

- `app/quelle/`: SwiftUI- und AppKit-Oberfläche.
- `app/kern/`: Rust-Kern `heft-kern`. Liest den Tresor, setzt Seiten mit Typst, schreibt PDFs und liest `.docx`-Vorlagen.
- `app/beispiel/`: Beispielseite und Beispiel-Formatvorlage.

## Bauen

Voraussetzungen: macOS 26 auf Apple Silicon, die Command Line Tools mit dem macOS-26.5-SDK und [Rust](https://rustup.rs). Xcode ist nicht nötig.

```sh
cd app
HEFT_NICHT_INSTALLIEREN=1 zsh bauen.sh   # baut app/Heft.app
open Heft.app
```

Ohne `HEFT_NICHT_INSTALLIEREN=1` kopiert `bauen.sh` die App zusätzlich nach `/Applications`.

Der Tresor ist am Anfang `~/Heft`. Wechseln geht über Ablage > Ordner wählen… (⌘⇧O).

## Tests

Die App hat Testmodi, die ohne sichtbares Fenster in einem Wegwerf-Ordner laufen und Bilder schreiben:

```sh
V=$(mktemp -d); HEFT_TEST=slash HEFT_ROOT=$V HEFT_OUT=$V app/Heft.app/Contents/MacOS/heft
```

Weitere Modi sind zum Beispiel `sichern`, `suche`, `tabelle`, `verweise`, `graph` und `vorlage`. Den Rust-Kern testest du mit `cd app/kern && cargo test`.

## Stand

Heft ist ein Projekt in Arbeit. Bekannte Lücken: noch kein `.docx`-Export, nur macOS, nur Deutsch.

## Lizenz

MIT, siehe [LICENSE](LICENSE). Jeder darf den Code nutzen, ändern und weitergeben.
