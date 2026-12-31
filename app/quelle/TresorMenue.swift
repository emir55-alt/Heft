// Tresor oben in der Leiste: Der Name zeigt, wo man ist; ein Klick darauf öffnet das Blatt zum Wechseln, Anlegen und Öffnen.
// Gleiches weißes Blatt wie "Neue Seite" unten: eins wächst von unten herauf, dieses von oben herunter.
import SwiftUI

final class TresorModell: ObservableObject {
    enum Schritt { case liste, neu }
    @Published var schritt: Schritt?          // nil = zu
    @Published var name = "" { didSet { if name != oldValue { meldung = nil } } }   // das Textfeld schreibt auch Unverändertes zurück
    @Published var ort = URL(fileURLWithPath: "/")   // hier hinein kommt der neue Tresor
    @Published var meldung: String?
    @Published var n = 0                      // zählt Ablehnungen: löst das Schütteln aus
    @Published private(set) var liste: [URL] = []
    @Published var wahl: Int?                 // Zeile unter ↑/↓: erst die Tresore, dann "Neuer Tresor" und "Ordner öffnen"
    private var pfade: [String]

    init() {
        let heft = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Heft").path
        pfade = merken ? UserDefaults.standard.stringArray(forKey: "tresore") ?? [heft] : []
        aufnehmen(Tresor.wurzel)
    }

    static func gleich(_ a: URL, _ b: URL) -> Bool { a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path }

    /// Neue Tresore kommen ans Ende: Die Reihenfolge springt beim Wechseln nie.
    func aufnehmen(_ u: URL) {
        if !pfade.contains(where: { Self.gleich(URL(fileURLWithPath: $0), u) }) { pfade.append(u.path) }
        frischeAuf()
    }
    /// Nur aus der Liste, der Ordner bleibt unberührt.
    func vergiss(_ u: URL) { pfade.removeAll { $0 == u.path }; frischeAuf() }

    /// Ordner, die gerade fehlen (Platte nicht angesteckt), bleiben gemerkt, aber unsichtbar.
    func frischeAuf() {
        if merken { UserDefaults.standard.set(pfade, forKey: "tresore") }
        liste = pfade.map { URL(fileURLWithPath: $0) }.filter { Tresor.istOrdner($0) }
    }
}

extension Heft {
    func tresorAuf(_ s: TresorModell.Schritt = .liste) {
        blattZu(); UI.s.leisteZu = false
        tresore.frischeAuf(); tresore.wahl = nil
        if s == .neu { tresore.name = ""; tresore.meldung = nil; tresore.ort = Tresor.wurzel.deletingLastPathComponent() }
        withAnimation(Bewegung.gleit) { tresore.schritt = s }
    }

    /// ↑/↓ und ⏎ im Tresormenü.
    func tresorTaste(_ code: UInt16) -> Bool {
        let t = tresore, n = t.liste.count + 2
        switch code {
        case 125, 126:
            let hier = t.liste.firstIndex { TresorModell.gleich($0, Tresor.wurzel) } ?? 0
            withAnimation(Bewegung.druck) { t.wahl = t.wahl.map { max(0, min(n - 1, $0 + (code == 125 ? 1 : -1))) } ?? hier }
        case 36, 76:
            guard let i = t.wahl else { return true }
            if i < t.liste.count { wechsleTresor(t.liste[i]) } else if i == n - 2 { tresorAuf(.neu) } else { ordnerWaehlen() }
        default: return false
        }
        return true
    }

    func tresorZu() {
        guard tresore.schritt != nil else { return }
        withAnimation(Bewegung.zu) { tresore.schritt = nil }
        fokusInsBlatt()
    }

    func tresorAnlegen() {
        let t = tresore, name = t.name.trimmingCharacters(in: .whitespaces), ziel = t.ort.appendingPathComponent(name)
        switch Tresor.pruefeName(name, in: t.ort) {
        case .leer: t.meldung = T("Gib dem Tresor einen Namen.", "Give the vault a name.")
        case .zeichen: t.meldung = T("Ohne / : [ ] | und nicht mit einem Punkt am Anfang.", "Without / : [ ] | and not starting with a dot.")
        case .vorhanden: t.meldung = T("„\(name)“ gibt es dort schon. Nimm „Ordner öffnen“, um ihn zu verwenden.", "“\(name)” already exists there. Use “Open folder” to work in it.")
        case nil:
            do {
                try FileManager.default.createDirectory(at: ziel, withIntermediateDirectories: false)
                wechsleTresor(ziel); return
            } catch { t.meldung = error.localizedDescription }
        }
        t.n += 1
    }

    /// Wo der neue Tresor liegen soll.
    func tresorOrtWaehlen() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = tresore.ort; p.prompt = T("Hier anlegen", "Create Here")
        p.message = T("Wo soll der neue Tresor liegen?", "Where should the new vault go?")
        if p.runModal() == .OK, let u = p.url { tresore.ort = u; tresore.meldung = nil }
    }
}

private func kurz(_ u: URL) -> String { (u.path as NSString).abbreviatingWithTildeInPath }

struct TresorWahl: View {
    @ObservedObject var m: Heft
    @ObservedObject var t: TresorModell
    @ObservedObject var ui = UI.s
    let x: CGFloat, zu: Bool                  // Platz rechts neben dem Leistenknopf; Leiste eingeklappt
    @FocusState private var tippt: Bool
    @Namespace private var wahl

    var body: some View {
        let offen = t.schritt != nil, name = Tresor.wurzel.lastPathComponent
        ZStack(alignment: .topLeading) {
            // Klick daneben schließt, wie bei jedem Menü schon beim Drücken
            if offen { Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { _ in m.tresorZu() }).accessibilityHidden(true) }
            Button { offen ? m.tresorZu() : m.tresorAuf() } label: {
                HStack(spacing: 5) {
                    Text(name).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle).id(name)
                        .transition(Bewegung.still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    Zeichen("chevron.up.chevron.down", 14).foregroundColor(Farbe.t(0.5))
                }
                .frame(height: 32).clipped().contentShape(Rectangle()).animation(Bewegung.auf, value: name)
            }
            .buttonStyle(Druck(stufe: 0.94)).foregroundColor(Farbe.t(0.86))
            .help(T("Tresor wechseln, anlegen oder öffnen", "Switch, create or open a vault"))
            .accessibilityLabel(T("Tresor \(name)", "Vault \(name)"))
            .frame(maxWidth: 300 - x, alignment: .leading)
            .padding(.leading, x).padding(.top, 16)
            .offset(x: zu ? -312 : 0).animation(Bewegung.gleit, value: zu).accessibilityHidden(zu)

            if let s = t.schritt { tafel(s) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func tafel(_ s: TresorModell.Schritt) -> some View {
        let form = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack(alignment: .topLeading) {
            if s == .liste { auswahl.transition(Bewegung.schub(.leading)) } else { formular.transition(Bewegung.schub(.trailing)) }
        }
        .frame(width: 284)
        .foregroundColor(Farbe.g())
        .background(form.fill(Farbe.t())).clipShape(form)
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .padding(.leading, 14).padding(.top, 56)
        .aufquellen(.topLeading)
        .transition(.asymmetric(insertion: .identity, removal: Bewegung.still ? .opacity : .scale(scale: 0.8, anchor: .topLeading).combined(with: .opacity)))
        .accessibilityElement(children: .contain).accessibilityLabel(T("Tresore", "Vaults"))
    }

    // MARK: Liste

    private var auswahl: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { rolle in
                ScrollView {
                    VStack(spacing: 0) { ForEach(t.liste, id: \.path) { u in tresorZeile(u).background { gewaehlt(t.liste.firstIndex(of: u)) } } }
                }
                .scrollIndicators(.never).scrollDisabled(t.liste.count <= 6).frame(height: CGFloat(min(t.liste.count, 6)) * 48)
                .onChange(of: t.wahl) { _, i in if let i, i < t.liste.count { rolle.scrollTo(t.liste[i].path) } }
            }
            Rectangle().fill(Farbe.g(0.1)).frame(height: 1).padding(.horizontal, 12).padding(.vertical, 6)
            zeile("plus", T("Neuer Tresor", "New vault"), T("Ein neuer, leerer Ordner", "A new, empty folder")) { m.tresorAuf(.neu) }.background { gewaehlt(t.liste.count) }
            zeile("folder.open", T("Ordner öffnen", "Open folder"), T("Einer, den du schon hast", "One you already have")) { m.ordnerWaehlen() }.background { gewaehlt(t.liste.count + 1) }
        }.padding(.vertical, 8)
    }

    /// Nur mit den Pfeilen zu sehen, nie unter der Maus.
    @ViewBuilder private func gewaehlt(_ i: Int?) -> some View {
        if let i, i == t.wahl { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Farbe.g(0.1)).matchedGeometryEffect(id: "wahl", in: wahl).padding(.horizontal, 8) }
    }

    private func tresorZeile(_ u: URL) -> some View {
        let hier = TresorModell.gleich(u, Tresor.wurzel)
        return Button { m.wechsleTresor(u) } label: {
            HStack(spacing: 10) {
                beschriftung(u.lastPathComponent, kurz(u))
                Spacer(minLength: 0)
                if hier { Zeichen("checkmark", 18) }
            }.padding(.horizontal, 16).frame(height: 48).contentShape(Rectangle())
        }
        .buttonStyle(Druck(stufe: 0.965)).accessibilityAddTraits(hier ? .isSelected : [])
        .contextMenu {
            Button(T("Im Finder zeigen", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            if !hier { Button(T("Aus der Liste entfernen", "Remove from List")) { withAnimation(Bewegung.zu) { t.vergiss(u) } } }
        }
    }

    private func zeile(_ zeichen: String, _ titel: String, _ was: String, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            HStack(spacing: 10) {
                Zeichen(zeichen, 20)
                beschriftung(titel, was)
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).frame(height: 48).contentShape(Rectangle())
        }.buttonStyle(Druck(stufe: 0.965))
    }

    private func beschriftung(_ oben: String, _ unten: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(oben).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            Text(unten).font(.system(size: 11.5)).foregroundColor(Farbe.g(0.6)).lineLimit(1).truncationMode(.middle)
        }
    }

    // MARK: Neuer Tresor

    private var formular: some View {
        let name = t.name.trimmingCharacters(in: .whitespaces)
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Bewegung.gleit) { t.schritt = .liste } } label: {
                HStack(spacing: 4) { Zeichen("chevron.left", 14); Text(T("Tresore", "Vaults")).font(.system(size: 13)) }
                    .foregroundColor(Farbe.g(0.6)).frame(height: 28).contentShape(Rectangle())
            }.buttonStyle(Druck(stufe: 0.94)).padding(.leading, -3)
            TextField("", text: $t.name, prompt: Text(T("Name des Tresors", "Vault name")).foregroundColor(Farbe.g(0.36)))
                .textFieldStyle(.plain).font(.system(size: 24, weight: .bold)).tint(Farbe.g()).focused($tippt)
                .onSubmit { m.tresorAnlegen() }.frame(height: 30).padding(.top, 6)
                .accessibilityLabel(T("Name des neuen Tresors", "Name of the new vault"))
            Button { m.tresorOrtWaehlen() } label: {
                HStack(spacing: 4) {
                    Text("in"); Text(t.ort.path == NSHomeDirectory() ? T("deinem Benutzerordner", "your home folder") : t.ort.lastPathComponent).fontWeight(.bold).lineLimit(1).truncationMode(.middle)
                    Zeichen("chevron.up.chevron.down", 13).foregroundColor(Farbe.g(0.6))
                }.font(.system(size: 15)).frame(height: 24).contentShape(Rectangle())
            }.buttonStyle(Druck(stufe: 0.94)).padding(.top, 12).help(T("Anderen Ort wählen", "Choose another place"))
            Text(t.meldung ?? kurz(t.ort.appendingPathComponent(name.isEmpty ? T("Name", "name") : name)))
                .font(.system(size: 12, weight: t.meldung == nil ? .regular : .semibold)).foregroundColor(Farbe.g(t.meldung == nil ? 0.6 : 1))
                .lineLimit(t.meldung == nil ? 1 : 2).truncationMode(.middle).frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading).padding(.top, 2)
                .schuettel(t.n)
            HStack {
                Spacer()
                Button { m.tresorAnlegen() } label: {
                    Text(T("Anlegen ⏎", "Create ⏎")).font(.system(size: 13, weight: .semibold)).foregroundColor(Farbe.t())
                        .padding(.horizontal, 13).frame(height: 32).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Farbe.g())).contentShape(Rectangle())
                }.buttonStyle(Druck(stufe: 0.94)).accessibilityLabel(T("Tresor anlegen", "Create vault"))
            }.padding(.top, 10)
        }
        .padding(EdgeInsets(top: 10, leading: 18, bottom: 14, trailing: 18))
        .onAppear { DispatchQueue.main.async { tippt = true } }
    }
}
