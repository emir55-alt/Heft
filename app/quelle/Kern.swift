// Ruft heft-kern auf: Dauerprozesse ("dienst", Aufträge zeilenweise per stdin), bei Fehlern Einzelaufruf.
import Foundation

enum Kern {
    nonisolated static var programm: URL {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("heft-kern")
    }
    /// Setzen dauert bei langen Seiten; Graph, Verweise und Code sollen nicht dahinter warten.
    private nonisolated static let setzer = Dienst(), leser = Dienst()

    nonisolated static func rufe(_ args: [String]) -> [String: Any] {
        (["graph", "verweise", "code"].contains(args.first) ? leser : setzer).rufe(args)
    }
}

private nonisolated final class Dienst: @unchecked Sendable {   // alles Veränderliche nur unter `sperre`
    private var dienst: (p: Process, ein: FileHandle, aus: FileHandle, wurzel: String)?
    private var puffer = Data()
    private var auftrag = 0
    private let sperre = NSLock()

    func rufe(_ args: [String]) -> [String: Any] {
        sperre.lock(); defer { sperre.unlock() }
        auftrag += 1
        // Der Setzer hält nach langen Seiten einige 100 MB: nach zwei Minuten Ruhe gehen sie zurück ans System
        defer { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 120) { [self, auftrag] in
            sperre.lock(); defer { sperre.unlock() }
            if auftrag == self.auftrag { beendeDienst() }
        } }
        if let r = ueberDienst(args) { return r }
        beendeDienst() // tot oder hängt: nächster Versuch startet neu, dieser fällt auf den Einzelaufruf zurück
        return einzeln(args)
    }

    private func beendeDienst() {
        dienst?.p.terminate(); dienst = nil; puffer = Data()
    }

    /// Der Kern kennt die Einstellung der App nicht: ohne HEFT_ROOT suchte er Vorlagen in ~/Heft statt im offenen Tresor.
    private static func umgebung(_ wurzel: String) -> [String: String] { ProcessInfo.processInfo.environment.merging(["HEFT_ROOT": wurzel]) { $1 } }

    private func starte(_ wurzel: String) -> Bool {
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = Kern.programm
        p.arguments = ["dienst"]; p.environment = Self.umgebung(wurzel)
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        dienst = (p, i.fileHandleForWriting, o.fileHandleForReading, wurzel)
        puffer = Data()
        return true
    }

    private func ueberDienst(_ args: [String]) -> [String: Any]? {
        guard args.count >= 3 else { return nil }
        let wurzel = Tresor.wurzel.path
        if dienst == nil || !dienst!.p.isRunning || dienst!.wurzel != wurzel { beendeDienst(); guard starte(wurzel) else { return nil } }
        var job: [String: Any] = ["cmd": args[0], "md": args[1], "out": args[2], "en": UI.s.englisch]
        if args.count == 5, args[3] == "--text" { job["text"] = args[4] }
        guard var d = try? JSONSerialization.data(withJSONObject: job) else { return nil }
        d.append(10)
        guard (try? dienst!.ein.write(contentsOf: d)) != nil else { return nil }
        while !puffer.contains(10) {
            let n = dienst!.aus.availableData // blockiert bis Daten da sind, leer bei EOF
            guard !n.isEmpty else { return nil }
            puffer.append(n)
        }
        let i = puffer.firstIndex(of: 10)!
        let zeile = puffer.subdata(in: puffer.startIndex..<i)
        puffer.removeSubrange(puffer.startIndex...i)
        return (try? JSONSerialization.jsonObject(with: zeile)) as? [String: Any]
    }

    private func einzeln(_ args: [String]) -> [String: Any] {
        let p = Process()
        p.executableURL = Kern.programm
        p.arguments = args; p.environment = Self.umgebung(Tresor.wurzel.path).merging(["HEFT_EN": UI.s.englisch ? "1" : "0"]) { $1 }
        let o = Pipe()
        p.standardOutput = o
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return ["ok": false, "error": T("heft-kern lässt sich nicht starten: ", "heft-kern cannot be started: ") + error.localizedDescription] }
        let daten = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (try? JSONSerialization.jsonObject(with: daten) as? [String: Any]) ?? ["ok": false, "error": T("Keine Antwort vom Kern.", "No answer from the core.")]
    }
}
