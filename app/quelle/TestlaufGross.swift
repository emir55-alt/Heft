// HEFT_TEST=gross (HEFT_ROOT = großer Wegwerf-Tresor): misst Laden, Öffnen, Graph mit vielen Seiten. Nur Zahlen, kein Urteil.
import AppKit
import SwiftUI

enum TestlaufGross {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "gross" else { return false }
        let t = Testlauf(a), m = a.heft
        func ms(_ f: () -> Void) -> Double { let t0 = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - t0) * 1000 }
        await t.warte(1)
        print(String(format: "gross: Ordner neu lesen %.1f ms", ms { m.neuLesen() }))
        var b: [Knoten] = []
        print(String(format: "gross:   davon Tresor.lies %.1f ms", ms { b = Tresor.lies() }))
        print(String(format: "gross:   davon Verweise.liste %.1f ms", ms { _ = Verweise.liste(b, Tresor.wurzel) }))
        await ruckler(a, t)
        let t0 = CACurrentMediaTime(); await m.graph.lade(wurzel: Tresor.wurzel)
        print(String(format: "gross: Graph laden %.0f ms, %d Punkte, %d Linien", (CACurrentMediaTime() - t0) * 1000, m.graph.knoten.count, m.graph.kanten.count))
        print(String(format: "gross: ein Layout-Schritt %.1f ms (3 pro Bild)", ms { m.graph.schritt() }))
        m.modus = .graph
        await t.warte(3)
        print("gross: fertig"); fflush(stdout)
        await t.warte(4)
        exit(0)
    }

    /// Bedienen wie von Hand auf der größten Seite: wie lange steht der Hauptthread je Aktion (längste Lücke, Anteil belegt)?
    private static func ruckler(_ a: App, _ t: Testlauf) async {
        let m = a.heft
        func alle(_ ks: [Knoten]) -> [Knoten] { ks.flatMap { $0.ordner ? alle($0.kinder) : ($0.code ? [] : [$0]) } }
        func groesse(_ k: Knoten) -> Int { (try? k.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        let seiten = alle(m.baum).sorted { groesse($0) > groesse($1) }
        guard seiten.count > 2 else { return }
        print("gross: Maßstab \(a.fenster.backingScaleFactor), größte Seite \(groesse(seiten[0]) / 1000) kB")
        // Arbeit des Hauptthreads je Durchlauf in CPU-Zeit: über 8,3 ms fällt bei 120 Hz ein Bild aus. CPU-Zeit statt Uhr, damit andere Programme die Messung nicht verfälschen.
        // HEFT_NUR="-> Seiten;-> Schreiben": nur diese Aktionen, sechs Runden, zum Profilieren mit `sample`
        let nur = ProcessInfo.processInfo.environment["HEFT_NUR"]?.components(separatedBy: ";")
        // Instruktionen des ganzen Prozesses: unabhängig von Takt und Kernwahl, zum Vergleich zweier Stände auf einem beschäftigten Mac
        func befehle() -> Double {
            var i = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
            return Double(i.ri_instructions) / 1e6
        }
        func miss(_ n: String, _ dauer: Double = 1.2, _ f: () -> Void) async {
            if nur?.contains(n) ?? true { await einmal(n, dauer, f) }
        }
        func einmal(_ n: String, _ dauer: Double, _ f: () -> Void) async {
            print("beginnt \(n)"); fflush(stdout)
            var start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), max = 0.0, summe = 0.0, zuLang = 0, laeufe = 0
            let bef = befehle()
            let b = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, .max) { _, art in
                let j = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                if art == .beforeWaiting { let d = Double(j - start) / 1e6; summe += d; laeufe += 1; if d > max { max = d }; if d > 8.3 { zuLang += 1 } }
                start = j
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), b, .commonModes)
            f()
            await t.warte(dauer); CFRunLoopRemoveObserver(CFRunLoopGetMain(), b, .commonModes)
            print(String(format: "ruckler %@: längste Arbeit %5.1f ms, %3d von %3d Durchläufen über 8,3 ms, zusammen %4.0f ms CPU, %5.0f Mio. Befehle", n.padding(toLength: 18, withPad: " ", startingAt: 0), max, zuLang, laeufe, summe, befehle() - bef))
        }
        func ms(_ f: () -> Void) -> Double { let t0 = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - t0) * 1000 }
        if nur != nil { m.waehle(seiten[0]); await t.warte(1) }
        for _ in 0..<(nur == nil ? 1 : 6) {
        await miss("große Seite") { m.waehle(seiten[0]) }
        await miss("Ruhe") {}
        if let tv = t.findeText(a.fenster.contentView!), let s = tv.enclosingScrollView {
            await miss("Rollen") { Bewegung.takte(1, { z in s.contentView.scroll(to: NSPoint(x: 0, y: z * 4000)); s.reflectScrolledClipView(s.contentView) }) }
            s.contentView.scroll(to: .zero); tv.window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: min(400, (tv.string as NSString).length), length: 0))
            var n = 0
            await miss("Tippen, Sichern", 3) { Bewegung.takte(1, { z in if Int(z * 20) > n { n += 1; tv.insertText("x", replacementRange: tv.selectedRange()) } }) }
        }
        if let o = m.baum.first(where: { $0.ordner }) {
            await miss("Fach auf/zu") { m.waehle(o); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { m.fachOffen = nil } }
            await miss("Blatt auf/zu") { m.neueSeite(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { m.blattZu() } }
        }
        await miss("-> Seiten") { withAnimation(Bewegung.gleit) { m.modus = .seiten } }
        await t.warte(1.5)
        await miss("-> Schreiben") { withAnimation(Bewegung.gleit) { m.modus = .schreiben } }
        await miss("-> Graph") { withAnimation(Bewegung.gleit) { m.modus = .graph } }
        await miss("Graph Ruhe") {}
        await miss("Graph zoomen") { Bewegung.takte(1, { z in m.graph.zoome(z < 0.5 ? 1.02 : 0.98, um: CGPoint(x: 400, y: 300)) }) }
        await miss("Graph -> Schreiben") { withAnimation(Bewegung.gleit) { m.modus = .schreiben } }
        if nur == nil, let o = ProcessInfo.processInfo.environment["HEFT_OUT"], let c = Wipe.schnappschuss(a.fenster) { try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: o + "/abbild.png")) }
        await miss("hell/dunkel") { UI.s.setze(hell: !UI.s.hell, fenster: a.fenster, animiert: true) }
        await miss("dunkel/hell") { UI.s.setze(hell: !UI.s.hell, fenster: a.fenster, animiert: true) }
        await miss("andere Seite") { m.waehle(seiten[1]) }
        await miss("kleine Seite") { m.waehle(seiten[seiten.count / 2]) }
        }
        if nur != nil { exit(0) }
    }
}
