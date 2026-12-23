import SwiftUI
import AppKit

struct Wurzel: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    var body: some View {
        HStack(spacing: 0) {
            Seitenleiste(m: m).frame(width: 248).padding(8).zIndex(1)
            // Leiste schwebt über dem Text: der Text läuft beim Scrollen unter dem Glas durch.
            ZStack(alignment: .top) {
                // Reihenfolge wie im Umschalter: Schreiben, Seiten, Graph. Der Editor bleibt zwischen Schreiben und Seiten derselbe.
                if m.modus == .graph {
                    GraphAnsicht(m: m, g: m.graph).transition(Bewegung.schub(.trailing))
                } else if let c = m.code { CodeAnsicht(url: c).padding(.top, 52).transition(Bewegung.schub(.bottom)) } else {
                    let seiten = m.modus == .seiten
                    HStack(spacing: 10) {
                        Editor(m: m).transaction { $0.animation = nil }   // springt nur, die Bewegung macht Rolle
                        if seiten { Tisch(m: m).frame(minWidth: 420, idealWidth: 560, maxWidth: 640).transition(Bewegung.schub(.trailing)) }
                    }.padding(.trailing, seiten ? 10 : 0).padding(.bottom, seiten ? 10 : 0).padding(.top, seiten ? 52 : 0)
                    .background(Color(nsColor: Farbe.grund))   // gleitet mit: ohne etwas Bewegtes nimmt SwiftUI den Editor sofort weg
                    .transition(Bewegung.schub(.leading))
                }
                Werkzeugleiste(m: m)
                if m.verlauf { VerlaufPanel(m: m, v: m.verlaufModell).padding(.top, 56).padding(.trailing, 12).padding(.bottom, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing) }
            }
            .padding(.leading, 8).clipped().padding(.leading, -8)   // bis zur Glaskante: ein weißes Blatt leuchtet sonst durch die Seitenleiste
        }
        .background(Color(nsColor: Farbe.grund)).ignoresSafeArea()
        .preferredColorScheme(ui.hell ? .light : .dark)
    }
}

struct Seitenleiste: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @Namespace private var auswahl

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Text("H").font(.system(size: 14, weight: .bold)).foregroundColor(Farbe.g()).frame(width: 26, height: 26).background(Farbe.t(), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Heft").font(.system(size: 14, weight: .semibold)).foregroundColor(Farbe.t(0.92))
                    Button { m.ordnerWaehlen() } label: {
                        Text((Tresor.wurzel.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).font(.system(size: 11)).foregroundColor(Farbe.t(0.4))
                    }.buttonStyle(.plain).help(T("Anderen Ordner wählen", "Choose another folder"))
                }
            }.padding(.horizontal, 8).padding(.top, 44).padding(.bottom, 14)
            ScrollView {
                VStack(spacing: 2) { zeilen(m.baum, 0) }
            }
            Spacer(minLength: 0)
            Button { withAnimation(Bewegung.auf) { m.neueSeite() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 12))
                    Text(T("Neue Seite", "New Page"))
                    Spacer()
                    Text("⌘N").font(.system(size: 11)).foregroundColor(Farbe.t(0.3))
                }.padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
            }.buttonStyle(Druck(stufe: 0.97)).foregroundColor(Farbe.t(0.86))
        }
        .padding(.horizontal, 8).padding(.bottom, 8)
        .font(.system(size: 13))
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .tiefe(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func zeilen(_ ks: [Knoten], _ tiefe: Int) -> AnyView {
        AnyView(ForEach(Array(ks.enumerated()), id: \.element.id) { i, k in
            Zeile(m: m, k: k, tiefe: tiefe, ns: auswahl).transition(tiefe == 0 ? (Bewegung.still ? .opacity : .asymmetric(insertion: .scale(scale: 0.8, anchor: .leading).combined(with: .opacity), removal: .opacity)) : Bewegung.zeile(i))
            if k.ordner && m.aufgeklappt.contains(k.id) { zeilen(k.kinder, tiefe + 1) }
        })
    }
}

struct Zeile: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    let k: Knoten
    let tiefe: Int
    let ns: Namespace.ID
    var gewaehlt: Bool { m.auswahl == k.url }
    var body: some View {
        Button {
            let offen = m.aufgeklappt.contains(k.id)
            withAnimation(k.ordner ? (offen ? Bewegung.zu : Bewegung.auf) : Bewegung.gleit) { m.waehle(k) }
        } label: {
            HStack(spacing: 8) {
                if k.ordner {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundColor(Farbe.t(0.4)).frame(width: 10)
                        .rotationEffect(.degrees(m.aufgeklappt.contains(k.id) ? 90 : 0))
                }
                Image(systemName: k.ordner ? "folder" : k.code ? "chevron.left.forwardslash.chevron.right" : "doc.text").font(.system(size: 13)).opacity(gewaehlt ? 1 : 0.75).frame(width: 18)
                Text(k.name).lineLimit(1)
                if !k.ordner && gewaehlt { Punkt(ungesichert: m.ungesichert) }
                Spacer(minLength: 0)
                if k.ordner { Walze(text: "\(k.seiten)").font(.system(size: 11)).foregroundColor(Farbe.t(0.3)) }
            }
            .padding(.leading, 10 + CGFloat(tiefe) * 18 + (k.ordner ? 0 : 10)).padding(.trailing, 10)
            .frame(height: 28)
            .background { if gewaehlt { RoundedRectangle(cornerRadius: 7).fill(Farbe.t(0.12)).matchedGeometryEffect(id: "auswahl", in: ns) } }
            .contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.97)).foregroundColor(Farbe.t(0.86))
        .contextMenu {
            Button(T("Im Finder zeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([k.url]) }
            if k.ordner {
                Button(T("Neue Seite hier", "New Page Here")) { m.auswahl = k.url; m.neueSeite() }
                Button(T("Neuer Ordner hier…", "New Folder Here…")) { m.auswahl = k.url; m.neuerOrdner() }
            }
            Divider()
            Button(T("In den Papierkorb legen", "Move to Trash"), role: .destructive) { withAnimation(Bewegung.zu) { m.loeschen(k) } }
        }
    }
}

struct Werkzeugleiste: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s

    var body: some View {
        HStack(spacing: 10) {
            if let s = m.code ?? m.seite {
                HStack(spacing: 6) {
                    Text(s.deletingLastPathComponent().lastPathComponent).foregroundColor(Farbe.t(0.45))
                    Text("/").foregroundColor(Farbe.t(0.3))
                    Text(m.code != nil ? s.lastPathComponent : s.deletingPathExtension().lastPathComponent).fontWeight(.semibold)
                }.font(.system(size: 13)).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 32).glassEffect(.clear, in: Capsule()).tiefe(Capsule())
            }
            if let t = m.meldung { Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.6)).lineLimit(1) }
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Umschalter(m: m)
                    rund("magnifyingglass") { Suche.zeige(delegate) }
                        .opacity(ui.sucheOffen ? 0 : 1).animation(Bewegung.ueber, value: ui.sucheOffen)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { ui.lupe = $0 }
                    SprachKnopf(ui: ui)
                    ThemaKnopf(ui: ui)
                        .onGeometryChange(for: CGPoint.self) { CGPoint(x: $0.frame(in: .global).midX, y: $0.frame(in: .global).midY) } action: { ui.themaMitte = $0 }
                }
            }
            pdfKnopf
        }
        .padding(.leading, 14).padding(.trailing, 18).frame(height: 52).padding(.top, 6)
    }

    private func rund(_ symbol: String, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Image(systemName: symbol).font(.system(size: 13)).contentTransition(.symbolEffect(.replace))
                .foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
        }.buttonStyle(GlasKnopf(form: Circle()))
    }

    private var pdfKnopf: some View {
        let ruht = m.pdf == .ruhe
        return Button { m.pdfSichern() } label: {
            ZStack {
                Text(T("PDF sichern", "Save PDF")).font(.system(size: 12.5, weight: .semibold)).opacity(ruht ? 1 : 0).scaleEffect(ruht ? 1 : 0.6)
                ProgressView().controlSize(.small).tint(Farbe.g()).opacity(m.pdf == .laeuft ? 1 : 0).scaleEffect(m.pdf == .laeuft ? 1 : 0.6)
                Haken().trim(from: 0, to: m.pdf == .fertig ? 1 : 0).stroke(Farbe.g(), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 13, height: 10).animation(m.pdf == .fertig ? .easeOut(duration: 0.3).delay(0.12) : .easeIn(duration: 0.1), value: m.pdf)
            }
            .foregroundColor(Farbe.g()).frame(width: ruht ? 106 : 34, height: 32).background(Capsule().fill(Farbe.t()))
        }.buttonStyle(Druck()).disabled(m.seite == nil).opacity(m.seite == nil ? 0.4 : 1).schuettel(m.fehlerN)
    }
}

/// Schreiben / Seiten / Graph als Schieber: die ganze Leiste nimmt Klicks an, die Kapsel lässt sich ziehen und rastet beim Loslassen ein.
struct Umschalter: View {
    @ObservedObject var m: Heft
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
                if let symbol { Image(systemName: symbol).font(.system(size: 12)) }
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
    let ungesichert: Bool
    @State private var puls = 0
    var body: some View {
        Circle().fill(Farbe.t()).frame(width: 6, height: 6)
            .scaleEffect(ungesichert ? 1 : 0.01).opacity(ungesichert ? 1 : 0)
            .klickring(puls, Circle())
            .frame(width: ungesichert ? 6 : 0)
            .animation(Bewegung.auf, value: ungesichert)
            .onChange(of: ungesichert) { _, u in if !u { puls += 1 } }
    }
}

/// Hell/Dunkel: Symbol morpht Sonne<->Mond und dreht 90° mit Feder, kurzer Klickring, dann wächst der Kreis (Wipe).
struct ThemaKnopf: View {
    @ObservedObject var ui: UI
    @State private var dreh = 0.0
    @State private var klick = 0
    @State private var sonne = UI.s.hell
    var body: some View {
        Button {
            klick += 1
            withAnimation(Bewegung.gleit) { sonne.toggle(); dreh += Bewegung.still ? 0 : 90 }
            ui.setze(hell: !ui.hell, fenster: delegate.fenster, animiert: true)
        } label: {
            Image(systemName: sonne ? "sun.max" : "moon").font(.system(size: 13)).contentTransition(.symbolEffect(.replace))
                .rotationEffect(.degrees(dreh)).foregroundColor(Farbe.t(0.86)).frame(width: 32, height: 32).contentShape(Circle())
        }.buttonStyle(GlasKnopf(form: Circle())).klickring(klick, Circle())
        .onChange(of: ui.hell) { _, h in if sonne != h { withAnimation(Bewegung.gleit) { sonne = h; dreh += Bewegung.still ? 0 : 90 } } }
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
