// HEFT_TEST=hell: Hellmodus setzen, hell.png und hell-seiten.png schreiben; dazu Zwischenbilder der Bewegungen
// (ordner-1..3.png, suche-auf-1..4.png) und Wegwerf-Prüfungen. Immer mit HEFT_ROOT=$(mktemp -d) starten.
import AppKit
import SwiftUI

enum TestlaufHell {
    static func versuche(_ a: App) async -> Bool {
        guard ProcessInfo.processInfo.environment["HEFT_TEST"] == "hell" else { return false }
        let t = Testlauf(a)
        await t.warte(0.8)
        var ok = true
        func pruefe(_ s: String, _ b: Bool) { print((b ? "OK    " : "FEHLER ") + s); if !b { ok = false } }
        guard let k = t.suche(a.heft.baum, "Beispielseite") else { print("FEHLER keine Seite"); exit(1) }
        // Ordner einrasten: Zwischenbilder
        let ordner = a.heft.baum.first { $0.ordner }!
        a.heft.waehle(ordner)
        await t.warte(0.5)
        withAnimation(Bewegung.auf) { a.heft.waehle(ordner) }
        for i in 1...3 { await t.warte(0.06); t.bild("ordner-\(i).png") }
        await t.warte(0.6)
        a.heft.waehle(k)
        await t.warte(0.8)
        if let tv = t.findeText(a.fenster.contentView!) { tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)) }

        // Suche wächst aus der Lupe
        pruefe("Lupe gemeldet", !UI.s.lupe.isEmpty)
        Suche.zeige(a)
        var breiten: [CGFloat] = []
        for i in 1...4 {
            await t.warte(0.07)
            if let o = Suche.overlay { breiten.append(o.frame.width); t.bildMitOverlay("suche-auf-\(i).png", o) }
        }
        print("Breiten beim Wachsen: \(breiten)")
        pruefe("Suche wächst (Breite steigt)", breiten.count == 4 && breiten[0] < breiten[3] && breiten[0] < 580)
        await t.warte(0.8)
        pruefe("Suche am Ende voll", Suche.overlay.map { abs($0.frame.width - 580) < 0.5 } ?? false)
        Suche.schliesse()
        await t.warte(0.5)
        pruefe("Overlay entfernt", !(a.fenster.contentView!.subviews.contains { $0 is NSGlassEffectView }))

        // Hellmodus
        UI.s.setze(hell: true, fenster: a.fenster, animiert: false)
        await t.warte(1.0)
        t.bild("hell.png")
        a.heft.modus = .seiten
        _ = await t.bis(15) { !a.heft.vorschau.bilder.isEmpty }
        await t.warte(1.0)
        t.bild("hell-seiten.png")
        pruefe("Hellmodus gemerkt", UserDefaults.standard.bool(forKey: "hell"))
        UI.s.setze(hell: false, fenster: a.fenster, animiert: false)
        pruefe("Zurück auf dunkel", !UI.s.hell)
        print(ok ? "ALLES OK" : "FEHLGESCHLAGEN")
        exit(ok ? 0 : 1)
    }
}
