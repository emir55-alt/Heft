// Graph-Ansicht: Seiten als Punkte, [[Verweise]] als Linien. Daten kommen vom Kern ("graph"), Layout und Zeichnen sind hier.
// Der Zeitgeber läuft nur, solange sich etwas bewegt (Layout, Kamera, Hervorhebung); in Ruhe ist er aus.
import SwiftUI
import AppKit

final class GraphModell: ObservableObject {
    struct Knoten { var id: String, titel: String, ordner: String, grad: Int, x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, licht = 1.0, ziel = 1.0, grau = 1.0, fix = false, zx = 0.0, zy = 0.0, arm = 0 }
    @Published private(set) var tick = 0
    @Published private(set) var laedt = false   // Skelett bis die Daten da sind (mind. 250 ms)
    @Published var verdeckt = false                // Fenster nicht zu sehen: kein Neuzeichnen
    private(set) var knoten: [Knoten] = []
    private(set) var kanten: [(Int, Int)] = []
    private(set) var gruppen: [[Int]] = []      // Seiten je Ordner ab dreien, für den Nebel
    private(set) var mittelGrad = 0.0           // Verbindungen je Seite im Schnitt
    private(set) var nachGrad: [Int] = []       // meistverbundene zuerst: bekommen als Erste ihren Namen
    private var nachbarn: [[Int]] = []
    var zoom = 1.0, px = 0.0, py = 0.0          // Bildschirm = Mitte + (Welt * zoom) + (px, py)
    var groesse = CGSize(width: 900, height: 600)
    private(set) var passZoom = 1.0             // Zoom, bei dem alles ins Bild passt: Namen blenden erst beim Hineinzoomen ein
    var randOben = 64.0
    private(set) var hover: Int?
    private var gezogen: Int?
    private var kameraFrei = false              // Nutzer hat gezoomt/verschoben: Kamera folgt dem Layout nicht mehr
    private(set) var alpha = 0.0
    private var alphaZiel = 0.0
    private var fallStart = 0.0
    private let antrieb = Antrieb()
    private(set) var ticks = 0
    var onClick: (String) -> Void = { _ in }
    // Namen als Bild: Setzen und Glyphen malen kosteten je Bild mehr als alles andere. Deckkraft kommt beim Zeichnen dazu.
    private struct NameSchluessel: Hashable { let titel: String, fett: Bool, hell: Bool, dichte: CGFloat, viertel: Int }
    private var namen: [NameSchluessel: Image] = [:]
    private var namenMass: [NameSchluessel: CGSize] = [:]
    /// `viertel`: um so viele Viertelpixel nach rechts gesetzt. So gleitet auch SwiftUI-Text; in ganzen Pixeln ruckeln die Namen beim Drehen.
    func name(_ titel: String, fett: Bool, hell: Bool, dichte: CGFloat, viertel: Int) -> (Image, CGSize) {
        let s = NameSchluessel(titel: titel, fett: fett, hell: hell, dichte: dichte, viertel: viertel)
        if let b = namen[s] { return (b, namenMass[s]!) }
        let r = ImageRenderer(content: Text(titel).font(.system(size: 11.5, weight: fett ? .semibold : .regular)).foregroundColor(Color(white: hell ? 0 : 1))
            .transformEffect(CGAffineTransform(translationX: Double(viertel) / 4 / dichte, y: 0)).padding(.trailing, 1 / dichte))   // padding(.leading) rundet SwiftUI auf ganze Pixel
        r.scale = dichte
        let cg = r.cgImage
        let b = cg.map { Image(decorative: $0, scale: dichte) } ?? Image(decorative: "")
        let m = cg.map { CGSize(width: Double($0.width) / dichte, height: Double($0.height) / dichte) } ?? .zero
        namen[s] = b; namenMass[s] = m
        return (b, m)
    }
    struct ArmSchluessel: Equatable { let R, sichtbar: Double, dunkel: Bool, zahl, teile: Int }
    private var arm: (s: ArmSchluessel, bild: Image?, halb: Double)?
    /// Ungedreht gemalt, ein Pixel je zwei Punkte (die Wolken sind weich). Erst wenn sich zwei Bilder lang nichts ändert,
    /// sonst würde beim Zoomen jedes Mal neu gemalt; nil = einzeln zeichnen (auch wenn es zu groß würde).
    func armBild(_ s: ArmSchluessel, _ male: (CGContext, Double) -> Void) -> (bild: Image, halb: Double)? {
        let halb = 1.4 * s.R
        if let a = arm, a.s == s {
            if let b = a.bild { return (b, halb) }
            let n = Int(halb.rounded(.up))
            guard n > 0, n <= 1536, let k = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            k.translateBy(x: 0, y: Double(n)); k.scaleBy(x: Double(n) / (2 * halb), y: -Double(n) / (2 * halb))
            if s.dunkel { k.setBlendMode(.plusLighter) }
            male(k, halb)
            guard let cg = k.makeImage() else { return nil }
            let b = Image(decorative: cg, scale: 1); arm = (s, b, halb); return (b, halb)
        }
        arm = (s, nil, halb); return nil
    }
    static let fallDauer = 0.6

    var laeuft: Bool { antrieb.laeuft }

    // Galaxie dreht sich langsam um die Mitte; bei Hover/Ziehen bremst sie weich ab. Läuft nur, solange die Ansicht sichtbar ist (TimelineView).
    private(set) var drehung = 0.0
    private(set) var armRadius = 0.0, armZahl = 0
    private var tempo = 0.0, zuletztZeit = 0.0
    private(set) var zeit = 0.0                    // eigene Uhr für Funkeln und Atmen: springt nach einer Pause nicht
    /// Nichts als Drehen und Funkeln, höchstens ein drittel Punkt je Bild: 30 Bilder reichen dafür und kosten ein Viertel.
    @Published private(set) var ruhig = false
    private var regung = 0.0
    private func rege() { regung = CACurrentMediaTime(); if ruhig { ruhig = false } }
    func fortschreiten(_ t: Double) {
        let dt = min(max(t - zuletztZeit, 0), 0.1); zuletztZeit = t
        zeit += dt
        if antrieb.laeuft || hover != nil || gezogen != nil { regung = CACurrentMediaTime() }
        else if !ruhig, CACurrentMediaTime() - regung > 1.5 { DispatchQueue.main.async { self.ruhig = true } }
        let ziel = hover != nil || gezogen != nil || Bewegung.still ? 0 : 2 * Double.pi / 300
        tempo += (ziel - tempo) * min(dt * 2.5, 1)
        drehung += tempo * dt
    }

    func lade(wurzel: URL) async {
        let t0 = CACurrentMediaTime()
        if knoten.isEmpty { laedt = true }
        let r = await Task.detached { Kern.rufe(["graph", wurzel.path, ""]) }.value
        let rest = 0.25 - (CACurrentMediaTime() - t0)
        if laedt && rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1e9)) }
        setze(r)
        withAnimation(Bewegung.ueber) { laedt = false }
    }

    func setze(_ r: [String: Any]) {
        namen = [:]; namenMass = [:]
        let ks = (r["knoten"] as? [[String: Any]]) ?? []
        let ordner = Array(Set(ks.compactMap { $0["ordner"] as? String })).sorted()
        knoten = ks.enumerated().map { i, k in
            var n = Knoten(id: k["id"] as? String ?? "", titel: k["titel"] as? String ?? "", ordner: k["ordner"] as? String ?? "", grad: k["grad"] as? Int ?? 0)
            // Ordner nur über vier Graustufen; Start dicht an der Mitte (goldener Winkel), von dort "fällt" das Layout auf
            n.grau = [1.0, 0.78, 0.6, 0.45][(ordner.firstIndex(of: n.ordner) ?? 0) % 4]
            let w = Double(i) * 2.39996, rr = 6 * Double(i + 1).squareRoot()
            n.x = cos(w) * rr; n.y = sin(w) * rr
            return n
        }
        // Spiralarme: jedes oberste Fach bekommt einen Arm, Unterordner liegen darauf nebeneinander und bilden Sternhaufen
        let faecher = Array(Set(knoten.map { $0.ordner.split(separator: "/").first.map(String.init) ?? "" })).sorted()
        let R = 18 * Double(max(knoten.count, 4)).squareRoot()
        armRadius = R; armZahl = faecher.count
        for (f, fach) in faecher.enumerated() {
            let ids = knoten.indices.filter { (knoten[$0].ordner.split(separator: "/").first.map(String.init) ?? "") == fach }
                .sorted { (knoten[$0].ordner, knoten[$0].id) < (knoten[$1].ordner, knoten[$1].id) }
            let basis = 2 * Double.pi * Double(f) / Double(max(faecher.count, 1))
            for (j, i) in ids.enumerated() {
                let t = (Double(j) + 0.5) / Double(ids.count)
                let r = R * (0.14 + 0.86 * t), w = basis + 2.4 * t
                let h1 = Galaxie.hash(i * 2 + 1) - 0.5, h2 = Galaxie.hash(i * 2 + 2) - 0.5
                let quer = R * 0.16 * (0.35 + t) * h1
                knoten[i].zx = cos(w) * r - sin(w) * quer + h2 * 10
                knoten[i].zy = sin(w) * r + cos(w) * quer + h2 * 10
                knoten[i].arm = f
            }
        }
        let idx = Dictionary(uniqueKeysWithValues: knoten.enumerated().map { ($1.id, $0) })
        kanten = ((r["kanten"] as? [[String: Any]]) ?? []).compactMap { k in
            guard let a = (k["von"] as? String).flatMap({ idx[$0] }), let b = (k["nach"] as? String).flatMap({ idx[$0] }) else { return nil }
            return (a, b)
        }
        gruppen = Dictionary(grouping: knoten.indices, by: { knoten[$0].ordner }).values.filter { $0.count >= 3 }
        mittelGrad = Double(knoten.reduce(0) { $0 + $1.grad }) / Double(max(knoten.count, 1))
        nachGrad = knoten.indices.sorted { (knoten[$1].grad, $0) < (knoten[$0].grad, $1) }
        nachbarn = Array(repeating: [], count: knoten.count)
        for (a, b) in kanten { nachbarn[a].append(b); nachbarn[b].append(a) }
        hover = nil; gezogen = nil; kameraFrei = false; zoom = 1; px = 0; py = 0
        alpha = 1; alphaZiel = 0
        fallStart = CACurrentMediaTime()
        if Bewegung.still {
            for _ in 0..<500 { schritt() }
            alpha = 0; fitte(1); tick += 1
        } else { wecke() }
    }

    // MARK: Layout (Abstoßung, Federn an Kanten, Zentrierung, Dämpfung)

    func schritt() {
        let n = knoten.count
        guard n > 0 else { return }
        alpha += (alphaZiel - alpha) * 0.03
        let (fx, fy) = Self.abstossung(knoten.map { Float($0.x) }, knoten.map { Float($0.y) }, 60 * Float(alpha))
        knoten.withUnsafeMutableBufferPointer { k in
            for i in 0..<n { k[i].vx += Double(fx[i]); k[i].vy += Double(fy[i]) }
            for (a, b) in kanten {
                let dx = k[b].x - k[a].x, dy = k[b].y - k[a].y
                let d = max((dx * dx + dy * dy).squareRoot(), 0.01)
                // Viele Verweise teilen sich die Federkraft: ungeteilt schaukelt sich das Layout auf und alle Seiten fliegen aus dem Bild
                let f = (d - 55) / d * 0.35 * min(1, 4 / Double(max(nachbarn[a].count, nachbarn[b].count))) * alpha
                k[a].vx += dx * f; k[a].vy += dy * f; k[b].vx -= dx * f; k[b].vy -= dy * f
            }
            for i in 0..<n {
                k[i].vx += (k[i].zx - k[i].x) * 0.035 * alpha; k[i].vy += (k[i].zy - k[i].y) * 0.035 * alpha
                if k[i].fix { k[i].vx = 0; k[i].vy = 0; continue }
                k[i].vx *= 0.6; k[i].vy *= 0.6
                k[i].x += k[i].vx; k[i].y += k[i].vy
            }
        }
    }

    /// Jeder stößt jeden ab, Kraft w/d² (Abstand mindestens 5). Acht Paare zugleich: einzeln brauchten 2000 Seiten mehr als ein halbes Bild.
    nonisolated static func abstossung(_ xs: [Float], _ ys: [Float], _ staerke: Float) -> (x: [Float], y: [Float]) {
        typealias V = SIMD8<Float>
        let n = xs.count, fuell = [Float](repeating: 1e15, count: 8)   // so weit weg, dass von den Füllplätzen keine Kraft kommt
        let x = xs + fuell, y = ys + fuell, b = MemoryLayout<Float>.stride
        var fx = [Float](repeating: 0, count: n + 8), fy = fx
        let stufe = V(0, 1, 2, 3, 4, 5, 6, 7)
        x.withUnsafeBytes { x in y.withUnsafeBytes { y in fx.withUnsafeMutableBytes { fx in fy.withUnsafeMutableBytes { fy in
            for i in 0..<n {
                let xi = x.load(fromByteOffset: i * b, as: Float.self), yi = y.load(fromByteOffset: i * b, as: Float.self)
                var sx = V.zero, sy = V.zero, j = i + 1
                while j < n {
                    var dx = x.loadUnaligned(fromByteOffset: j * b, as: V.self) - xi, dy = y.loadUnaligned(fromByteOffset: j * b, as: V.self) - yi
                    let d2 = dx * dx + dy * dy, nah = d2 .< 1
                    dx.replace(with: (Float(i - j) - stufe) * 0.01 + 0.1, where: nah); dy.replace(with: 0.1, where: nah)
                    let w = staerke / d2.replacing(with: 25, where: d2 .< 25)
                    dx *= w; dy *= w
                    sx -= dx; sy -= dy
                    fx.storeBytes(of: fx.loadUnaligned(fromByteOffset: j * b, as: V.self) + dx, toByteOffset: j * b, as: V.self)
                    fy.storeBytes(of: fy.loadUnaligned(fromByteOffset: j * b, as: V.self) + dy, toByteOffset: j * b, as: V.self)
                    j += 8
                }
                fx.storeBytes(of: fx.load(fromByteOffset: i * b, as: Float.self) + sx.sum(), toByteOffset: i * b, as: Float.self)
                fy.storeBytes(of: fy.load(fromByteOffset: i * b, as: Float.self) + sy.sum(), toByteOffset: i * b, as: Float.self)
            }
        } } } }
        return (fx, fy)
    }

    // MARK: Kamera

    /// Zoom und Verschiebung so, dass alles ins Fenster passt (`t` = Anteil des Weges, 1 = sofort).
    private func fitte(_ t: Double) {
        guard !knoten.isEmpty else { return }
        let n = Double(knoten.count)
        let mx = knoten.reduce(0) { $0 + $1.x } / n, my = knoten.reduce(0) { $0 + $1.y } / n
        let r = max(knoten.map { hypot($0.x - mx, $0.y - my) }.max()!, 30)
        let aw = groesse.width - 100, ah = groesse.height - randOben - 40
        let z = min(max(min(aw, ah) / (2 * r), 0.1), 1.6)
        let (cs, sn) = (cos(drehung), sin(drehung))
        let tx = -(mx * cs - my * sn) * z, ty = -(mx * sn + my * cs) * z + (randOben - 20) / 2
        passZoom = z
        zoom += (z - zoom) * t; px += (tx - px) * t; py += (ty - py) * t
    }

    private func kameraFern(_ anteil: Double) -> Bool {
        guard !kameraFrei, !knoten.isEmpty else { return false }
        let (z, x, y) = (zoom, px, py)
        fitte(anteil)
        let fern = abs(zoom - z) > 0.0005 || abs(px - x) > 0.05 || abs(py - y) > 0.05
        return fern
    }

    func bildschirm(_ x: Double, _ y: Double) -> CGPoint {
        let (cs, sn) = (cos(drehung), sin(drehung))
        return CGPoint(x: groesse.width / 2 + (x * cs - y * sn) * zoom + px, y: groesse.height / 2 + (x * sn + y * cs) * zoom + py)
    }
    func welt(_ p: CGPoint) -> (Double, Double) {
        let (x, y) = ((p.x - groesse.width / 2 - px) / zoom, (p.y - groesse.height / 2 - py) / zoom)
        let (cs, sn) = (cos(drehung), sin(drehung))
        return (x * cs + y * sn, -x * sn + y * cs)
    }

    /// Wie wichtig eine Seite ist: Wurzel ihrer Verbindungen. Sind im Schnitt alle stark verbunden, zählt nur noch, was herausragt.
    func gewicht(_ k: Knoten, ab: Double = 6) -> Double { (Double(k.grad) * Self.belichtung(mittelGrad, ab)).squareRoot() }
    func radius(_ k: Knoten) -> Double { 3 + gewicht(k) * 1.7 }
    /// Belichtung: Höfe und Fäden addieren sich, viele auf kleiner Fläche brennen zu Weiß aus. Bis zur Last eines üblichen Tresors 1.
    static func belichtung(_ last: Double, _ ueblich: Double) -> Double { min(1, ueblich / max(last, 0.001)) }

    /// Scheinbare Größe 0...1 beim Auftauchen (Feder mit leichtem Überschwung).
    func erscheinen() -> Double { Bewegung.still ? 1 : min(Bewegung.wert(Bewegung.aufF, CACurrentMediaTime() - fallStart), 1.15) }

    // MARK: Zeitgeber

    func wecke() {
        guard !Bewegung.still else { return }
        rege()
        antrieb.los { [weak self] dt in self?.takt(dt) ?? false }
    }

    /// Neu gezeichnet wird ohnehin je Bild (TimelineView), `tick` braucht nur das stehende Bild bei reduzierter Bewegung.
    private func takt(_ dt: Double) -> Bool {
        var bewegt = false
        if alpha > 0.004 || alphaZiel > 0 {
            // nach Zeit, nicht nach Bildern: 60 und 120 Hz gleich schnell; bei sehr vielen Seiten lieber langsamer als ruckelnd
            let t0 = CACurrentMediaTime()
            for _ in 0..<min(max(Int((dt * 240).rounded()), 1), 8) { schritt(); if CACurrentMediaTime() - t0 > 0.002 { break } }
            bewegt = true
        }
        if CACurrentMediaTime() - fallStart < 0.9 { bewegt = true }
        if kameraFern(1 - pow(0.8, dt * 60)) { bewegt = true }
        let blende = 1 - pow(0.72, dt * 60)
        for i in knoten.indices where abs(knoten[i].licht - knoten[i].ziel) > 0.004 {
            knoten[i].licht += (knoten[i].ziel - knoten[i].licht) * blende; bewegt = true
        }
        for i in knoten.indices where knoten[i].licht != knoten[i].ziel && abs(knoten[i].licht - knoten[i].ziel) <= 0.004 { knoten[i].licht = knoten[i].ziel }
        ticks += 1
        return bewegt
    }

    // MARK: Eingaben

    func treffer(_ p: CGPoint) -> Int? {
        var best: (Int, Double)?
        for (i, k) in knoten.enumerated() {
            let s = bildschirm(k.x, k.y), d = hypot(s.x - p.x, s.y - p.y), r = radius(k) * zoom.squareRoot() + 4
            if d <= r, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    func setzeHover(_ i: Int?) {
        guard i != hover else { return }
        hover = i
        let nah: Set<Int> = i.map { Set(nachbarn[$0] + [$0]) } ?? []
        for j in knoten.indices { knoten[j].ziel = i == nil || nah.contains(j) ? 1 : 0.18 }
        if Bewegung.still { for j in knoten.indices { knoten[j].licht = knoten[j].ziel }; tick += 1 } else { wecke() }
    }

    func ziehenStart(_ i: Int) { gezogen = i; knoten[i].fix = true; alphaZiel = 0.3; wecke() }
    func ziehen(_ p: CGPoint) {
        guard let i = gezogen else { return }
        let w = welt(p); knoten[i].x = w.0; knoten[i].y = w.1
        if Bewegung.still { tick += 1 }
    }
    func ziehenEnde() { if let i = gezogen { knoten[i].fix = false }; gezogen = nil; alphaZiel = 0; if Bewegung.still { for _ in 0..<200 { schritt() }; tick += 1 } else { wecke() } }

    func schiebe(_ dx: Double, _ dy: Double) { rege(); kameraFrei = true; px += dx; py += dy; if Bewegung.still || verdeckt { tick += 1 } }
    func zoome(_ faktor: Double, um p: CGPoint) {
        rege()
        kameraFrei = true
        let z = min(max(zoom * faktor, 0.1), 8), f = z / zoom
        let cx = p.x - groesse.width / 2, cy = p.y - groesse.height / 2
        px = cx - (cx - px) * f; py = cy - (cy - py) * f; zoom = z; if Bewegung.still || verdeckt { tick += 1 }
    }
    func klick(_ i: Int) { onClick(knoten[i].id) }
}

struct GraphAnsicht: View {
    @ObservedObject var m: Heft
    @ObservedObject var g: GraphModell
    @ObservedObject var ui = UI.s

    var body: some View {
        // Volle Bildrate, solange sich etwas regt; danach 30 (GraphModell.ruhig). Reduzierte Bewegung oder nicht im Blick = stehendes Bild.
        TimelineView(.animation(minimumInterval: g.ruhig ? 1 / 30 : nil, paused: Bewegung.still || g.verdeckt)) { tl in
            Canvas { c, size in
                _ = g.tick
                if g.groesse != size { DispatchQueue.main.async { g.groesse = size } }
                g.fortschreiten(tl.date.timeIntervalSinceReferenceDate)
                zeichne(&c, size, g.zeit)
            }
        }
        .overlay(GraphEingaben(g: g))
        .overlay { if g.laedt { Skelett(zeilen: 5).frame(width: 260, height: 90).transition(.opacity) } else if g.knoten.isEmpty { Text(T("Noch keine Seiten", "No pages yet")).font(.system(size: 13)).foregroundColor(Farbe.t(0.4)) } }
        .background(Color(nsColor: Farbe.grund))
        .task { await g.lade(wurzel: Tresor.wurzel) }
    }

    private func zeichne(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let dunkel = !ui.hell
        // Feste Farbe statt Farbe.t: dynamische NSColors löst SwiftUI bei jedem Strich neu auf (waren 95 % der Zeichenzeit)
        func f(_ a: Double) -> Color { Color(white: dunkel ? 1 : 0, opacity: a) }
        let glut = dunkel ? Galaxie.glutHell : Galaxie.glutDunkel
        let blau = dunkel ? Galaxie.glutBlau : glut
        let warm = dunkel ? Galaxie.glutWarm : glut
        let violett = dunkel ? Galaxie.glutViolett : glut
        let dichte = c.environment.displayScale
        if dunkel { c.blendMode = .plusLighter }
        var k = c   // eine Kopie für alle Höfe: je Hof eine neue kostete eine Zuweisung
        var aufgeloest: [ObjectIdentifier: GraphicsContext.ResolvedImage] = [:]
        func wolke(_ bild: Galaxie.Glut, _ p: CGPoint, _ r: Double, _ a: Double) {
            guard a > 0.002, r > 0.5 else { return }
            k.opacity = min(a, 1); let b = bild.bild(2 * r * dichte), id = ObjectIdentifier(b.cg)
            let fertig = aufgeloest[id] ?? c.resolve(b.bild); aufgeloest[id] = fertig
            k.draw(fertig, in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
        func leuchte(_ p: CGPoint, _ r: Double, _ a: Double) { if a > 0.003 { wolke(glut, p, r, a) } }

        // Sternenhimmel: Parallaxe beim Schieben, dreht ein Drittel so schnell, funkelt
        let mitte = CGPoint(x: size.width / 2, y: size.height / 2)
        let (ds, dc) = (sin(g.drehung * 0.35), cos(g.drehung * 0.35))
        let span = max(size.width, size.height) * 1.5
        // Scheiben gleicher Helligkeit (auf 1/128 genau) in einen Pfad: ein Strich je Stern war zu teuer
        var punkte: [Int: Path] = [:], kreuze: [Int: Path] = [:]
        func scheibe(_ p: CGPoint, _ r: Double, _ a: Double) { punkte[Int((a * 128).rounded()), default: Path()].addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        func fuelle() { for (a, p) in punkte { c.fill(p, with: .color(f(Double(a) / 128))) }; punkte = [:] }
        for st in Galaxie.himmel {
            var x = (st.x * span + g.px * 0.06 * st.tiefe).truncatingRemainder(dividingBy: span), y = (st.y * span + g.py * 0.06 * st.tiefe).truncatingRemainder(dividingBy: span)
            if x < 0 { x += span }; if y < 0 { y += span }
            x -= span / 2; y -= span / 2
            let p = CGPoint(x: mitte.x + x * dc - y * ds, y: mitte.y + x * ds + y * dc)
            guard p.x > -4, p.y > -4, p.x < size.width + 4, p.y < size.height + 4 else { continue }
            let a = st.a * (0.55 + 0.45 * sin(t * st.f + st.phase))
            scheibe(p, st.r, a)
            if st.r > 1.0 { leuchte(p, st.r * 4, a * 0.25) }
            if st.r > 1.35 {   // helle Sterne: feines Kreuz
                var k = kreuze[Int((a * 0.35 * 256).rounded()), default: Path()]; k.move(to: CGPoint(x: p.x - st.r * 5, y: p.y)); k.addLine(to: CGPoint(x: p.x + st.r * 5, y: p.y))
                k.move(to: CGPoint(x: p.x, y: p.y - st.r * 5)); k.addLine(to: CGPoint(x: p.x, y: p.y + st.r * 5))
                kreuze[Int((a * 0.35 * 256).rounded())] = k
            }
        }
        fuelle()
        for (a, k) in kreuze { c.stroke(k, with: .color(f(Double(a) / 256)), lineWidth: 0.5) }
        guard !g.knoten.isEmpty else { return }

        let auf = g.erscheinen(), zoom = g.zoom, sz = zoom.squareRoot()
        let schirm = g.knoten.map { g.bildschirm($0.x, $0.y) }
        let z0 = g.bildschirm(0, 0)
        func punkt(_ i: Int) -> CGPoint { CGPoint(x: z0.x + (schirm[i].x - z0.x) * min(auf, 1.1), y: z0.y + (schirm[i].y - z0.y) * min(auf, 1.1)) }
        let sichtbar = min(max(auf, 0), 1)

        // Kern der Galaxie und ein Nebel je Ordner
        let n = Double(g.knoten.count)
        let mx = g.knoten.reduce(0) { $0 + $1.x } / n, my = g.knoten.reduce(0) { $0 + $1.y } / n
        let ausdehnung = g.knoten.reduce(0) { $0 + hypot($1.x - mx, $1.y - my) } / n
        let kernP = g.bildschirm(mx, my)
        wolke(blau, kernP, ausdehnung * 2.4 * zoom * sichtbar, 0.10 * sichtbar)
        wolke(warm, kernP, ausdehnung * 0.9 * zoom * sichtbar, 0.22 * sichtbar)
        leuchte(kernP, ausdehnung * 0.3 * zoom * sichtbar, 0.25 * sichtbar)

        // Spiralarme unabhängig von den Seiten: Staubband plus Nebelwolken entlang derselben Kurve wie das Layout
        if g.armZahl > 0 {
            var band = Path(), hell = Path()
            let teile = max(260, 1800 / g.armZahl)
            let arme = Galaxie.arme(g.armZahl, teile), (cs, sn) = (cos(g.drehung), sin(g.drehung))
            let R = max(g.armRadius, ausdehnung * 1.75)   // Abstoßung schiebt Seiten über den Zielradius hinaus
            // Die 400 Armwolken drehen sich nur starr mit: in Ruhe als ein Bild gemalt statt einzeln
            func armRadiusWolke(_ k: Galaxie.Korn) -> Double { R * (0.10 + 0.12 * k.sw) * zoom * sichtbar }
            let lage = g.armBild(GraphModell.ArmSchluessel(R: R * zoom, sichtbar: sichtbar, dunkel: dunkel, zahl: g.armZahl, teile: teile)) { k, halb in
                for a in 0..<g.armZahl {
                    for j in stride(from: 0, to: teile, by: 9) {
                        let w = arme[a * teile + j], r = armRadiusWolke(w)
                        let b = (w.sw < 0.55 ? blau : violett).bild(r).cg
                        k.setAlpha((0.11 - 0.06 * w.tt) * sichtbar)
                        k.draw(b, in: CGRect(x: halb + w.x * R * zoom - r, y: halb + w.y * R * zoom - r, width: 2 * r, height: 2 * r))
                    }
                }
            }
            if let lage {
                var d = c; d.translateBy(x: z0.x, y: z0.y); d.rotate(by: .radians(g.drehung))
                d.draw(lage.bild, in: CGRect(x: -lage.halb, y: -lage.halb, width: 2 * lage.halb, height: 2 * lage.halb))
            }
            for a in 0..<g.armZahl {
                for j in 0..<teile {
                    let k = arme[a * teile + j], tt = k.tt, sw = k.sw
                    let q = CGPoint(x: z0.x + (k.x * cs - k.y * sn) * R * zoom, y: z0.y + (k.x * sn + k.y * cs) * R * zoom)
                    if j % 9 == 0, lage == nil {
                        wolke(sw < 0.55 ? blau : violett, q, armRadiusWolke(k), (0.11 - 0.06 * tt) * sichtbar)
                    }
                    let rr = k.rr * sichtbar
                    let el = CGRect(x: q.x - rr, y: q.y - rr, width: 2 * rr, height: 2 * rr)
                    if sw > 0.93 { hell.addEllipse(in: el.insetBy(dx: -0.3, dy: -0.3)) } else { band.addEllipse(in: el) }
                }
            }
            c.fill(band, with: .color(f(0.38 * sichtbar)))
            c.fill(hell, with: .color(f(0.8 * sichtbar)))
        }

        // Nebel und Sternenstaub entlang der Arme: jeder Stern trägt eine Wolke und einen Schwarm winziger Sterne
        // Ab 400 Seiten überdecken sich die Wolken ohnehin: weniger, dafür dichtere. Sonst füllt die GPU dieselben Pixel tausendfach
        let halbmesser = max(ausdehnung * zoom, 1)
        func hofMass(_ k: GraphModell.Knoten) -> Double { 3.2 + g.gewicht(k) * 0.9 }
        let haufen = g.gruppen.map { ids in
            let gx = ids.reduce(0.0) { $0 + g.knoten[$1].x } / Double(ids.count), gy = ids.reduce(0.0) { $0 + g.knoten[$1].y } / Double(ids.count)
            return (x: gx, y: gy, r: (ids.reduce(0.0) { $0 + hypot(g.knoten[$1].x - gx, g.knoten[$1].y - gy) } / Double(ids.count) * 1.6 + 40) * zoom)
        }
        // Alles Weiche zusammen (Höfe, Nebel je Seite und je Ordner): Fläche mal Deckkraft, gemessen an der Fläche der Galaxie
        let weich = g.knoten.reduce(0) { $0 + pow(g.radius($1) * sz * hofMass($1), 2) * $1.grau * 0.55 + pow(53 * zoom, 2) * 0.05 } + haufen.reduce(0) { $0 + $1.r * $1.r * 0.08 }
        let licht = GraphModell.belichtung(weich / (halbmesser * halbmesser), 5.5)
        let fadenLicht = GraphModell.belichtung(Double(g.kanten.count) / halbmesser, 4)
        var staub = Path()
        let jede = (g.knoten.count + 399) / 400, koerner = min(6, max(1, 6000 / g.knoten.count))
        for i in g.knoten.indices {
            let p = punkt(i)
            guard p.x > -200, p.y > -200, p.x < size.width + 200, p.y < size.height + 200 else { continue }
            let h = Galaxie.hash(i &* 7 &+ 3)
            let atem = 1 + 0.12 * sin(t * 0.35 + Double(i) * 0.7)
            if i % jede == 0 { wolke(h < 0.5 ? blau : violett, p, (38 + 30 * h) * zoom * atem * sichtbar, 0.05 * Double(jede) * sichtbar * licht) }
            for s in 0..<koerner {
                let a = Galaxie.hash(i &* 13 &+ s) * 6.283, d = (8 + 34 * Galaxie.hash(i &* 17 &+ s &+ 5)) * zoom * sichtbar
                let q = CGPoint(x: p.x + cos(a + g.drehung) * d, y: p.y + sin(a + g.drehung) * d)
                let r = 0.35 + 0.5 * Galaxie.hash(i &* 19 &+ s)
                staub.addEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
            }
        }
        c.fill(staub, with: .color(f(0.45 * sichtbar)))
        for h in haufen {
            let atem = 1 + 0.06 * sin(t * 0.4 + h.x * 0.01)
            wolke(violett, g.bildschirm(h.x, h.y), h.r * atem * sichtbar, 0.08 * sichtbar * licht)
        }

        // Verbindungen als feine Lichtfäden; beim Hover wandern Lichtpulse zu den Nachbarn
        let gedimmt = g.knoten.contains { $0.licht < 0.999 }
        var faeden = Path(), hell = Path()
        for (a, b) in g.kanten {
            let heiss = g.hover == a || g.hover == b
            if heiss { hell.move(to: punkt(a)); hell.addLine(to: punkt(b)) } else { faeden.move(to: punkt(a)); faeden.addLine(to: punkt(b)) }
        }
        c.stroke(faeden, with: .color(f((gedimmt ? 0.04 : 0.13) * sichtbar * fadenLicht)), lineWidth: 0.8)
        if let h = g.hover {
            c.stroke(hell, with: .color(f(0.45)), lineWidth: 1.1)
            for (a, b) in g.kanten where a == h || b == h {
                let (von, nach) = (punkt(h), punkt(a == h ? b : a))
                for versatz in [0.0, 0.5] {
                    let ph = (t / 1.3 + versatz + Double(a &* 31 &+ b) * 0.017).truncatingRemainder(dividingBy: 1)
                    let p = CGPoint(x: von.x + (nach.x - von.x) * ph, y: von.y + (nach.y - von.y) * ph)
                    leuchte(p, 9, 0.9 * sin(.pi * ph))
                }
            }
        }

        // Sterne: Hof (nach Verbindungen größer), scharfer Kern, leichtes Funkeln
        for (i, k) in g.knoten.enumerated() {
            let p = punkt(i)
            guard p.x > -60, p.y > -60, p.x < size.width + 60, p.y < size.height + 60 else { continue }
            let r = g.radius(k) * sz * sichtbar * (g.hover == i ? 1.35 : 1)
            let funkeln = 0.88 + 0.12 * sin(t * (1.3 + Double(i % 7) * 0.21) + Double(i))
            let a = k.grau * (0.15 + 0.85 * k.licht) * funkeln
            let hof = r * hofMass(k)
            leuchte(p, hof, a * (dunkel ? 0.55 : 0.25) * (g.hover == i ? 1 : licht))
            if g.hover == i { leuchte(p, hof * 2.2, 0.35) }
            let kern = r * 0.62
            scheibe(p, kern, min(a * 1.1, 1))
        }
        fuelle()

        // Namen: beim Hover die Nachbarschaft, sonst blenden sie mit dem Zoom ein (große Sterne früher)
        c.blendMode = .normal
        var frei = 80   // Namen sind das Teuerste am Bild, und mehr liest ohnehin niemand
        for i in g.nachGrad {
            let k = g.knoten[i], nah = g.hover != nil && k.ziel == 1
            let z = min(max((zoom / g.passZoom * (1 + g.gewicht(k, ab: 3) * 0.25) - 1.6) / 0.6, 0), 1)
            let a = (nah ? 1 : (g.hover == nil ? z : 0)) * k.licht * sichtbar
            guard a > 0.02 else { continue }
            let p = punkt(i), r = g.radius(k) * sz
            guard p.x > -150, p.y > -40, p.x < size.width + 150, p.y < size.height + 20 else { continue }
            frei -= 1; if frei < 0 { break }
            var n = c; n.opacity = min(0.85 * a, 1)
            // Bild auf ganze Pixel, sonst wird die Schrift beim Abtasten weich; der Rest steckt im Viertel
            let breite = g.name(k.titel, fett: g.hover == i, hell: !dunkel, dichte: dichte, viertel: 0).1.width - 1 / dichte
            let v = ((p.x - breite / 2) * dichte * 4).rounded(), x = (v / 4).rounded(.down)
            let (bild, mass) = g.name(k.titel, fett: g.hover == i, hell: !dunkel, dichte: dichte, viertel: Int(v - x * 4))
            n.draw(bild, in: CGRect(x: x / dichte, y: ((p.y + r + 4) * dichte).rounded(.up) / dichte, width: mass.width, height: mass.height))
        }
    }
}

/// Bausteine der Galaxie: weicher Lichthof als Bild (einmal erzeugt) und ein fester Sternenhimmel.
enum Galaxie {
    /// Sternenstaub der Arme in Einheiten des Armradius; hängt nur an Armzahl und Dichte, also einmal rechnen statt je Bild.
    struct Korn { let x, y, tt, sw, rr: Double }
    private static var armeCache: (zahl: Int, teile: Int, k: [Korn]) = (0, 0, [])
    static func arme(_ zahl: Int, _ teile: Int) -> [Korn] {
        if armeCache.zahl == zahl, armeCache.teile == teile { return armeCache.k }
        let k = (0..<zahl).flatMap { a in (0..<teile).map { j in
            let n = a &* 10007 &+ j, tt = 0.05 + 1.05 * hash(n), r = 0.14 + 0.86 * tt, w = 2 * Double.pi * Double(a) / Double(zahl) + 2.4 * tt
            let quer = 0.22 * (0.3 + tt) * (hash(n &+ 77) + hash(n &+ 91) - 1)
            return Korn(x: cos(w) * r - sin(w) * quer, y: sin(w) * r + cos(w) * quer, tt: tt, sw: hash(n &+ 5), rr: 0.3 + 0.7 * hash(n &+ 13) * hash(n &+ 14))
        } }
        armeCache = (zahl, teile, k); return k
    }
    struct Stern { let x, y, r, a, f, phase, tiefe: Double }
    /// Als Bitmap in Stufen: ein NSImage mit Zeichenblock malte SwiftUI bei jedem Strich als Verlauf neu.
    struct Glut {
        private let stufen: [(cg: CGImage, bild: Image)]
        init(_ farbe: NSColor) {
            stufen = [32, 64, 128, 256, 512].map { n in
                let k = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: k, flipped: false)
                let r = NSRect(x: 0, y: 0, width: n, height: n)
                NSGradient(colorsAndLocations: (farbe.withAlphaComponent(1), 0), (farbe.withAlphaComponent(0.5), 0.1), (farbe.withAlphaComponent(0.16), 0.32), (farbe.withAlphaComponent(0.04), 0.62), (farbe.withAlphaComponent(0), 1))!
                    .draw(in: NSBezierPath(ovalIn: r), relativeCenterPosition: .zero)
                NSGraphicsContext.restoreGraphicsState()
                let cg = k.makeImage()!
                return (cg, Image(decorative: cg, scale: 1))
            }
        }
        /// Kleinste Stufe, die so groß ist wie der Kreis in Pixeln.
        func bild(_ pixel: Double) -> (cg: CGImage, bild: Image) { stufen[pixel <= 32 ? 0 : pixel <= 64 ? 1 : pixel <= 128 ? 2 : pixel <= 256 ? 3 : 4] }
    }
    static let glutHell = Glut(.white), glutDunkel = Glut(.black)
    // Leichte Tönung nur im Dunkeln: Arme kühl, Kern warm, Nebel violett
    static let glutBlau = Glut(NSColor(red: 0.62, green: 0.75, blue: 1, alpha: 1))
    static let glutWarm = Glut(NSColor(red: 1, green: 0.88, blue: 0.72, alpha: 1))
    static let glutViolett = Glut(NSColor(red: 0.78, green: 0.62, blue: 1, alpha: 1))
    /// Fester Zufall 0..<1 je Zahl (gleiches Bild bei jedem Start).
    static func hash(_ n: Int) -> Double { var z = UInt64(bitPattern: Int64(n)) &+ 0x9E3779B97F4A7C15; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53) }
    static let himmel: [Stern] = {
        var z: UInt64 = 0x9E3779B97F4A7C15
        func zufall() -> Double { z = z &* 6364136223846793005 &+ 1442695040888963407; return Double(z >> 11) / Double(1 << 53) }
        return (0..<900).map { _ in
            let tiefe = zufall()
            return Stern(x: zufall(), y: zufall(), r: 0.35 + pow(zufall(), 4) * 1.2, a: 0.08 + 0.4 * zufall() * zufall(), f: 0.4 + zufall() * 1.6, phase: zufall() * 6.28, tiefe: 0.3 + tiefe)
        }
    }()
}

/// Unsichtbare Fläche über dem Canvas: Maus, Ziehen, Scrollen, Pinch (SwiftUI-Gesten haben kein Scroll-Zoom).
struct GraphEingaben: NSViewRepresentable {
    let g: GraphModell
    func makeNSView(context: Context) -> Fl { let v = Fl(); v.g = g; return v }
    func updateNSView(_ v: Fl, context: Context) { v.g = g }

    final class Fl: NSView {
        var g: GraphModell!
        private var start = CGPoint.zero, zuletzt = CGPoint.zero, knoten: Int?, bewegt = false
        override var isFlipped: Bool { true }
        // TimelineView zeichnet auch in einem verdeckten oder minimierten Fenster weiter: dort pausieren.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let n = NotificationCenter.default
            for name in [NSWindow.didChangeOcclusionStateNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] { n.removeObserver(self, name: name, object: nil) }
            if let w = window {
                n.addObserver(self, selector: #selector(sichtbarkeit), name: NSWindow.didChangeOcclusionStateNotification, object: w)
                n.addObserver(self, selector: #selector(sichtbarkeit), name: NSApplication.didBecomeActiveNotification, object: nil)
                n.addObserver(self, selector: #selector(sichtbarkeit), name: NSApplication.didResignActiveNotification, object: nil)
            }
            DispatchQueue.main.async { [weak self] in self?.sichtbarkeit() }
        }
        @objc private func sichtbarkeit() {
            // Testläufe zeichnen in ein Fenster neben dem Bildschirm, das nie als sichtbar gilt
            let v = !testbetrieb && !demoModus && (window?.occlusionState.contains(.visible) == false || !NSApp.isActive)
            if g.verdeckt != v { g.verdeckt = v }
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        private func ort(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func mouseMoved(with e: NSEvent) { g.setzeHover(g.treffer(ort(e))) }
        override func mouseExited(with e: NSEvent) { g.setzeHover(nil) }
        override func mouseDown(with e: NSEvent) {
            start = ort(e); zuletzt = start; bewegt = false
            knoten = g.treffer(start)
            if let k = knoten { g.setzeHover(k); g.ziehenStart(k) }
        }
        override func mouseDragged(with e: NSEvent) {
            let p = ort(e)
            if hypot(p.x - start.x, p.y - start.y) > 3 { bewegt = true }
            if knoten != nil { if bewegt { g.ziehen(p) } } else { g.schiebe(p.x - zuletzt.x, p.y - zuletzt.y) }
            zuletzt = p
        }
        override func mouseUp(with e: NSEvent) {
            if let k = knoten { g.ziehenEnde(); if !bewegt { g.klick(k) } }
            knoten = nil
        }
        override func scrollWheel(with e: NSEvent) { g.zoome(exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.05)), um: ort(e)) }
        override func magnify(with e: NSEvent) { g.zoome(1 + e.magnification, um: ort(e)) }
    }
}
