// Seitenleiste in zwei Ebenen (Übersicht, Fach) und das Blatt für neue Seiten.
import SwiftUI
import AppKit

// MARK: Fach, Ziel, Blatt (Logik)

extension Heft {
    /// Pfad relativ zum Tresor, "" für den Tresor selbst.
    nonisolated static func rel(_ u: URL, ab w: URL = Tresor.wurzel) -> String {
        let a = w.resolvingSymlinksInPath().path, p = u.resolvingSymlinksInPath().path
        return p.hasPrefix(a + "/") ? String(p.dropFirst(a.count + 1)) : ""
    }
    /// Fach = Ordner direkt im Tresor; "" = ohne Fach.
    nonisolated static func fach(_ ordner: String) -> String { String(ordner.prefix { $0 != "/" }) }
    func fach(von seite: URL) -> String { Self.fach(Self.rel(seite.deletingLastPathComponent())) }
    func ordnerURL(_ rel: String) -> URL { rel.isEmpty ? Tresor.wurzel : Tresor.wurzel.appendingPathComponent(rel, isDirectory: true) }

    func kinder(_ rel: String) -> [Knoten]? {
        var ks = baum
        for teil in rel.split(separator: "/") {
            guard let k = ks.first(where: { $0.ordner && $0.url.lastPathComponent == teil }) else { return nil }
            ks = k.kinder
        }
        return ks
    }

    /// Fächer in der Reihenfolge der Übersicht: mit Seiten, "ohne Fach" (""), leere.
    var faecher: (voll: [Knoten], leer: [Knoten]) {
        let o = baum.filter(\.ordner)
        return (o.filter { $0.seiten > 0 }, o.filter { $0.seiten == 0 })
    }
    var fachFolge: [String] { let f = faecher; return f.voll.map(\.name) + [""] + f.leer.map(\.name) }

    /// "Fach / Ordner" mit den kurzen Namen; "" bleibt leer.
    func zielName(_ rel: String) -> String {
        var oben = "", namen: [String] = []
        for teil in rel.split(separator: "/").map(String.init) {
            if namen.isEmpty { namen.append(teil) }
            else {
                let geschwister = (kinder(oben) ?? []).filter(\.ordner).map(\.name)
                namen.append(geschwister.firstIndex(of: teil).map { Self.kurzNamen(geschwister)[$0] } ?? teil)
            }
            oben += oben.isEmpty ? teil : "/" + teil
        }
        return namen.joined(separator: " / ")
    }

    /// Nach jedem Einlesen: verschwundene Ordner dürfen nicht Ziel oder offenes Fach bleiben.
    func pruefeZiel() {
        if let f = fachOffen, !f.isEmpty, kinder(f) == nil { fachOffen = nil }
        if kinder(ziel) == nil { ziel = kinder(Self.fach(ziel)) == nil ? "" : Self.fach(ziel) }
    }

    /// Alle Ordner auf dem Weg zu `rel` (unterhalb des Fachs) aufklappen.
    func zeige(_ rel: String) {
        var p = ""
        for (i, teil) in rel.split(separator: "/").enumerated() {
            p += p.isEmpty ? String(teil) : "/" + teil
            if i > 0 { aufgeklappt.insert(p) }
        }
    }

    func oeffneFach(_ f: String) { blattZu(); fachOffen = f; ziel = f; UI.s.leisteZu = false }

    /// ⌘N, Rechtsklick, Menü: eine neue Seite entsteht nur über das Blatt.
    func neueSeite(in rel: String? = nil) {
        if let rel { ziel = rel }
        guard blattTitel == nil else { return }
        // Fokus sofort vom Editor nehmen: sonst landen die nächsten Zeichen in der offenen Seite
        if let w = NSApp.windows.first(where: { $0.firstResponder is Textansicht }) { w.makeFirstResponder(nil) }
        fachOffen = nil; blattMeldung = nil; tresore.schritt = nil; blattTitel = ""
    }

    /// Getippt, ohne dass eine Seite offen ist (oder bevor das Titelfeld den Fokus hat): ab ins Blatt.
    @discardableResult
    func tippeOhneSeite(_ t: String) -> Bool {
        guard blattTitel != nil || (seite == nil && code == nil), !t.isEmpty else { return false }
        neueSeite()
        blattTitel! += t.replacingOccurrences(of: "\n", with: " "); blattMeldung = nil
        return true
    }

    func blattZu() {
        guard blattTitel != nil else { return }
        blattTitel = nil; blattMeldung = nil
        fokusInsBlatt()
    }

    /// In der Leiste geklickt: ↑/↓ blättern dort weiter, ⏎ oder Tippen führt in den Text.
    func fokusInDieLeiste() {
        if let w = NSApp.windows.first(where: { $0.firstResponder is NSText }) { w.makeFirstResponder(nil) }
    }

    /// Ein Blatt der Leiste ging zu: weiter schreiben, wo man war.
    func fokusInsBlatt() {
        for w in NSApp.windows { if let v = w.contentView, seite != nil, let tv = Suche.textansicht(v) { w.makeFirstResponder(tv) } }
    }

    /// ↑/↓ im Blatt.
    func zielWechseln(_ d: Int) {
        let l = fachFolge
        guard let i = l.firstIndex(of: Self.fach(ziel)), l.indices.contains(i + d) else { return }
        ziel = l[i + d]; blattMeldung = nil
    }

    func blattPfad(_ titel: String) -> String {
        let t = titel.trimmingCharacters(in: .whitespacesAndNewlines)
        return ([Tresor.wurzel.lastPathComponent] + (ziel.isEmpty ? [] : [ziel]) + [(t.isEmpty ? "…" : t) + ".md"]).joined(separator: "/")
    }

    private func blattFehler(_ t: String) { blattMeldung = t; blattN += 1 }

    /// Legt die Seite aus dem Blatt an und öffnet sie. Schlägt etwas fehl, bleibt das Blatt mit Meldung offen.
    @discardableResult
    func blattAnlegen() -> Bool {
        guard let roh = blattTitel else { return false }
        let n = roh.trimmingCharacters(in: .whitespacesAndNewlines), ordner = ordnerURL(ziel)
        let schonDa = ziel.isEmpty ? T("„\(n)“ gibt es ohne Fach schon.", "“\(n)” already exists without a subject.") : T("„\(n)“ gibt es in \(zielName(ziel)) schon.", "“\(n)” already exists in \(zielName(ziel)).")
        switch Tresor.pruefeName(n, endung: ".md", in: ordner) {
        case .leer: blattFehler(T("Gib der Seite zuerst einen Titel.", "Give the page a title first.")); return false
        case .zeichen: blattFehler(T("Kein / : [ ] | und kein Punkt am Anfang.", "No / : [ ] | and no dot at the start.")); return false
        case .vorhanden: blattFehler(schonDa); return false
        case nil: break
        }
        // erst die offene Seite: lässt sie sich nirgends sichern, bleibt sie offen
        guard sichern() else { blattFehler(T("Die offene Seite ließ sich nicht sichern.", "The open page could not be saved.")); return false }
        let url = ordner.appendingPathComponent(n + ".md")
        do { try Data().write(to: url, options: .withoutOverwriting) }
        catch { blattFehler((error as? CocoaError)?.code == .fileWriteFileExists ? schonDa : error.localizedDescription); return false }
        let wo = ziel
        blattTitel = nil; blattMeldung = nil
        if modus == .graph { modus = .schreiben }
        neuLesen()
        oeffne(url)
        fachOffen = Self.fach(wo); zeige(wo)
        DispatchQueue.main.async { Kopfzeile.zumText() }
        return true
    }

    /// Seiten eines Ordners in der Reihenfolge der Leiste: erst die eigenen, dann die der Unterordner.
    nonisolated static func seitenFolge(_ ks: [Knoten]) -> [Knoten] { ks.filter { !$0.ordner && !$0.code } + ks.filter(\.ordner).flatMap { seitenFolge($0.kinder) } }

    /// Die letzten Seiten, die es noch gibt. Nur die wenigen Einträge prüfen, nie den ganzen Baum: die Leiste fragt oft.
    func zuletztSeiten(_ max: Int = 3) -> [URL] {
        Array(Suche.zuletzt.lazy.filter { $0.pathExtension.lowercased() == "md" && !Self.rel($0).isEmpty && FileManager.default.fileExists(atPath: $0.path) }.prefix(max))
    }

    /// Unterordner und übrige Dateien eines Ordners, wie die Leiste sie zeigt. Ordner nur mit Skripten zählen zu den Dateien.
    nonisolated static func inhalt(_ ks: [Knoten], alleOrdner: Bool) -> (seiten: [Knoten], ordner: [Knoten], dateien: [(name: String, k: Knoten)]) {
        func alle(_ k: Knoten, _ vor: String) -> [(String, Knoten)] { k.ordner ? k.kinder.flatMap { alle($0, vor + k.name + "/") } : [(vor + k.name, k)] }
        var seiten: [Knoten] = [], ordner: [Knoten] = [], dateien: [(String, Knoten)] = []
        for k in ks {
            if k.ordner { if alleOrdner || k.seiten > 0 || alle(k, "").isEmpty { ordner.append(k) } else { dateien += alle(k, "") } }
            else if k.code { dateien.append((k.name, k)) }
            else { seiten.append(k) }
        }
        return (seiten, ordner, dateien)
    }

    /// Anzeigenamen für Geschwisterordner: an "-" trennen, gemeinsame Anfangs- und Endteile weglassen, "lab04" wird "Lab 04".
    nonisolated static func kurzNamen(_ namen: [String]) -> [String] {
        var teile = namen.map { $0.split(separator: "-").map(String.init) }
        let mit = teile.filter { $0.count > 1 }.count
        // Anfang: was die Mehrheit teilt; wiederholt sich der Anfang im selben Namen, fällt er noch einmal weg
        var weg: [String] = []
        while true {
            let n = weg.count
            let naechste = Dictionary(grouping: teile.filter { $0.count > n && Array($0.prefix(n)) == weg }, by: { $0[n] })
            guard let (t, g) = naechste.max(by: { $0.value.count < $1.value.count }), g.count >= 2, g.count * 2 > mit else { break }
            weg.append(t)
        }
        if !weg.isEmpty { teile = teile.map { var p = $0; while p.count >= weg.count, Array(p.prefix(weg.count)) == weg { p.removeFirst(weg.count) }; return p } }
        // Ende: was sich mehrere teilen
        let enden = teile
        teile = teile.enumerated().map { i, p in
            var n = 0
            while n < p.count, enden.enumerated().contains(where: { j, q in j != i && q.count > n && q.suffix(n + 1) == p.suffix(n + 1) }) { n += 1 }
            return Array(p.dropLast(n))
        }
        let kurz = zip(namen, teile).map { name, p -> String in
            guard !p.isEmpty, p.joined(separator: "-") != name else { return name }
            var t = p.joined(separator: " ").replacingOccurrences(of: #"^(?i)lab(\d+)"#, with: "Lab $1", options: .regularExpression)
            t = t.prefix(1).uppercased() + t.dropFirst()
            return t
        }
        let anzahl = Dictionary(kurz.map { ($0.lowercased(), 1) }, uniquingKeysWith: +)
        return zip(namen, kurz).map { anzahl[$1.lowercased()]! > 1 ? $0 : $1 }
    }
}

// MARK: Ansicht

/// Kommt von `x` herein, wenn `da` wahr wird (auch beim Erscheinen), und geht dorthin zurück. "Bewegung reduzieren": nur Blende.
private struct Gleitet: ViewModifier {
    let da: Bool
    var x: CGFloat = 0, y: CGFloat = 0, groesse: CGFloat = 1, spaet = 0.0
    @State private var erschienen = false
    func body(content: Content) -> some View {
        let an = da && erschienen, still = Bewegung.still
        content.scaleEffect(an || still ? 1 : groesse, anchor: .leading).offset(x: an || still ? 0 : x, y: an || still ? 0 : y).opacity(an ? 1 : 0)
            .animation(Bewegung.auf.delay(still ? 0 : spaet), value: an)
            .onAppear { erschienen = true }
    }
}

private let zeilenForm = RoundedRectangle(cornerRadius: 9, style: .continuous)

struct Seitenleiste: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s
    @Namespace private var wahl
    @State private var gezeigt: String?          // Fach der zweiten Ebene; bleibt beim Zurückgehen stehen, damit es hinausgleiten kann
    @State private var orte: [String: CGRect] = [:]   // Fachzeilen in Leistenkoordinaten: Marke, Rollen, Flug des Namens
    @State private var inhaltOrte: [String: CGRect] = [:]

    private var tief: Bool { m.fachOffen != nil }
    private var blatt: Bool { m.blattTitel != nil }
    private static let titelMitte: CGFloat = 60 + 28 + 2 + 22   // Mitte der ersten Titelzeile: Rand, "Alle Fächer", halbe Zeile

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                ZStack(alignment: .topLeading) {
                    uebersicht(g.size.height).allowsHitTesting(!tief).accessibilityHidden(tief)
                    if let f = gezeigt { fachAnsicht(f).id(f).allowsHitTesting(tief).accessibilityHidden(!tief) }
                }
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 36)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 26)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 38)
                        Color.clear.frame(height: 62)
                    }
                }
                Blatt(m: m).padding([.horizontal, .bottom], 14)
            }
        }
        .coordinateSpace(.named("leiste"))
        .foregroundColor(Farbe.t())
        .onChange(of: m.fachOffen, initial: true) { _, f in if let f { gezeigt = f } }
    }

    // MARK: Übersicht

    private func uebersicht(_ hoehe: CGFloat) -> some View {
        let f = m.faecher, zuletzt = m.zuletztSeiten(), lose = m.baum.filter { !$0.ordner && !$0.code }.count
        let folge = f.voll.map(\.name) + [""] + f.leer.map(\.name)
        let davor = zuletzt.isEmpty ? 0 : zuletzt.count + 1
        return ScrollViewReader { rolle in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !zuletzt.isEmpty {
                        kopf(T("Zuletzt", "Recent")).modifier(glied(0))
                        ForEach(Array(zuletzt.enumerated()), id: \.element) { i, u in zuletztZeile(u).modifier(glied(i + 1)) }
                        Color.clear.frame(height: 22)
                    }
                    ForEach(Array(f.voll.enumerated()), id: \.element.id) { i, k in fachZeile(k.name, k.name, k.seiten, klein: false, k).modifier(glied(davor + i)) }
                    fachZeile("", T("Ohne Fach", "No subject"), lose, klein: false, nil).modifier(glied(davor + f.voll.count))
                    if !f.leer.isEmpty {
                        Color.clear.frame(height: 22)
                        kopf(T("Noch keine Seiten", "No pages yet")).modifier(glied(davor + f.voll.count + 1))
                        ForEach(Array(f.leer.enumerated()), id: \.element.id) { i, k in fachZeile(k.name, k.name, 0, klein: true, k).modifier(glied(davor + f.voll.count + 2 + i)) }
                    }
                }
                .overlay(alignment: .topLeading) { marke(folge) }
                .coordinateSpace(.named("uebersicht"))
                .padding(EdgeInsets(top: 60, leading: 20, bottom: blatt ? 220 : 96, trailing: 12))
            }
            .scrollIndicators(.never)
            .onChange(of: [m.ziel, blatt ? "an" : "aus"]) { _, _ in
                guard blatt else { return }
                // erst nach dem Layout: der untere Rand wächst gerade für das Blatt
                DispatchQueue.main.async {
                    let z = Heft.fach(m.ziel)
                    guard let r = orte[z] else { return }
                    let unten = hoehe - 232 - r.height, oben: CGFloat = 70
                    guard r.minY > unten || r.minY < oben else { return }
                    withAnimation(Bewegung.gleit) { rolle.scrollTo("fach:" + z, anchor: UnitPoint(x: 0, y: max(0, min(1, (r.minY < oben ? oben : unten) / max(1, hoehe - r.height))))) }
                }
            }
        }
    }

    /// Zeile der Übersicht: beim Hineingehen gestaffelt nach links hinaus.
    private func glied(_ i: Int) -> Gleitet { Gleitet(da: !tief, x: -70, spaet: Double(min(i, 14)) * (tief ? 0.009 : 0.016)) }

    @ViewBuilder private func marke(_ folge: [String]) -> some View {
        let z = Heft.fach(m.ziel)
        if let r = inhaltOrte[z] {
            let klein = r.height < 40, h: CGFloat = klein ? 18 : 28
            Blinkt()
                .frame(width: 3, height: h).offset(x: 1, y: r.midY - h / 2)
                .opacity(tief ? 0 : 1)
                .animation(Bewegung.auf, value: r)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func kopf(_ t: String) -> some View {
        Text(t).font(.system(size: 12)).foregroundColor(Farbe.t(0.5)).padding(.horizontal, 10).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }

    private func zuletztZeile(_ u: URL) -> some View {
        let f = m.fach(von: u), name = u.deletingPathExtension().lastPathComponent
        return Button { m.oeffne(u); m.oeffneFach(f); m.fokusInDieLeiste() } label: {
            HStack(spacing: 0) {
                Text(name).lineLimit(1).font(.system(size: 14)).foregroundColor(Farbe.t(0.82))
                Spacer(minLength: 12)
                Text(f.isEmpty ? T("Ohne Fach", "No subject") : f).lineLimit(1).font(.system(size: 12)).foregroundColor(Farbe.t(0.5))
            }.padding(.horizontal, 10).frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.965)).help(name)
        .contextMenu { menue(u, ordner: nil) }
    }

    private func fachZeile(_ rel: String, _ name: String, _ zahl: Int, klein: Bool, _ k: Knoten?) -> some View {
        let istZiel = Heft.fach(m.ziel) == rel, meins = gezeigt == rel
        let dy = Self.titelMitte - (orte[rel]?.midY ?? Self.titelMitte)
        return Button { if blatt { m.ziel = rel; m.blattMeldung = nil } else { m.oeffneFach(rel) } } label: {
            HStack(spacing: 0) {
                Text(name).lineLimit(1)
                    .font(.system(size: klein ? 16 : 27, weight: klein ? .medium : .bold)).tracking(klein ? 0 : -0.6)
                    .foregroundColor(Farbe.t(klein ? 0.56 : 1))
                    // Der Name fliegt zur Überschrift und wieder zurück
                    .scaleEffect(meins && tief && !Bewegung.still ? 44 / (klein ? 16 : 27) : 1, anchor: .leading)
                    .offset(x: istZiel ? 7 : 0, y: meins && tief && !Bewegung.still ? dy : 0)
                    .animation(Bewegung.auf, value: istZiel).animation(Bewegung.gleit, value: tief)
                    .opacity(meins && tief ? 0 : 1).animation(nil, value: tief)
                Spacer(minLength: 12)
                if zahl > 0 { Walze(text: "\(zahl)").font(.system(size: 13)).foregroundColor(Farbe.t(0.5)) }
            }.padding(.horizontal, 10).frame(height: klein ? 30 : 45).contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.965))
        .id("fach:" + rel)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("leiste")) } action: { orte[rel] = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("uebersicht")) } action: { inhaltOrte[rel] = $0 }
        .accessibilityLabel(zahl > 0 ? T("\(name), \(zahl) Seiten", "\(name), \(zahl) pages") : name)
        .accessibilityAddTraits(istZiel ? .isSelected : [])
        .contextMenu {
            if let k { menue(k.url, ordner: rel) }
            else {
                Button(T("Im Finder zeigen", "Show in Finder")) { zeigeImFinder(Tresor.wurzel) }
                Button(T("Neue Seite hier", "New Page Here")) { m.neueSeite(in: "") }
            }
        }
    }

    // MARK: Fach

    private func fachAnsicht(_ f: String) -> some View {
        let name = f.isEmpty ? T("Ohne Fach", "No subject") : f
        let ks = f.isEmpty ? m.baum.filter { !$0.ordner } : m.kinder(f) ?? []
        let i = Heft.inhalt(ks, alleOrdner: true)
        let offen = (m.code ?? m.seite).map { Heft.rel($0) } ?? ""
        let dy = (orte[f]?.midY ?? Self.titelMitte) - Self.titelMitte
        let klein = (orte[f]?.height ?? 45) < 40
        return ScrollViewReader { rolle in ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button { m.fachOffen = nil } label: {
                    HStack(spacing: 7) {
                        Zeichen("chevron.left", 13)
                        Text(T("Alle Fächer", "All subjects")).font(.system(size: 13))
                    }.foregroundColor(Farbe.t(0.6)).padding(.horizontal, 10).frame(height: 28).contentShape(Rectangle())
                }.buttonStyle(Druck(stufe: 0.95)).padding(.bottom, 2).modifier(Gleitet(da: tief, x: 64, spaet: 0.05))
                Text(name).font(.system(size: 44, weight: .heavy)).tracking(-1.5).lineSpacing(-6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.bottom, 20)
                    .modifier(Flug(da: tief, y: dy, groesse: (klein ? 16 : 27) / 44))
                    .accessibilityAddTraits(.isHeader)
                    .contextMenu { if !f.isEmpty { Button(T("Im Finder zeigen", "Show in Finder")) { zeigeImFinder(m.ordnerURL(f)) }; Button(T("Neue Seite hier", "New Page Here")) { m.neueSeite(in: f) }; Button(T("Neuer Ordner hier…", "New Folder Here…")) { m.neuerOrdner(in: f) } } }
                ForEach(Array(i.seiten.enumerated()), id: \.element.id) { n, k in
                    seitenZeile(k, k.name, f.isEmpty ? k.url.lastPathComponent : f + "/" + k.url.lastPathComponent, offen, einzug: 10).modifier(reihe(n))
                }
                if i.seiten.isEmpty {
                    Text(i.ordner.isEmpty ? T("Noch keine Seiten.", "No pages yet.") : T("Noch keine eigenen Seiten. Notizen aus Projekten stehen unten.", "No pages of its own yet. Notes from projects are below."))
                        .font(.system(size: 15)).foregroundColor(Farbe.t(0.56)).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10).padding(.vertical, 6).modifier(reihe(0))
                }
                if !i.ordner.isEmpty {
                    Color.clear.frame(height: 22)
                    kopf(T("Projekte", "Projects")).modifier(reihe(i.seiten.count + 1))
                    ordnerZeilen(i.ordner, f, offen, tiefe: 0, ab: i.seiten.count + 2)
                }
                if !i.dateien.isEmpty {
                    Color.clear.frame(height: 22)
                    dateiZeilen(i.dateien, f, offen, einzug: 10).modifier(reihe(i.seiten.count + i.ordner.count + 3))
                }
            }
            .padding(EdgeInsets(top: 60, leading: 20, bottom: 96, trailing: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Bewegung.auf, value: m.aufgeklappt)
            .animation(Bewegung.auf, value: offen)
        }
        .scrollIndicators(.never)
        .onChange(of: offen) { if let u = m.code ?? m.seite { withAnimation(Bewegung.gleit) { rolle.scrollTo(u.path) } } }   // mit den Pfeilen geblättert: die Zeile bleibt im Blick
        }
    }

    private func reihe(_ i: Int) -> Gleitet { Gleitet(da: tief, x: 64, spaet: tief ? 0.06 + Double(min(i, 12)) * 0.028 : 0) }

    private func seitenZeile(_ k: Knoten, _ name: String, _ rel: String, _ offen: String, einzug: CGFloat) -> some View {
        let an = rel == offen, klein = einzug > 10
        return Button { m.oeffne(k.url); m.fokusInDieLeiste() } label: {
            HStack(spacing: 8) {
                Text(name).lineLimit(1).truncationMode(.middle)
                    .font(.system(size: klein ? 14 : 15, weight: an ? .semibold : .regular)).foregroundColor(Farbe.t(an ? 1 : klein ? 0.76 : 0.84))
                if an { Punkt(ungesichert: m.ungesichert) }
                Spacer(minLength: 0)
            }
            .padding(.leading, einzug).padding(.trailing, 10).frame(height: klein ? 30 : 34)
            .background { if an { zeilenForm.fill(Farbe.t(0.11)).matchedGeometryEffect(id: "wahl", in: wahl) } }
            .contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.965)).help(name)
        .accessibilityAddTraits(an ? .isSelected : [])
        .contextMenu { menue(k.url, ordner: nil) }
    }

    private func ordnerZeilen(_ ordner: [Knoten], _ oben: String, _ offen: String, tiefe: Int, ab: Int) -> AnyView {
        let namen = Heft.kurzNamen(ordner.map(\.name))
        return AnyView(ForEach(Array(ordner.enumerated()), id: \.element.id) { n, k in
            let rel = oben + "/" + k.url.lastPathComponent, auf = m.aufgeklappt.contains(rel), einzug = 10 + CGFloat(tiefe) * 16
            Button { if auf { m.aufgeklappt.remove(rel) } else { m.aufgeklappt.insert(rel) } } label: {
                HStack(spacing: 0) {
                    Zeichen("chevron.right", 13).foregroundColor(Farbe.t(0.5))
                        .rotationEffect(.degrees(auf ? 90 : 0)).animation(Bewegung.auf, value: auf).frame(width: 16, alignment: .leading)
                    Text(namen[n]).lineLimit(1).truncationMode(.middle).font(.system(size: 15)).foregroundColor(Farbe.t(0.84))
                    Spacer(minLength: 8)
                    if k.seiten > 0 { Walze(text: "\(k.seiten)").font(.system(size: 13)).foregroundColor(Farbe.t(0.5)) }
                }
                .padding(.leading, einzug).padding(.trailing, 10).frame(height: 36).contentShape(Rectangle())
            }.buttonStyle(Druck(stufe: 0.965)).help(k.name)
            .accessibilityLabel(namen[n]).accessibilityValue(auf ? T("aufgeklappt", "expanded") : T("zugeklappt", "collapsed"))
            .contextMenu { menue(k.url, ordner: rel) }
            .modifier(reihe(ab + n))
            if auf {
                let i = Heft.inhalt(k.kinder, alleOrdner: false)
                ForEach(Array(i.seiten.enumerated()), id: \.element.id) { j, s in
                    seitenZeile(s, s.name, rel + "/" + s.url.lastPathComponent, offen, einzug: einzug + 16).modifier(Gleitet(da: true, x: -18, spaet: Double(min(j, 12)) * 0.028)).transition(.opacity)
                }
                ordnerZeilen(i.ordner, rel, offen, tiefe: tiefe + 1, ab: ab).transition(.opacity)
                if !i.dateien.isEmpty { dateiZeilen(i.dateien, rel, offen, einzug: einzug + 16).modifier(Gleitet(da: true, x: -18, spaet: Double(min(i.seiten.count, 12)) * 0.028)).transition(.opacity) }
            }
        })
    }

    /// Leise Zeile "N weitere Dateien"; ein Klick zeigt sie an Ort und Stelle (Skripte bleiben so lesbar).
    private func dateiZeilen(_ dateien: [(name: String, k: Knoten)], _ rel: String, _ offen: String, einzug: CGFloat) -> some View {
        let schluessel = rel + "/#dateien", auf = m.aufgeklappt.contains(schluessel), n = dateien.count
        return VStack(alignment: .leading, spacing: 0) {
            Button { if auf { m.aufgeklappt.remove(schluessel) } else { m.aufgeklappt.insert(schluessel) } } label: {
                Text(n == 1 ? T("1 weitere Datei", "1 other file") : T("\(n) weitere Dateien", "\(n) other files"))
                    .font(.system(size: 13)).foregroundColor(Farbe.t(0.5))
                    .padding(.leading, einzug).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(Druck(stufe: 0.965))
            .accessibilityValue(auf ? T("aufgeklappt", "expanded") : T("zugeklappt", "collapsed"))
            if auf {
                ForEach(Array(dateien.enumerated()), id: \.element.k.id) { j, d in
                    seitenZeile(d.k, d.name, Heft.rel(d.k.url), offen, einzug: einzug + 16).modifier(Gleitet(da: true, x: -18, spaet: Double(min(j, 12)) * 0.028))
                }
            }
        }
    }

    // MARK: Rechtsklick

    private func zeigeImFinder(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }

    @ViewBuilder private func menue(_ url: URL, ordner: String?) -> some View {
        Button(T("Im Finder zeigen", "Show in Finder")) { zeigeImFinder(url) }
        if ordner == nil, Tresor.istSeite(url) {
            Button(T("Umbenennen", "Rename")) {
                m.oeffne(url)
                DispatchQueue.main.async { NotificationCenter.default.post(name: Textansicht.zumTitel, object: nil) }   // erst steht die Überschrift der neuen Seite
            }
        }
        if let ordner {
            Button(T("Neue Seite hier", "New Page Here")) { m.neueSeite(in: ordner) }
            Button(T("Neuer Ordner hier…", "New Folder Here…")) { m.neuerOrdner(in: ordner) }
        }
        Divider()
        Button(T("In den Papierkorb legen", "Move to Trash"), role: .destructive) { withAnimation(Bewegung.zu) { _ = m.loeschen(url) } }
    }
}

/// Der Name wächst aus seiner Zeile zur Überschrift; sichtbar ist er sofort.
private struct Flug: ViewModifier {
    let da: Bool, y: CGFloat, groesse: CGFloat
    @State private var erschienen = false
    func body(content: Content) -> some View {
        let an = da && erschienen, still = Bewegung.still
        content.scaleEffect(an || still ? 1 : groesse, anchor: .topLeading).offset(y: an || still ? 0 : y)
            .animation(Bewegung.gleit, value: an)
            .opacity(da ? 1 : 0).animation(still ? Bewegung.ueber : nil, value: da)
            .onAppear { erschienen = true }
    }
}

/// Die blinkende Marke am Ziel, wie eine Schreibmarke. Der Zeitplan weckt nur zweimal je Sekunde.
private struct Blinkt: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { t in
            RoundedRectangle(cornerRadius: 2).fill(Farbe.t())
                .opacity(Bewegung.still || Int(t.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0 ? 1 : 0.12)
        }
    }
}

// MARK: Blatt

/// Unten der weiße Knopf, der zum Blatt wächst.
private struct Blatt: View {
    @ObservedObject var m: Heft
    @ObservedObject var ui = UI.s

    var body: some View {
        let offen = m.blattTitel != nil
        let form = RoundedRectangle(cornerRadius: offen ? 16 : 13, style: .continuous)
        ZStack(alignment: .top) {
            if offen {
                formular.transition(Bewegung.still ? .opacity : .offset(y: 60).combined(with: .opacity))
            } else {
                Button { m.neueSeite() } label: {
                    HStack(spacing: 8) {
                        Text(m.ziel.isEmpty ? T("Neue Seite ohne Fach", "New page without subject") : T("Neue Seite in \(m.zielName(m.ziel))", "New page in \(m.zielName(m.ziel))"))
                            .lineLimit(1).truncationMode(.middle).font(.system(size: 15, weight: .semibold))
                        Spacer(minLength: 0)
                        Text("⌘N").font(.system(size: 13, weight: .medium)).foregroundColor(Farbe.g(0.55))
                    }.padding(.horizontal, 16).frame(height: 48).contentShape(Rectangle())
                }.buttonStyle(Druck(stufe: 0.965)).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity).frame(height: offen ? 186 : 48, alignment: .top)
        .foregroundColor(Farbe.g())
        .background(form.fill(Farbe.t()))
        .clipShape(form)
        .animation(offen ? Bewegung.gleit : Bewegung.zu, value: offen)
    }

    private var formular: some View {
        let titel = m.blattTitel ?? "", name = m.ziel.isEmpty ? T("ohne Fach", "no subject") : m.zielName(m.ziel)
        return VStack(alignment: .leading, spacing: 0) {
            Titelfeld(m: m, titel: titel).frame(height: 30)
            HStack(spacing: 4) {
                if !m.ziel.isEmpty { Text("in") }
                Text(name).fontWeight(.bold).lineLimit(1).truncationMode(.middle).id(name)
                    .transition(Bewegung.still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            .font(.system(size: 15)).frame(height: 24).clipped().padding(.top, 12)
            .animation(Bewegung.auf, value: name)
            Text(m.blattMeldung ?? m.blattPfad(titel))
                .font(.system(size: 12, weight: m.blattMeldung == nil ? .regular : .semibold)).foregroundColor(Farbe.g(m.blattMeldung == nil ? 0.6 : 1))
                .lineLimit(2).truncationMode(.middle).frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading).padding(.top, 2)
                .schuettel(m.blattN)
            Spacer(minLength: 0)
            HStack {
                Text(T("↑ ↓ Fach wechseln", "↑ ↓ change subject")).font(.system(size: 13)).foregroundColor(Farbe.g(0.6))
                Spacer()
                Button { m.blattAnlegen() } label: {
                    Text(T("Anlegen ⏎", "Create ⏎")).font(.system(size: 13, weight: .semibold)).foregroundColor(Farbe.t())
                        .padding(.horizontal, 13).frame(height: 32).background(zeilenForm.fill(Farbe.g())).contentShape(Rectangle())
                }.buttonStyle(Druck(stufe: 0.94)).accessibilityLabel(T("Seite anlegen", "Create page"))
            }
        }
        .padding(EdgeInsets(top: 18, leading: 18, bottom: 14, trailing: 18)).frame(height: 186)
    }
}

/// AppKit statt TextField: SwiftUI markiert beim Fokus alles, das erste schon getippte Zeichen ginge verloren.
private struct Titelfeld: NSViewRepresentable {
    let m: Heft
    let titel: String

    final class Feld: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let w = self.window else { return }
                w.makeFirstResponder(self)
                self.currentEditor()?.selectedRange = NSRange(location: (self.stringValue as NSString).length, length: 0)
            }
        }
    }

    final class Koord: NSObject, NSTextFieldDelegate {
        let m: Heft
        init(_ m: Heft) { self.m = m }
        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField, m.blattTitel != nil else { return }
            m.blattTitel = f.stringValue; m.blattMeldung = nil
        }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
            switch s {
            case #selector(NSResponder.insertNewline(_:)): m.blattAnlegen()
            case #selector(NSResponder.cancelOperation(_:)): m.blattZu()
            case #selector(NSResponder.moveUp(_:)): m.zielWechseln(-1)
            case #selector(NSResponder.moveDown(_:)): m.zielWechseln(1)
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Koord { Koord(m) }

    func makeNSView(context: Context) -> Feld {
        let f = Feld()
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 24, weight: .bold); f.delegate = context.coordinator
        f.cell?.isScrollable = true; f.cell?.wraps = false
        f.setAccessibilityLabel(T("Titel der neuen Seite", "Title of the new page"))
        return f
    }

    func updateNSView(_ f: Feld, context: Context) {
        f.textColor = Farbe.ng()
        f.placeholderAttributedString = NSAttributedString(string: T("Seitentitel", "Page title"), attributes: [.foregroundColor: Farbe.ng(0.36), .font: NSFont.systemFont(ofSize: 24, weight: .bold)])
        (f.currentEditor() as? NSTextView)?.insertionPointColor = Farbe.ng()
        if f.stringValue != titel {
            f.stringValue = titel
            f.currentEditor()?.selectedRange = NSRange(location: (titel as NSString).length, length: 0)
        }
    }
}
