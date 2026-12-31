// Versionen über /usr/bin/git: Verlauf einer Seite, Zeilenvergleich, "Version sichern", optional automatisch. Heft committet nie von allein, außer der Schalter ist an.
// shortcut: git läuft synchron (log/show einer Datei sind schnell), bei riesigen Repos auf einen Hintergrund-Task umstellen.
import AppKit

struct Version { let hash: String; let pfad: String; let datum: Date; let nachricht: String }

enum Git {
    nonisolated(unsafe) static var extra: [String] = []     // Tests: ["-c","user.name=Test","-c","user.email=test@example.invalid"]
    nonisolated(unsafe) static var autoSekunden = 300.0
    static var frage: (String, String) -> Bool = { t, i in
        let a = NSAlert(); a.messageText = t; a.informativeText = i
        a.addButton(withTitle: T("Anlegen", "Create")); a.addButton(withTitle: T("Abbrechen", "Cancel"))
        return a.runModal() == .alertFirstButtonReturn
    }
    static let autoSchluessel = "autoVersion"
    nonisolated(unsafe) static var autoTest: Bool?          // Tests: nie die echten UserDefaults anfassen
    static var auto: Bool { get { autoTest ?? UserDefaults.standard.bool(forKey: autoSchluessel) } set { UserDefaults.standard.set(newValue, forKey: autoSchluessel) } }

    /// Ohne Command Line Tools würde /usr/bin/git einen Installationsdialog öffnen: darum vorher fragen.
    nonisolated static var verfuegbar: Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select"); p.arguments = ["-p"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }

    @discardableResult
    nonisolated static func lauf(_ args: [String], in dir: URL) -> (status: Int32, out: String) {
        let p = Process(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = extra + ["-c", "core.quotepath=off", "-C", dir.path] + args
        var env = ProcessInfo.processInfo.environment; env["GIT_TERMINAL_PROMPT"] = "0"; env["LC_ALL"] = "C"
        env["GIT_LITERAL_PATHSPECS"] = "1"   // "Was?.md" und "A [1].md" sind Dateinamen, keine Muster
        p.environment = env
        p.standardOutput = o; p.standardError = o
        guard (try? p.run()) != nil else { return (-1, "") }
        let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }

    nonisolated static func istRepo(_ dir: URL) -> Bool { let r = lauf(["rev-parse", "--is-inside-work-tree"], in: dir); return r.status == 0 && r.out.hasPrefix("true") }

    /// Versionen der Datei, neueste zuerst; folgt Umbenennungen (pfad = Pfad in dieser Version, ab Repo-Wurzel).
    nonisolated static func versionen(_ datei: URL) -> [Version] {
        let r = lauf(["log", "--follow", "-z", "--name-status", "--format=%x1e%H%x1f%ct%x1f%s", "--", datei.lastPathComponent], in: datei.deletingLastPathComponent())
        guard r.status == 0 else { return [] }
        var kopie = false   // C = als Kopie einer anderen Seite entstanden: alles davor gehört der anderen
        return r.out.components(separatedBy: "\u{1e}").compactMap { blk in
            if kopie { return nil }
            let z = blk.split(whereSeparator: { $0 == "\0" || $0 == "\n" }).map(String.init)   // -z: sonst schreibt git Namen mit " in Anführungszeichen und Oktalzahlen
            guard let k = z.first else { return nil }
            let f = k.components(separatedBy: "\u{1f}")
            guard f.count == 3, let t = TimeInterval(f[1]), z.count > 2 else { return nil }
            kopie = z[1].hasPrefix("C")
            return Version(hash: f[0], pfad: z[z.count - 1], datum: Date(timeIntervalSince1970: t), nachricht: f[2])
        }
    }

    /// Schließt eine .gitignore die Datei oder den Ordner aus? (check-ignore bricht mit GIT_LITERAL_PATHSPECS ab, nimmt Namen aber ohnehin wörtlich.)
    nonisolated static func ignoriert(_ u: URL) -> Bool { lauf(["--no-literal-pathspecs", "check-ignore", "-q", "--", "./" + u.lastPathComponent], in: u.deletingLastPathComponent()).status == 0 }

    nonisolated static func inhalt(_ v: Version, bei datei: URL) -> String? {
        let r = lauf(["show", "\(v.hash):\(v.pfad)"], in: datei.deletingLastPathComponent())
        return r.status == 0 ? r.out : nil
    }

    // MARK: Vergleich

    enum Art { case gleich, weg, neu, luecke }
    struct Zeile: Identifiable { let id: Int; let art: Art; let text: String }

    /// Zeilenvergleich alt -> neu; unveränderte Zeilen nur zwei rund um eine Änderung, sonst "…".
    nonisolated static func vergleich(alt: String, neu: String) -> [Zeile] {
        func zeilen(_ s: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: "\n") }
        let a = zeilen(alt), n = zeilen(neu)
        let d = n.difference(from: a)
        var weg = Set<Int>(), dazu = Set<Int>()
        for c in d { switch c { case .remove(let o, _, _): weg.insert(o); case .insert(let o, _, _): dazu.insert(o) } }
        var roh: [(Art, String)] = []
        var i = 0, j = 0
        while i < a.count || j < n.count {
            if i < a.count, weg.contains(i) { roh.append((.weg, a[i])); i += 1 }
            else if j < n.count, dazu.contains(j) { roh.append((.neu, n[j])); j += 1 }
            else { roh.append((.gleich, i < a.count ? a[i] : n[j])); i += 1; j += 1 }
        }
        var out: [Zeile] = []
        var luecke = false
        for (k, z) in roh.enumerated() {
            let nah = roh[max(0, k - 2)...min(roh.count - 1, k + 2)].contains { $0.0 != .gleich }
            if z.0 == .gleich && !nah { if !luecke { out.append(Zeile(id: out.count, art: .luecke, text: "…")); luecke = true }; continue }
            luecke = false; out.append(Zeile(id: out.count, art: z.0, text: z.1))
        }
        return out
    }

    // MARK: Sichern

    /// Warum gerade nicht gesichert werden darf: offener Merge/Rebase/Konflikt (Konfliktzeichen kämen in die Version) oder kein Branch (die Version wäre kaum wiederzufinden). nil = geht.
    nonisolated static func sperre(_ wurzel: URL) -> String? {
        let gd = URL(fileURLWithPath: lauf(["rev-parse", "--absolute-git-dir"], in: wurzel).out.trimmingCharacters(in: .newlines))
        let offen = ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"].contains { FileManager.default.fileExists(atPath: gd.appendingPathComponent($0).path) }
        if offen || !lauf(["ls-files", "-u"], in: wurzel).out.isEmpty { return T("Nicht gesichert: In Git ist noch ein Merge, Rebase oder Konflikt offen.", "Not saved: a merge, rebase or conflict is still open in Git.") }
        if lauf(["symbolic-ref", "-q", "HEAD"], in: wurzel).status != 0 { return T("Nicht gesichert: In Git ist ein alter Stand geöffnet, kein Branch.", "Not saved: Git has an old version checked out, not a branch.") }
        return nil
    }

    /// Ordner mit eigenem Git unter `wurzel`: von ihnen merkt sich Git nur einen Verweis, nie den Inhalt.
    nonisolated static func eigene(_ wurzel: URL) -> [String] {
        lauf(["ls-files", "-s", "-z"], in: wurzel).out.split(separator: "\0").filter { $0.hasPrefix("160000 ") }.compactMap { $0.split(separator: "\t", maxSplits: 1).last.map { ($0 as Substring).split(separator: "/").last.map(String.init) ?? String($0) } }
    }

    /// Commit im Ordner (nur dessen Dateien werden vorgemerkt). `text` ist die Meldung; `ok` ist falsch, wenn etwas schiefging oder die offene Seite nicht dabei ist.
    nonisolated static func sichere(_ wurzel: URL, offen: URL? = nil) -> (ok: Bool, text: String) {
        if let s = sperre(wurzel) { return (false, s) }
        let v = lauf(["add", "-A", "--", "."], in: wurzel)
        if v.status != 0, ignoriert(wurzel) { return (false, T("Nicht gesichert: Eine .gitignore schließt diesen Tresor aus.", "Not saved: a .gitignore excludes this vault.")) }   // erst nach dem Fehler: mit eigenem Git darf der Tresor in einem ignorierten Ordner liegen
        guard v.status == 0 else { return (false, T("Nicht gesichert, Git konnte die Dateien nicht vormerken: ", "Not saved, Git could not stage the files: ") + (v.out.split(separator: "\n").first.map(String.init) ?? "")) }
        let r = commit(wurzel)
        func oben(_ d: URL) -> String { lauf(["rev-parse", "--show-toplevel"], in: d).out.trimmingCharacters(in: .newlines) }
        if r.ok, let o = offen?.deletingLastPathComponent(), case let innen = oben(o), innen != oben(wurzel) {
            if innen.isEmpty { return (false, T("Diese Seite liegt außerhalb des Tresors und ist nicht gesichert. Übriges: ", "This page is outside the vault and is not saved. Everything else: ") + r.text) }
            let n = URL(fileURLWithPath: innen).lastPathComponent
            return (false, T("Diese Seite ist nicht gesichert: „\(n)“ hat ein eigenes Git. Übriges: ", "This page is not saved: “\(n)” has its own Git. Everything else: ") + r.text)
        }
        if r.ok, let offen, ignoriert(offen) { return (false, T("Diese Seite ist nicht gesichert: Eine .gitignore schließt sie aus. Übriges: ", "This page is not saved: a .gitignore excludes it. Everything else: ") + r.text) }
        let e = eigene(wurzel)
        guard r.ok, !e.isEmpty else { return r }
        let namen = e.prefix(3).joined(separator: ", ") + (e.count > 3 ? T(" und \(e.count - 3) weitere", " and \(e.count - 3) more") : "")
        return (true, r.text + T(" Nicht dabei, weil eigenes Git: ", " Not included, they have their own Git: ") + namen + ".")
    }

    nonisolated private static func commit(_ wurzel: URL) -> (ok: Bool, text: String) {
        // Offene Änderungen in Ordnern mit eigenem Git zählen nicht: der Commit hier könnte sie nicht aufnehmen und schlüge fehl
        if lauf(["status", "--porcelain", "--ignore-submodules=dirty", "--", "."], in: wurzel).out.isEmpty { return (true, T("Keine Änderungen zu sichern.", "No changes to save.")) }
        var args: [String] = []
        if lauf(["config", "user.email"], in: wurzel).out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { args = ["-c", "user.name=Heft", "-c", "user.email=heft@localhost"] }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        let r = lauf(args + ["commit", "-q", "-m", "Heft: " + f.string(from: Date()), "--", "."], in: wurzel)   // "-- .": außerhalb Vorgemerktes bleibt vorgemerkt
        return r.status == 0 ? (true, T("Version gesichert.", "Version saved.")) : (false, T("Version nicht gesichert: ", "Version not saved: ") + r.out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    nonisolated static var fehlt: String { T("Git fehlt: Command Line Tools installieren (xcode-select --install).", "Git is missing: install the Command Line Tools (xcode-select --install).") }

    /// ⌘⇧S: erst Seite sichern, kein Repo = Rückfrage.
    static func versionSichern(_ h: Heft) {
        h.sichern()
        guard verfuegbar else { h.meldung = fehlt; return }
        let w = Tresor.wurzel
        if !istRepo(w) {
            guard frage(T("Git-Repo anlegen?", "Create a Git repository?"), T("Dieser Ordner ist noch kein Git-Repo. Heft legt eines an, damit Versionen möglich sind.", "This folder is not a Git repository yet. Heft creates one so versions are possible.")) else { return }
            guard lauf(["init", "-q"], in: w).status == 0 else { h.meldung = T("git init ist fehlgeschlagen.", "git init failed."); return }
        }
        h.meldung = sichere(w, offen: h.seite).text
    }

    // MARK: Automatisch

    private static var timer: Timer?
    /// Nach jeder Änderung: 5 min Ruhe, dann Commit (nur in einem Repo, nur bei Änderungen). Still nur, wenn alles gesichert ist.
    static func planeAuto(_ h: Heft) {
        timer?.invalidate(); timer = nil
        guard auto else { return }
        timer = Timer.scheduledTimer(withTimeInterval: autoSekunden, repeats: false) { [weak h] _ in MainActor.assumeIsolated {
            guard let h, auto else { return }
            h.sichern()
            let w = Tresor.wurzel, offen = h.seite
            Task.detached {
                let r = !verfuegbar ? (ok: false, text: fehlt)
                    : !istRepo(w) ? (ok: false, text: T("Nicht automatisch gesichert: Der Ordner ist noch kein Git-Repo. ⌘⇧S legt eines an.", "Not saved automatically: the folder is not a Git repository yet. ⌘⇧S creates one."))
                    : sichere(w, offen: offen)
                if !r.ok { await MainActor.run { h.meldung = r.text } }
            }
        } }
    }
}
