// HEFT_TEST=code: Skripte erscheinen im Baum und öffnen nur zum Lesen, Bau-Ordner bleiben unsichtbar, Kopieren ohne Zeilennummern.
import AppKit

enum TestlaufCode {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "code" else { return false }
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false }; fflush(stdout) }
        let t = Testlauf(a), m = a.heft, fm = FileManager.default, w = Tresor.wurzel
        try? fm.createDirectory(at: w.appendingPathComponent("POS/node_modules"), withIntermediateDirectories: true)
        try? "print('hallo')\nx = 1\n".write(to: w.appendingPathComponent("POS/lab.py"), atomically: true, encoding: .utf8)
        try? "# Müll\n".write(to: w.appendingPathComponent("POS/node_modules/m.md"), atomically: true, encoding: .utf8)
        m.neuLesen(); await t.warte(0.5)
        pruefe("Skript im Baum", t.suche(m.baum, "lab.py") != nil)
        pruefe("node_modules unsichtbar", t.suche(m.baum, "m") == nil)
        pruefe("Skript ist kein Verweisziel", !Verweise.alle.contains { $0.hasSuffix("lab") })
        if let k = t.suche(m.baum, "lab.py") { m.waehle(k) }
        await t.warte(0.8)
        pruefe("Skript offen", m.code?.lastPathComponent == "lab.py")
        let tv = alle(a.fenster.contentView!)
        pruefe("Ansicht nicht änderbar", tv?.isEditable == false)
        tv?.selectAll(nil); tv?.copy(nil)
        pruefe("Kopie ohne Nummern", NSPasteboard.general.string(forType: .string) == "print('hallo')\nx = 1\n")
        if let s = t.suche(m.baum, "Beispielseite") { m.waehle(s) }
        await t.warte(0.3)
        pruefe("Seite verdrängt Skript", m.code == nil)
        // Code-Block: Sprache raten (nur Einfärben) und Kopierknopf
        let proben: [(String, String?)] = [
            ("def f(x):\n    if x > 1:\n        return x\n    print(x)\n", "python"),
            ("import SwiftUI\nstruct A: View {\n    var body: some View { Text(\"a\") }\n}\nfunc g() -> Int { 1 }\n", "swift"),
            ("const a = 1;\nconsole.log(a);\nconst f = (x) => x + 1;\n", "js"),
            ("SELECT name, alter FROM personen WHERE alter > 3\nORDER BY name;\n", "sql"),
            ("{\"a\": 1, \"b\": [1, 2]}", "json"),
            ("#!/bin/bash\necho hallo\ncd ..\n", "sh"),
            ("Das ist nur ein Satz\nund noch einer\n", nil),
        ]
        pruefe("Sprache erkannt", proben.allSatisfy { Syntax.erkenne($0.0) == $0.1 })
        let kp = w.appendingPathComponent("Kopieren.md")
        try? "# Kopieren\n\nText davor\n\n```\ndef f(x):\n    if x > 1:\n        return x\n    print(x)\n```\n\nDanach\n".write(to: kp, atomically: true, encoding: .utf8)
        m.neuLesen(); m.oeffne(kp); await t.warte(0.8)
        if let ed = t.findeText(a.fenster.contentView!) as? Textansicht {
            let brett = NSPasteboard(name: .init("heft.test")); brett.clearContents()
            Textansicht.kopierBrett = brett
            let s = ed.string as NSString
            ed.setSelectedRange(NSRange(location: s.range(of: "return").location, length: 0)); await t.warte(0.3)
            pruefe("Block erkannt", ed.gestaltung.codebloecke.count == 1)
            let c = ed.gestaltung.codebloecke[0]
            pruefe("Knopf sichtbar mit Cursor im Block", ed.kopierSichtbar(c) && ed.kopierRect(c) != nil)
            if let k = ed.kopierRect(c) { pruefe("Klick auf Knopf kopiert", ed.kopierKlick(NSPoint(x: k.midX, y: k.midY))) }
            pruefe("Kopie ohne Zäune", brett.string(forType: .string) == "def f(x):\n    if x > 1:\n        return x\n    print(x)")
            pruefe("Allgemeine Zwischenablage unberührt", NSPasteboard.general.string(forType: .string) != brett.string(forType: .string))
            ed.setSelectedRange(NSRange(location: 3, length: 0)); await t.warte(0.3)
            pruefe("Cursor draußen: Knopf weg", !ed.kopierSichtbar(c))
            ed.setzeCodeHover(c.location)
            pruefe("Maus darüber: Knopf da", ed.kopierSichtbar(c))
            ed.setSelectedRange(NSRange(location: s.range(of: "return").location, length: 0)); await t.warte(0.4)
            t.bild("codeblock.png")
            ed.setzeCodeHover(nil)
        } else { pruefe("Editor gefunden", false) }
        if let k = t.suche(m.baum, "lab.py") { m.waehle(k) }
        await t.warte(0.6); t.bild("code.png")
        // Löschen: offene Seite mit ungesicherter Änderung in den Papierkorb, nichts wird neu angelegt
        if let s = t.suche(m.baum, "Beispielseite") { m.waehle(s) }
        await t.warte(0.3)
        let pfad = m.seite!; m.textGeaendert(m.text + "\nletzte Zeile")
        if let s = t.suche(m.baum, "Beispielseite"), let weg = m.loeschen(s) {
            pruefe("Papierkorb hat letzte Fassung", (try? String(contentsOf: weg, encoding: .utf8))?.hasSuffix("letzte Zeile") == true)
            try? fm.removeItem(at: weg)
        } else { pruefe("Seite gelöscht", false) }
        await t.warte(1.5)
        pruefe("Datei weg und nicht neu angelegt", !fm.fileExists(atPath: pfad.path) && m.seite == nil)
        pruefe("Baum ohne Seite", t.suche(m.baum, "Beispielseite") == nil)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN"); exit(ok ? 0 : 1)
    }
    static func alle(_ v: NSView) -> OhneNummern? { (v as? OhneNummern) ?? v.subviews.lazy.compactMap { alle($0) }.first }
}
