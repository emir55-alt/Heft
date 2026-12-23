<p align="center"><img src="app/symbol/Heft.png" width="96" alt=""></p>

<h1 align="center">Heft</h1>

<p align="center">Write like Notion, keep files like Obsidian, hand in like Word.<br>
A macOS editor on top of a folder of Markdown files, with clean PDF output via Typst.</p>

![Writing on the left, the finished A4 page live on the right](bilder/seiten.png)

## Features

- **Markdown folder as vault**: every page is a `.md` file, every folder a subject or project. Everything stays readable in Finder: no custom format, no cloud.
- **Write like Notion**: Markdown markers disappear while you type. The `/` menu inserts headings, lists, tasks, quotes, tables, images, code blocks, math, callouts, toggles, dividers and page breaks.
- **Live page view**: next to the text you see the finished A4 page, typeset with [Typst](https://typst.app), with hyphenation, justified text, header and footer.
- **Format templates**: a `formatvorlage.toml` per folder sets margins, font, line spacing and header. A Word template (`.docx`) can be imported directly.
- **Save as PDF** in one click, ready to hand in.
- **Links** with `[[Page]]` and `[[Folder/Page|Text]]`, with suggestions while typing. Renaming a page updates every link to it.
- **Graph** of all pages and links as a galaxy, with hover, drag and zoom.
- **Smooth motion**: springs instead of fixed animations, at up to 120 Hz. Click or drag the switch between Write, Pages and Graph.
- **Search** (⌘K) across titles and content of all pages.
- **Tables** like in Notion: add rows and columns with a click. Every row and column has a handle: drag it to move, click it to insert, duplicate, align or delete.
- **English and German**: switch the interface with the EN/DE button next to the theme toggle. On first launch Heft follows the system language.
- **Light and dark mode**.
- **Command line** `heft-kern` with JSON output (`liste`, `suche`, `verweise`, `graph`, `gliederung`), so scripts and AI assistants can find their way around the vault.
- **Command palette** (⌘⇧P): every menu action and block, with fuzzy search.
- **Git history per page** (⌘Y): versions of the open page with a line diff and one-click restore (undoable). Save a version with ⌘⇧S; automatic versions every 5 minutes are optional and off by default. Needs a vault that is (or can become) a Git repo.
- **Math** with `$…$` and `$$…$$` (LaTeX syntax) in the PDF. Broken formulas fall back to code, a lone `$` stays text.
- **Mermaid diagrams**: a ```` ```mermaid ```` block becomes a diagram in the PDF, rendered offline with a bundled mermaid.js.
- **Code blocks** with syntax colors, a copy button and language detection.
- **Terminal and links**: `heft <page>`, `heft neu "Title"`, `heft suche "text"` and `heft://open?seite=…` / `heft://neu?titel=…` URLs. Install the command via File > Install Terminal Command….
- **Templates and daily notes**: every `.md` in `Vorlagen/` or `Templates/` appears in the `/` menu, with `{{datum}}`, `{{zeit}}`, `{{titel}}`. ⌘D opens today's daily note.
- **Website export**: the whole vault as static HTML with working links, images and diagrams, no JavaScript (`heft-kern website <vault> <target>` or File > Export as Website…).

| `/` menu | Search |
|---|---|
| ![Slash menu](bilder/slash.png) | ![Search](bilder/suche.png) |

![Table with handles for rows and columns](bilder/tabelle.png)

![Graph of pages as a galaxy](bilder/graph.png)

## Keyboard

| Where | Keys |
|---|---|
| `/` and `[[` menus | ↑ ↓ or Tab ⇧Tab to pick, Return to insert, Esc to close |
| Search (⌘K) | ↑ ↓ or Tab ⇧Tab, Return opens |
| Tables | Tab ⇧Tab, arrow keys between cells (← → at the cell edge), Return goes down, Esc leaves |
| Title | Return or ↓ jumps into the text, ↑ in the first line jumps back |
| Tasks | ⌘Return checks or unchecks the task under the cursor |
| Quotes | `"` + Space starts a quote, Return leaves it, ⇧Return adds a line inside, Backspace after `>` turns it back into text |
| Links | Select text and paste a URL to turn it into a link |
| Views | ⌘1 Write, ⌘2 Pages, ⌘3 Graph, Esc leaves the graph |
| Pages | ⌥⌘↑ / ⌥⌘↓ previous or next page in the sidebar |
| Command palette | ⌘⇧P, ↑ ↓ or Tab ⇧Tab, Return runs |
| History | ⌘Y shows versions, ⌘⇧S saves a version |
| Daily note | ⌘D |

## Structure

- `app/quelle/`: SwiftUI and AppKit interface.
- `app/kern/`: Rust core `heft-kern`. Reads the vault, typesets pages with Typst, writes PDFs and reads `.docx` templates.
- `app/beispiel/`: example page and example format template.

## Building

Requirements: macOS 26 on Apple Silicon, the Command Line Tools with the macOS 26.5 SDK, and [Rust](https://rustup.rs). Xcode is not needed.

```sh
cd app
HEFT_NICHT_INSTALLIEREN=1 zsh bauen.sh   # builds app/Heft.app
open Heft.app
```

Without `HEFT_NICHT_INSTALLIEREN=1`, `bauen.sh` also copies the app to `/Applications`.

The vault starts at `~/Heft`. Switch it via File > Choose Folder… (⌘⇧O).

## Tests

The app has test modes that run without a visible window in a throwaway folder and write screenshots:

```sh
V=$(mktemp -d); HEFT_TEST=slash HEFT_ROOT=$V HEFT_OUT=$V app/Heft.app/Contents/MacOS/heft
```

Other modes include `sichern`, `suche`, `tabelle`, `verweise`, `graph`, `vorlage`, `tasten`, `palette`, `verlauf`, `diagramm`, `links`, `vorlagen` and `website` (or run `zsh app/test-lauf.sh <mode>`). To run several modes at once, each in its own throwaway folder (needs the `timeout` command):

```sh
cd app
zsh tests.sh $PWD/Heft.app $(mktemp -d) slash suche tabelle graph
```

Test the Rust core with `cd app/kern && cargo test`.

## Status

Heft is a work in progress. Known gaps: no `.docx` export yet, macOS only. Error messages from the Rust core and code comments are still in German.

## License

MIT, see [LICENSE](LICENSE). Anyone may use, modify and share the code.

mermaid.js (MIT) is bundled in `app/ressourcen/`, see [THIRD_PARTY_LICENSES.md](app/THIRD_PARTY_LICENSES.md).
