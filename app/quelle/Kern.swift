// Ruft heft-kern auf: ein Dauerprozess ("dienst", Aufträge zeilenweise per stdin), bei Fehlern Einzelaufruf.
import Foundation

enum Kern {
    nonisolated static var programm: URL {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("heft-kern")
    }

    private nonisolated(unsafe) static var dienst: (p: Process, ein: FileHandle, aus: FileHandle)?
    private nonisolated(unsafe) static var puffer = Data()
    private nonisolated static let sperre = NSLock()

    nonisolated static func rufe(_ args: [String]) -> [String: Any] {
        sperre.lock(); defer { sperre.unlock() }
        if let r = ueberDienst(args) { return r }
        beendeDienst() // tot oder hängt: nächster Versuch startet neu, dieser fällt auf den Einzelaufruf zurück
        return einzeln(args)
    }

    private nonisolated static func beendeDienst() {
        dienst?.p.terminate(); dienst = nil; puffer = Data()
    }

    private nonisolated static func starte() -> Bool {
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = programm
        p.arguments = ["dienst"]
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        dienst = (p, i.fileHandleForWriting, o.fileHandleForReading)
        puffer = Data()
        return true
    }

    private nonisolated static func ueberDienst(_ args: [String]) -> [String: Any]? {
        guard args.count >= 3 else { return nil }
        if dienst == nil || !dienst!.p.isRunning { beendeDienst(); guard starte() else { return nil } }
        var job: [String: Any] = ["cmd": args[0], "md": args[1], "out": args[2]]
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

    private nonisolated static func einzeln(_ args: [String]) -> [String: Any] {
        let p = Process()
        p.executableURL = programm
        p.arguments = args
        let o = Pipe()
        p.standardOutput = o
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return ["ok": false, "error": T("heft-kern lässt sich nicht starten: ", "heft-kern cannot be started: ") + error.localizedDescription] }
        let daten = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (try? JSONSerialization.jsonObject(with: daten) as? [String: Any]) ?? ["ok": false, "error": T("Keine Antwort vom Kern.", "No answer from the core.")]
    }
}
