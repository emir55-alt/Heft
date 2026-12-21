// HEFT_TEST=gross (HEFT_ROOT = großer Wegwerf-Tresor): misst Laden, Öffnen, Graph mit vielen Seiten. Nur Zahlen, kein Urteil.
import AppKit

enum TestlaufGross {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "gross" else { return false }
        let t = Testlauf(a), m = a.heft
        func ms(_ f: () -> Void) -> Double { let t0 = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - t0) * 1000 }
        await t.warte(1)
        print(String(format: "gross: Ordner neu lesen %.1f ms", ms { m.neuLesen() }))
        var b: [Knoten] = []
        print(String(format: "gross:   davon Tresor.lies %.1f ms", ms { b = Tresor.lies() }))
        print(String(format: "gross:   davon Verweise.laden %.1f ms", ms { _ = Verweise.laden(b) }))
        if let k = t.suche(m.baum, "Seite 0007") { print(String(format: "gross: Seite öffnen %.1f ms", ms { m.waehle(k) })) }
        await t.warte(0.5)
        let t0 = CACurrentMediaTime(); await m.graph.lade(wurzel: Tresor.wurzel)
        print(String(format: "gross: Graph laden %.0f ms, %d Punkte, %d Linien", (CACurrentMediaTime() - t0) * 1000, m.graph.knoten.count, m.graph.kanten.count))
        print(String(format: "gross: ein Layout-Schritt %.1f ms (3 pro Bild)", ms { m.graph.schritt() }))
        m.modus = .graph
        await t.warte(3)
        print("gross: fertig"); fflush(stdout)
        await t.warte(4)
        exit(0)
    }
}
