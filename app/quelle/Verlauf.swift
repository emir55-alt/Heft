// Verlauf einer Seite (⌘Y): Versionen aus Git, Zeilenvergleich alt gegen jetzt, Wiederherstellen als normale Textänderung.
import SwiftUI

final class VerlaufModell: ObservableObject {
    @Published var versionen: [Version] = []
    @Published var wahl: Int?
    @Published var zeilen: [Git.Zeile] = []
    @Published var hinweis: String?
    var alt: String?

    func laden(_ m: Heft) {
        versionen = []; wahl = nil; zeilen = []; alt = nil; hinweis = nil
        guard let s = m.seite else { hinweis = T("Keine Seite offen.", "No page open."); return }
        guard Git.verfuegbar else { hinweis = Git.fehlt; return }
        guard Git.istRepo(s.deletingLastPathComponent()) else { hinweis = T("Dieser Ordner ist kein Git-Repo. ⌘⇧S legt eines an und sichert die erste Version.", "This folder is not a Git repository. ⌘⇧S creates one and saves the first version."); return }
        versionen = Git.versionen(s)
        if !versionen.isEmpty { waehle(0, m) }
        else if Git.ignoriert(s) { hinweis = T("Keine Versionen: Eine .gitignore schließt diese Seite aus.", "No versions: a .gitignore excludes this page.") }
        else { hinweis = T("Noch keine Version dieser Seite. ⌘⇧S sichert eine.", "No version of this page yet. ⌘⇧S saves one.") }
    }

    func waehle(_ i: Int, _ m: Heft) {
        guard i < versionen.count, let s = m.seite else { return }
        wahl = i
        alt = Git.inhalt(versionen[i], bei: s).map { Sichern.lf($0).text }
        zeilen = alt.map { Git.vergleich(alt: $0, neu: m.text) } ?? []
    }

    func neuVergleichen(_ m: Heft) { if let i = wahl { waehle(i, m) } }

    func herstellen(_ m: Heft) { if let a = alt { m.kopfAendern(a); neuVergleichen(m) } }
}

struct VerlaufPanel: View {
    @ObservedObject var m: Heft
    @ObservedObject var v: VerlaufModell
    @ObservedObject var ui = UI.s

    private func datum(_ d: Date) -> String { d.formatted(.dateTime.day().month().year().hour().minute().locale(Locale(identifier: ui.englisch ? "en" : "de"))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(T("Verlauf", "History")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { withAnimation(Bewegung.gleit) { m.verlauf = false } } label: { Zeichen("xmark", 14).frame(width: 22, height: 22) }.buttonStyle(Druck()).accessibilityLabel(T("Schließen", "Close"))
            }
            if let h = v.hinweis {
                Text(h).font(.system(size: 12)).foregroundColor(Farbe.t(0.55)).fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(v.versionen.enumerated()), id: \.offset) { i, x in
                            Button { v.waehle(i, m) } label: {
                                HStack {
                                    Text(x.nachricht).lineLimit(1).font(.system(size: 12.5, weight: v.wahl == i ? .semibold : .regular))
                                    Spacer(minLength: 8)
                                    Text(datum(x.datum)).font(.system(size: 11)).foregroundColor(Farbe.t(0.45))
                                }
                                .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
                                .background(RoundedRectangle(cornerRadius: 7).fill(v.wahl == i ? Farbe.t(0.1) : .clear))
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(maxHeight: 150)
                Text(T("Vergleich: gewählte Version gegen jetzt", "Compare: selected version against now")).font(.system(size: 11)).foregroundColor(Farbe.t(0.4))
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if v.zeilen.allSatisfy({ $0.art == .gleich || $0.art == .luecke }) && v.alt != nil { Text(T("Keine Unterschiede.", "No differences.")).font(.system(size: 12)).foregroundColor(Farbe.t(0.5)) }
                        ForEach(v.zeilen) { z in
                            HStack(alignment: .top, spacing: 6) {
                                Text(z.art == .weg ? "−" : z.art == .neu ? "+" : " ").frame(width: 12)
                                Text(z.text.isEmpty ? " " : z.text).strikethrough(z.art == .weg).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.system(size: 12, weight: z.art == .neu ? .bold : .regular))
                            .foregroundColor(Farbe.t(z.art == .neu ? 0.95 : z.art == .weg ? 0.42 : 0.5))
                            .padding(.vertical, 1).background(z.art == .neu ? Farbe.t(0.08) : .clear)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: .infinity)
                Button { v.herstellen(m) } label: {
                    Text(T("Diese Version wiederherstellen", "Restore this version")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Farbe.g())
                        .frame(maxWidth: .infinity).frame(height: 30).background(Capsule().fill(Farbe.t()))
                }.buttonStyle(Druck()).disabled(v.alt == nil)
            }
        }
        .padding(16).frame(width: 400, height: v.hinweis == nil ? 520 : nil)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16)).tiefe(RoundedRectangle(cornerRadius: 16))
        .foregroundColor(Farbe.t(0.86)).aufquellen()
        .onAppear { v.laden(m) }
        .onChange(of: m.seite) { _, _ in v.laden(m) }
    }
}
