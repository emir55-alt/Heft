<p align="center">
  <img src="bilder/banner.svg" width="100%" alt="Heft. A grumpy blue raven with a pen nib for a beak writes Markdown, which turns into a finished A4 page.">
</p>

<p align="center">
  <b>A native Markdown editor for macOS that hands in clean PDFs.</b><br>
  Type on the left, watch the finished A4 page on the right.
</p>

<p align="center">
  <a href="https://github.com/emir55-alt/Heft/releases/latest"><b>Download for macOS</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#performance">Performance</a> ·
  <a href="#keyboard">Keyboard</a> ·
  <a href="CONTRIBUTING.md">Contribute</a><br>
  <sub>Free, MIT licensed, macOS 26 on Apple Silicon. Swift and Rust, no Electron.</sub>
</p>

<p align="center">
  <a href="bilder/heft.mp4"><img src="bilder/film.png" width="100%" alt="Watch Heft in 29 seconds: type Markdown, insert a table with the slash menu, save the A4 page as a PDF, search with Command K, fly through the graph"></a>
  <br><sub>29 seconds, with sound. Nobody talks.</sub>
</p>

The page on the right is typeset by [Typst](https://typst.app) every time you pause. What you see there is the PDF you hand in.

*Heft* is German for exercise book. The raven came with it. It has opinions about Word.

## Install

1. Download `Heft-0.3.zip` from the [latest release](https://github.com/emir55-alt/Heft/releases/latest), unzip it and move **Heft** to Applications.
2. Open it once. macOS will refuse, because the app is not notarized by Apple.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Needs macOS 26 on Apple Silicon. If you'd rather not trust a stranger's zip, [build it yourself](#build-it-yourself). The raven respects that.

Your notes live in `~/Heft`. Pick another folder with ⌘⇧O, an existing Obsidian vault included: it's just Markdown.

### Is it for you?

**Yes**, if you write on a Mac, want plain files, and something has to come out as a proper PDF: homework, lab reports, a letter.

**Not yet**, if you need one of these. Heft doesn't have them:

- an iPhone, Windows or web version
- built-in sync or several people in one page (a folder in Git or iCloud Drive is up to you)
- plugins, footnotes or `.docx` export

## What it does

### Writes like Notion

Markdown markers disappear while you type. `/` opens the menu for headings, tasks, tables, images, code, math, callouts and toggles. Every table row and column has a handle to drag, duplicate or delete it, and columns can be aligned.

| Type `/` | Grab a handle |
|---|---|
| ![The slash menu with all block types](bilder/slash.png) | ![A table with handles on its rows and columns](bilder/tabelle.png) |

### Hands in like Word, minus Word

One click saves the PDF: justified, hyphenated, with page numbers, and a header if you set one. Click **Default** under the title to set font, margins and line spacing for the folder. Does your teacher or boss insist on a Word template? Import the `.docx` and Heft copies its formatting.

| The page, live | ⌘K finds it |
|---|---|
| ![The finished A4 page next to the text](bilder/seiten.png) | ![Search across all pages](bilder/suche.png) |

### Keeps your files yours

Every page is a `.md` file, every folder is a subject or project. No account, no cloud, no telemetry, no custom format. Delete Heft and your notes don't notice.

The sidebar shows your subjects, and one click opens a subject's pages. ⌘N asks for a title and tells you which folder the page lands in before it exists. ⌃⌘S hides the sidebar when you only want the text.

| One subject at a time | A new page says where it goes |
|---|---|
| ![The sidebar with the pages of one subject](bilder/fach.png) | ![The sheet for a new page with its title, subject and file path](bilder/neu.png) |

### Shows how it all connects

Link pages with `[[Page]]`. Rename one and every link follows. The graph shows your notes as a galaxy you can hover, drag and zoom.

![The graph: linked notes as a galaxy](bilder/graph.png)

### And the rest

- **Math** with `$…$` and `$$…$$` in LaTeX syntax, **Mermaid diagrams**, and code blocks with syntax colors. All rendered offline.
- **History** per page with line diff and restore, on top of Git (⌘Y).
- **Templates and daily notes** (⌘D) and a **command palette** (⌘⇧P).
- **Website export**: the whole folder as static HTML, without JavaScript.
- **Terminal**: `heft <page>`, `heft neu "Title"` for a new page, `heft suche "text"` to search, plus `heft://` links. Set it up once with **File > Install Terminal Command**.
- **JSON output** from `Heft.app/Contents/MacOS/heft-kern`, so scripts and AI assistants can read your notes.
- English and German, light and dark, up to 120 Hz.

## Performance

With a page open and nobody typing, Heft uses about **0.3% CPU and 37 MB** of memory. Right after typesetting a PDF and flying through the graph it is about 390 MB. More than half of that is Typst, which quits after two minutes without work. The turning graph is the expensive part for the CPU, at around 18% of one core.

The raven doesn't wait. Longest single pause during each action, version 0.2 against 0.3:

| | 0.2 | 0.3 |
|---|---|---|
| Open a 1 MB note | 953 ms | **40 ms** |
| Type in it | 75 ms | **22 ms** |
| Scroll through it | 72 ms | **16 ms** |
| Open a 250 kB note | 236 ms | **35 ms** |
| Switch from Write to Pages | 198 ms | **35 ms** |
| Graph with 2,000 pages | 8.9 ms | **3.3 ms** |

- **Live page:** setting an edited 269-page document again takes about 90 ms. It used to take 1.5 s.
- **Memory:** 300 MB instead of 858 MB for the app itself in a test run with 300 pages, Typst not counted.
- **Battery:** the graph slows down when nothing moves and stops when you switch to another app.

Measured on an M5 MacBook on battery. The table compares both versions side by side, median of several rounds; the idle numbers come from a folder with 46 short pages. Not tested on an M1 yet. To keep up with a 120 Hz screen, a pause has to stay under 8.3 ms. Only the graph manages that so far, everything else in the table still drops a few frames.

## Keyboard

| Keys | What happens |
|---|---|
| `/` or `[[` | Insert a block or a link |
| ⌘N | New page |
| ⌘E | Save the PDF |
| ⌘K | Search |
| ⌘⇧P | Command palette |
| ⌘1 ⌘2 ⌘3 | Write, Pages, Graph |
| ⌘D | Today's daily note |
| ⌘Y, ⌘⇧S | Show versions, save a version |

<details>
<summary>All the others</summary>

| Where | Keys |
|---|---|
| Files | ⌘⇧N new folder, ⌘⇧O choose the notes folder, ⌘O open a Word template |
| Text | ⌘B bold, ⌘I italic, ⌘F find in the page |
| Window | ⌃⌘S sidebar, ⌘G graph on and off |
| Menus | ↑ ↓ or Tab ⇧Tab to pick, Return to insert, Esc to close |
| Search | ↑ ↓ or Tab ⇧Tab, Return opens |
| Tables | Tab ⇧Tab, arrow keys between cells (← → at the cell edge), Return goes down, Esc leaves |
| Title | Return or ↓ jumps into the text, ↑ in the first line jumps back |
| Tasks | ⌘Return checks or unchecks the task under the cursor |
| Quotes | `"` + Space starts a quote, Return leaves it, ⇧Return adds a line inside, Backspace after `>` turns it back into text |
| Links | Select text and paste a URL to turn it into a link |
| Graph | Esc leaves it |
| Pages | ⌥⌘↑ / ⌥⌘↓ previous or next page in the sidebar |

</details>

## Good to know

- **It's version 0.3.** Keep your notes in Git or a backup, as you would with any young editor.
- **Hyphenation is German by default.** For English pages, click **Default** under the page title and change any setting. That puts a `formatvorlage.toml` in the folder. Set `sprache = "en"` and `region = "US"` in it.
- **The default font is Calibri**, which comes with Microsoft Word. Without it, Heft uses Helvetica Neue. The raven calls this an upgrade.
- **Heft brings a German example folder** called `Deutsch`. Version 0.3 also puts it into a folder that already has notes. The next version only does that when the folder is empty.
- **Some corners are still German only:** the terminal commands and their messages, errors from the core, the keys in `formatvorlage.toml`, and the code comments.

Found a bug? [Open an issue](https://github.com/emir55-alt/Heft/issues/new/choose). A short Markdown sample that breaks it helps the most. Want to fix it yourself? [CONTRIBUTING.md](CONTRIBUTING.md) is one page long.

## Build it yourself

You need macOS 26 on Apple Silicon, the Command Line Tools with the macOS 26.5 SDK, and [Rust](https://rustup.rs). No Xcode.

```sh
git clone https://github.com/emir55-alt/Heft.git
cd Heft/app
HEFT_NICHT_INSTALLIEREN=1 zsh bauen.sh   # builds app/Heft.app
open Heft.app
```

Without `HEFT_NICHT_INSTALLIEREN=1` the script also copies the app to `/Applications`.

<details>
<summary>Code layout and tests</summary>

- `app/quelle/`: the interface, SwiftUI and AppKit.
- `app/kern/`: the Rust core `heft-kern`. It reads the vault, typesets with Typst, writes PDFs and reads `.docx` templates.
- `app/beispiel/`: an example page and an example format template.

Rust tests: `cd app/kern && cargo test`.

The app has test modes that run without a visible window in a throwaway folder and write screenshots:

```sh
cd app
zsh test-lauf.sh slash                                              # one mode
zsh tests.sh $PWD/Heft.app $(mktemp -d) slash suche tabelle graph   # several at once, needs `timeout`
```

More modes: `sichern`, `verweise`, `vorlage`, `tasten`, `palette`, `verlauf`, `diagramm`, `links`, `vorlagen`, `website`, `leiste`, `fehler`.

</details>

## License

[MIT](LICENSE). Heft bundles mermaid.js (MIT), see [THIRD_PARTY_LICENSES.md](app/THIRD_PARTY_LICENSES.md). The licences of all Rust crates ship inside the app.
