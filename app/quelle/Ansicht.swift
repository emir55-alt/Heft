import SwiftUI
import AppKit

/// Keine Seite offen (neuer Tresor): sagt, dass Tippen genügt. Steht dort, wo sonst der Titel steht.
private struct OhneSeite: View {
    var body: some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Einfach lostippen", "Just start typing")).font(.system(size: 38, weight: .bold)).foregroundColor(Farbe.t(0.3))
                Text(T("Was du tippst, wird der Titel deiner neuen Seite.", "What you type becomes the title of your new page.")).font(.system(size: 15)).foregroundColor(Farbe.t(0.5))
            }
            .padding(.leading, max(36, (g.size.width - Textansicht.spalte) / 2) + 5).padding(.trailing, 36).padding(.top, 94)
        }.allowsHitTesting(false)
    }
}

struct Wurzel: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @State private var vollbild = false
    var body: some View {
        let zu = ui.leisteZu && m.blattTitel == nil   // das Blatt für neue Seiten sitzt in der Leiste: solange es offen ist, ist sie da
        let knopfX: CGFloat = vollbild ? 14 : 84      // im Fenster rechts neben den Ampelknöpfen
        HStack(spacing: 0) {
            Color.clear.frame(width: zu ? 0 : 312)   // der Platz springt, die Leiste gleitet darüber: sonst bräche der Text in jedem Bild neu um
            ZStack(alignment: .top) {
                ZStack(alignment: .top) {   // nur was gleitet wird beschnitten: sonst kappt die Kante den Glasschatten der Leiste oben
                // Reihenfolge wie im Umschalter: Schreiben, Seiten, Graph. Der Editor bleibt zwischen Schreiben und Seiten derselbe.
                if m.modus == .graph {
                    GraphAnsicht(m: m, g: m.graph).transition(Bewegung.schub(.trailing))
                } else if let c = m.code { CodeAnsicht(url: c).padding(.top, 52).transition(Bewegung.schub(.bottom)) } else {
                    let seiten = m.modus == .seiten
                    HStack(spacing: 10) {
                        Editor(m: m, leisteZu: zu).transaction { $0.animation = nil }   // springt nur, die Bewegung macht Rolle
                            .overlay { if m.seite == nil { OhneSeite() } }
                        if seiten { Tisch(m: m).frame(minWidth: 420, idealWidth: 560, maxWidth: 640).transition(Bewegung.schub(.trailing)) }
                    }.padding(.trailing, seiten ? 10 : 0).padding(.bottom, seiten ? 10 : 0).padding(.top, seiten ? 52 : 0)
                    .background(Color(nsColor: Farbe.grund))   // gleitet mit: ohne etwas Bewegtes nimmt SwiftUI den Editor sofort weg
                    .transition(Bewegung.schub(.leading))
                }
                }.clipped()   // hereingeschobene Ansichten nie über die Seitenleiste
                // Blatt offen: der Text tritt zurück. Nur eine Blende darüber, der Editor selbst bewegt sich nie.
                Color(nsColor: Farbe.grund).opacity(m.blattTitel == nil ? 0 : 0.72).allowsHitTesting(false).animation(.easeInOut(duration: 0.35), value: m.blattTitel == nil)
                Werkzeugleiste(m: m).padding(.leading, zu ? knopfX + 28 : 0)
                WischPfeil(w: m.wisch)
                if m.verlauf { VerlaufPanel(m: m, v: m.verlaufModell).padding(.top, 56).padding(.trailing, 12).padding(.bottom, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing) }
            }.animation(Bewegung.gleit, value: zu)
        }
        .overlay(alignment: .topLeading) {
            Seitenleiste(m: m).frame(width: 312).offset(x: zu ? -312 : 0).animation(Bewegung.gleit, value: zu).accessibilityHidden(zu)
        }
        .overlay(alignment: .topLeading) {
            Button { delegate.leisteUmschalten() } label: {
                Zeichen("sidebar.left").foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
            }.buttonStyle(GlasKnopf(form: Circle()))
            .help(T("Seitenleiste ein/aus (⌃⌘S)", "Toggle Sidebar (⌃⌘S)")).accessibilityLabel(T("Seitenleiste ein/aus", "Toggle Sidebar"))
            .padding(.leading, knopfX).padding(.top, 16)
        }
        .overlay { TresorWahl(m: m, t: m.tresore, x: knopfX + 42, zu: zu) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in vollbild = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in vollbild = false }
        .background(Color(nsColor: Farbe.grund)).ignoresSafeArea()
        .preferredColorScheme(ui.hell ? .light : .dark)
    }
}

struct Werkzeugleiste: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @State private var breite = CGFloat.infinity

    var body: some View {
        let s = m.code ?? m.seite
        let ordner = s?.deletingLastPathComponent().lastPathComponent
        let name = s.map { m.code != nil ? $0.lastPathComponent : $0.deletingPathExtension().lastPathComponent }
        let stufe = Self.stufe(breite, ordner: ordner, name: name)
        HStack(spacing: 10) {
            if stufe < 4 {
                HStack(spacing: 0) {
                    schritt("chevron.left", T("Zurück", "Back") + " (\(Palette.kuerzel(#selector(App.zurueck))))", m.zurueck.isEmpty) { m.gehe(-1) }
                    schritt("chevron.right", T("Vor", "Forward") + " (\(Palette.kuerzel(#selector(App.vor))))", m.vor.isEmpty) { m.gehe(1) }
                }.glassEffect(.clear, in: Capsule()).tiefe(Capsule())
            }
            if let s, let ordner, let name, stufe < 4 {
                Button { if Heft.rel(s).isEmpty { NSWorkspace.shared.activateFileViewerSelecting([s]) } else { m.oeffneFach(m.fach(von: s)) } } label: { HStack(spacing: 6) {
                    if stufe == 0 {
                        Text(ordner).foregroundColor(Farbe.t(0.45))
                        Text("/").foregroundColor(Farbe.t(0.3))
                    }
                    Text(name).fontWeight(.semibold).foregroundColor(Farbe.t())
                }.font(.system(size: 13)).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 32).contentShape(Capsule()) }
                .buttonStyle(GlasKnopf(form: Capsule())).help(T("Fach öffnen", "Open subject")).accessibilityLabel("\(ordner) / \(name)").layoutPriority(1)
            }
            if let t = m.meldung { Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.6)).lineLimit(2).help(t) }   // ganz im Tooltip: hier steht auch, wo geretteter Text liegt
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Umschalter(m: m, symbole: stufe < 2)
                    rund("magnifyingglass") { Suche.zeige(delegate) }.accessibilityLabel(T("Suchen", "Search"))
                        .opacity(ui.sucheOffen ? 0 : 1).animation(Bewegung.ueber, value: ui.sucheOffen)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { ui.lupe = $0 }
                    SprachKnopf(ui: ui)
                    ThemaKnopf(ui: ui)
                        .onGeometryChange(for: CGPoint.self) { CGPoint(x: $0.frame(in: .global).midX, y: $0.frame(in: .global).midY) } action: { ui.themaMitte = $0 }
                }
            }
            pdfKnopf(rund: stufe >= 3)
        }
        .padding(.leading, 14).padding(.trailing, 18).frame(height: 52).padding(.top, 6)
        .frame(minWidth: 0, maxWidth: .infinity)   // gemessen wird der Platz, nicht was die Knöpfe gern hätten
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite = $0 }
    }

    /// Wie eng es ist: 0 ganzer Pfad, 1 nur der Seitenname, 2 Umschalter ohne Symbole, 3 PDF-Knopf rund, 4 ohne Pfad.
    /// Nur aus Platz und Texten gerechnet, nie aus der gezeigten Stufe: so springt beim Ziehen am Fenster nichts hin und her.
    static func stufe(_ breite: CGFloat, ordner: String?, name: String?) -> Int {
        func w(_ t: String, _ pt: CGFloat, _ g: NSFont.Weight = .semibold) -> CGFloat { ceil((t as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: pt, weight: g)]).width) }
        let segmente = [T("Schreiben", "Write"), T("Seiten", "Pages"), "Graph"].reduce(CGFloat(0)) { $0 + w($1, 12.5) + 24 }
        let ganz = name.map { 28 + w($0, 13) + w(ordner ?? "", 13, .regular) + w("/", 13, .regular) + 12 }
        let kurz = name.map { 28 + min(w($0, 13), 100) }   // länger kürzt er selbst, nie bis zur leeren Kapsel
        return (0..<4).first { n in
            let umschalter = segmente + 10 + (n < 2 ? 46 : 0)   // Ränder und Lücken, mit Symbolen je 23 mehr
            let pfad = (n == 0 ? ganz : kurz).map { $0 + 10 } ?? 0
            return 32 + 74 + pfad + umschalter + 3 * 42 + 10 + (n < 3 ? 106 : 34) <= breite
        } ?? 4
    }

    private func schritt(_ symbol: String, _ was: String, _ leer: Bool, _ tun: @escaping () -> Void) -> some View {
        Button { withAnimation(Bewegung.gleit, tun) } label: {
            Zeichen(symbol, 16).foregroundColor(Farbe.t(leer ? 0.25 : 0.86)).frame(width: 32, height: 32).contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.8)).disabled(leer).help(was).accessibilityLabel(was)
    }

    private func rund(_ symbol: String, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Zeichen(symbol).foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
        }.buttonStyle(GlasKnopf(form: Circle()))
    }

    private func pdfKnopf(rund: Bool) -> some View {
        let ruht = m.pdf == .ruhe
        return Button { m.pdfSichern() } label: {
            ZStack {
                Group {
                    if rund { Zeichen("arrow.down.doc") }
                    else { Text(T("PDF sichern", "Save PDF")).font(.system(size: 12.5, weight: .semibold)) }
                }.opacity(ruht ? 1 : 0).scaleEffect(ruht ? 1 : 0.6)
                ProgressView().controlSize(.small).tint(Farbe.g()).opacity(m.pdf == .laeuft ? 1 : 0).scaleEffect(m.pdf == .laeuft ? 1 : 0.6)
                Haken().trim(from: 0, to: m.pdf == .fertig ? 1 : 0).stroke(Farbe.g(), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 13, height: 10).animation(m.pdf == .fertig ? .easeOut(duration: 0.3).delay(0.12) : .easeIn(duration: 0.1), value: m.pdf)
            }
            .foregroundColor(Farbe.g()).frame(width: ruht && !rund ? 106 : 34, height: 32).background(Capsule().fill(Farbe.t()))
        }.buttonStyle(Druck()).disabled(m.seite == nil).opacity(m.seite == nil ? 0.4 : 1).schuettel(m.fehlerN)
            .help(T("PDF sichern", "Save PDF")).accessibilityLabel(T("PDF sichern", "Save PDF"))
    }
}

/// Schreiben / Seiten / Graph als Schieber: die ganze Leiste nimmt Klicks an, die Kapsel lässt sich ziehen und rastet beim Loslassen ein.
struct Umschalter: View {
    @ObservedObject var m: Heft
    var symbole = true
    @State private var rahmen: [Modus: CGRect] = [:]
    @State private var zug: CGFloat?   // Mitte der Kapsel, solange die Maus gedrückt ist

    private var ziel: Modus { zug.flatMap { Schieber.naechster($0, rahmen) } ?? m.modus }

    var body: some View {
        HStack(spacing: 2) {
            segment(T("Schreiben", "Write"), nil, .schreiben)
            segment(T("Seiten", "Pages"), "doc.richtext", .seiten)
            segment("Graph", "point.3.connected.trianglepath.dotted", .graph)
        }
        .padding(3)
        .background(alignment: .leading) {
            if let r = rahmen[ziel] {
                Capsule().fill(Farbe.t(zug == nil ? 0.16 : 0.22)).frame(width: r.width, height: 26).offset(x: (zug ?? r.midX) - r.width / 2)
            }
        }
        .coordinateSpace(.named("umschalter"))
        .glassEffect(.clear, in: Capsule()).tiefe(Capsule())
        .overlay {
            SchieberFlaeche(rahmen: rahmen, modus: m.modus) { x in
                withAnimation(zug == nil ? Bewegung.gleit : .interactiveSpring(duration: 0.12)) { zug = x }
            } los: { neu in
                withAnimation(Bewegung.gleit) { zug = nil; m.modus = neu }
            }.padding(.horizontal, -Schieber.rand).padding(.vertical, -8)
        }
    }

    // Der Knopf bleibt für VoiceOver, die Maus nimmt der Schieber darüber. Breite immer wie halbfett, damit beim Wechsel nichts rückt.
    private func segment(_ t: String, _ symbol: String?, _ modus: Modus) -> some View {
        Button { withAnimation(Bewegung.gleit) { m.modus = modus } } label: {
            HStack(spacing: 6) {
                if let symbol, symbole { Zeichen(symbol, 17) }
                Text(t).font(.system(size: 12.5, weight: .semibold)).hidden()
                    .overlay { Text(t).font(.system(size: 12.5, weight: ziel == modus ? .semibold : .regular)).fixedSize() }
            }
            .padding(.horizontal, 12).frame(height: 26)
            .foregroundColor(ziel == modus ? Farbe.t() : Farbe.t(0.6))
        }.buttonStyle(Druck())
        .accessibilityAddTraits(m.modus == modus ? .isSelected : [])
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("umschalter")) } action: { rahmen[modus] = $0 }
    }
}

private struct SchieberFlaeche: NSViewRepresentable {
    let rahmen: [Modus: CGRect], modus: Modus
    let zieh: (CGFloat) -> Void, los: (Modus) -> Void
    func makeNSView(context: Context) -> Schieber { Schieber() }
    func updateNSView(_ v: Schieber, context: Context) { v.rahmen = rahmen; v.modus = modus; v.zieh = zieh; v.los = los }
}

/// AppKit statt DragGesture: oben liegt die Titelleiste, dort würde Ziehen sonst das Fenster bewegen.
final class Schieber: NSView {
    static let rand: CGFloat = 5   // Klickfläche ragt seitlich so weit über die Leiste
    var rahmen: [Modus: CGRect] = [:], modus = Modus.schreiben
    var zieh: (CGFloat) -> Void = { _ in }, los: (Modus) -> Void = { _ in }
    private var mitte: CGFloat = 0, versatz: CGFloat = 0, zieht = false

    static func naechster(_ x: CGFloat, _ r: [Modus: CGRect]) -> Modus? { r.min { abs($0.value.midX - x) < abs($1.value.midX - x) }?.key }
    /// Feld unter der Maus, Lücken und Ränder zählen zum näheren Feld.
    static func feld(_ x: CGFloat, _ r: [Modus: CGRect]) -> Modus? {
        func abstand(_ f: CGRect) -> CGFloat { max(f.minX - x, x - f.maxX, 0) }
        return r.min { abstand($0.value) < abstand($1.value) }?.key
    }

    override var mouseDownCanMoveWindow: Bool { false }
    // Das allein reicht in der Titelleiste nicht: das Fenster steht fest, solange die Maus über dem Schieber ist oder zieht.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { window?.isMovable = false }
    override func mouseExited(with e: NSEvent) { if !zieht { window?.isMovable = true } }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }   // sonst geht der erste Klick aus einer anderen App verloren
    private func x(_ e: NSEvent) -> CGFloat { convert(e.locationInWindow, from: nil).x - Self.rand }

    override func mouseDown(with e: NSEvent) {
        guard let f = Self.feld(x(e), rahmen), let r = rahmen[f] else { return }
        zieht = true; window?.isMovable = false
        mitte = r.midX; versatz = mitte - x(e); zieh(mitte)
    }
    override func mouseDragged(with e: NSEvent) {
        let m = rahmen.values.map(\.midX)
        guard let a = m.min(), let b = m.max() else { return }
        mitte = min(max(x(e) + versatz, a), b); zieh(mitte)
    }
    override func mouseUp(with e: NSEvent) {
        guard zieht else { return }
        zieht = false; window?.isMovable = !bounds.contains(convert(e.locationInWindow, from: nil))
        los(Self.naechster(mitte, rahmen) ?? modus)
    }
}

struct Tisch: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    var body: some View {
        VStack(spacing: 0) {
            let v = m.vorschau
            Text(v.fehler ?? (ui.englisch ? "Page \(m.aktuelleSeite) of \(max(v.bilder.count, 1)) · A4 · \(v.schrift) \(v.groesse) · Line spacing \(v.zeilenabstand)" : "Seite \(m.aktuelleSeite) von \(max(v.bilder.count, 1)) · A4 · \(v.schrift) \(v.groesse) · Zeilenabstand \(String(v.zeilenabstand).replacingOccurrences(of: ".", with: ","))"))
                .font(.system(size: 11.5)).foregroundColor(Farbe.t(0.5)).frame(height: 34)
            Seitenstapel(m: m).overlay(alignment: .top) {
                if m.laedt && m.vorschau.bilder.isEmpty {
                    Skelett(zeilen: 22, seite: true).padding(.horizontal, 56).padding(.vertical, 40).background(Farbe.t(0.03)).transition(.opacity)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Farbe.tisch))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// Ungesichert-Punkt: wächst federnd herein; beim Speichern kurzer Puls des Rings, dann weg.
struct Punkt: View {
    @ObservedObject var stand: Ungesichert
    @State private var puls = 0
    var body: some View {
        Circle().fill(Farbe.t()).frame(width: 6, height: 6)
            .scaleEffect(stand.ist ? 1 : 0.01).opacity(stand.ist ? 1 : 0)
            .klickring(puls, Circle())
            .frame(width: stand.ist ? 6 : 0)
            .animation(Bewegung.auf, value: stand.ist)
            .onChange(of: stand.ist) { _, u in if !u { puls += 1 } }
    }
}

/// Hell/Dunkel: Sonne und Mond tauschen, das eine dreht sich klein weg, das andere mit Feder herein (der Mond steht immer aufrecht), kurzer Klickring, dann wächst der Kreis (Wipe).
struct ThemaKnopf: View {
    @ObservedObject var ui: UI
    @State private var klick = 0
    @State private var sonne = UI.s.hell
    var body: some View {
        Button {
            klick += 1
            withAnimation(Bewegung.gleit) { sonne.toggle() }
            ui.setze(hell: !ui.hell, fenster: delegate.fenster, animiert: true)
        } label: {
            ZStack { halb("sun.max", sonne, -90); halb("moon", !sonne, 90) }
                .foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
        }.buttonStyle(GlasKnopf(form: Circle())).klickring(klick, Circle()).accessibilityLabel(T("Hell oder dunkel", "Light or dark"))
        .onChange(of: ui.hell) { _, h in if sonne != h { withAnimation(Bewegung.gleit) { sonne = h } } }
    }
    private func halb(_ name: String, _ da: Bool, _ weg: Double) -> some View {
        Zeichen(name).rotationEffect(.degrees(da || Bewegung.still ? 0 : weg)).scaleEffect(da || Bewegung.still ? 1 : 0.3).opacity(da ? 1 : 0)
    }
}

/// Sprache DE/EN: kleiner Knopf neben Hell/Dunkel.
struct SprachKnopf: View {
    @ObservedObject var ui: UI
    var body: some View {
        Button { ui.setze(englisch: !ui.englisch) } label: {
            Text(ui.englisch ? "EN" : "DE").font(.system(size: 11.5, weight: .semibold)).foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
        }.buttonStyle(GlasKnopf(form: Circle())).help(T("Sprache: Deutsch (klicken für Englisch)", "Language: English (click for German)"))
    }
}

struct Haken: Shape {
    func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.midY + 1)); p.addLine(to: CGPoint(x: r.width * 0.38, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); return p }
}

/// Aufquellen aus der Mitte (Skala 0.6 + Unschärfe 8 -> 0 + Versatz) für Panels; Reduzierte Bewegung = nur Einblenden.
struct Aufquellen: ViewModifier {
    var anker: UnitPoint = .top
    @State private var da = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(da || Bewegung.still ? 1 : 0.6, anchor: anker).blur(radius: da || Bewegung.still ? 0 : 8)
            .offset(y: da || Bewegung.still ? 0 : -15).opacity(da ? 1 : 0)
            .onAppear { withAnimation(Bewegung.auf) { da = true } }
    }
}
extension View { func aufquellen(_ anker: UnitPoint = .top) -> some View { modifier(Aufquellen(anker: anker)) } }
