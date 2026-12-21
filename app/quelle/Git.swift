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
        p.environment = env
        p.standardOutput = o; p.standardError = o
        guard (try? p.run()) != nil else { return (-1, "") }
        let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }

    nonisolated static func istRepo(_ dir: URL) -> Bool { let r = lauf(["rev-parse", "--is-inside-work-tree"], in: dir); return r.status == 0 && r.out.hasPrefix("true") }

    /// Versionen der Datei, neueste zuerst; folgt Umbenennungen (pfad = Pfad in dieser Version, ab Repo-Wurzel).
    nonisolated static func versionen(_ datei: URL) -> [Version] {
        let r = lauf(["log", "--follow", "--name-only", "--format=%x1e%H%x1f%ct%x1f%s", "--", datei.lastPathComponent], in: datei.deletingLastPathComponent())
        guard r.status == 0 else { return [] }
        return r.out.components(separatedBy: "\u{1e}").compactMap { blk in
            let z = blk.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let k = z.first else { return nil }
            let f = k.components(separatedBy: "\u{1f}")
            guard f.count == 3, let t = TimeInterval(f[1]), z.count > 1 else { return nil }
            return Version(hash: f[0], pfad: z[1], datum: Date(timeIntervalSince1970: t), nachricht: f[2])
        }
    }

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

    /// Commit im Ordner (nur dessen Dateien werden vorgemerkt). Gibt die Meldung für den Nutzer zurück.
    nonisolated static func sichere(_ wurzel: URL) -> String {
        guard lauf(["add", "-A", "--", "."], in: wurzel).status == 0 else { return T("Git konnte die Dateien nicht vormerken.", "Git could not stage the files.") }
        if lauf(["status", "--porcelain", "--", "."], in: wurzel).out.isEmpty { return T("Keine Änderungen zu sichern.", "No changes to save.") }
        var args: [String] = []
        if lauf(["config", "user.email"], in: wurzel).out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { args = ["-c", "user.name=Heft", "-c", "user.email=heft@localhost"] }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
        let r = lauf(args + ["commit", "-q", "-m", "Heft: " + f.string(from: Date())], in: wurzel)
        return r.status == 0 ? T("Version gesichert.", "Version saved.") : T("Version nicht gesichert: ", "Version not saved: ") + r.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ⌘⇧S: erst Seite sichern, kein Repo = Rückfrage.
    static func versionSichern(_ h: Heft) {
        h.sichern()
        guard verfuegbar else { h.meldung = T("Git fehlt: Command Line Tools installieren (xcode-select --install).", "Git is missing: install the Command Line Tools (xcode-select --install)."); return }
        let w = Tresor.wurzel
        if !istRepo(w) {
            guard frage(T("Git-Repo anlegen?", "Create a Git repository?"), T("Dieser Ordner ist noch kein Git-Repo. Heft legt eines an, damit Versionen möglich sind.", "This folder is not a Git repository yet. Heft creates one so versions are possible.")) else { return }
            guard lauf(["init", "-q"], in: w).status == 0 else { h.meldung = T("git init ist fehlgeschlagen.", "git init failed."); return }
        }
        h.meldung = sichere(w)
    }

    // MARK: Automatisch

    private static var timer: Timer?
    /// Nach jeder Änderung: 5 min Ruhe, dann Commit (nur in einem Repo, nur bei Änderungen).
    static func planeAuto(_ h: Heft) {
        timer?.invalidate(); timer = nil
        guard auto else { return }
        timer = Timer.scheduledTimer(withTimeInterval: autoSekunden, repeats: false) { [weak h] _ in MainActor.assumeIsolated {
            guard let h, auto else { return }
            h.sichern()
            let w = Tresor.wurzel
            Task.detached { if verfuegbar, istRepo(w) { _ = sichere(w) } }
        } }
    }
}
