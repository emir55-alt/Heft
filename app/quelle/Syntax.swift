// Einfache Hervorhebung für Code-Zäune, nur Attribute, strikt schwarz-weiß:
// Schlüsselwörter fett, Strings 60 %, Kommentare kursiv 40 %, Zahlen normal.
// shortcut: Zeile für Zeile, mehrzeilige Kommentare und Strings werden nur in der Zeile erkannt; bei Bedarf Zustand je Zaun mitführen.
import AppKit

enum Syntax {
    struct Sprache {
        var woerter: Set<String>
        var zeile: [String] = []
        var block: (String, String)? = nil
        var anfuehrung: [UInt16] = [0x22, 0x27]
        var gross = true       // Groß-/Kleinschreibung zählt
        var tags = false       // html: Wort nach "<" oder "</" ist Schlüsselwort
    }

    private static func w(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    private static let cstil = (zeile: ["//"], block: ("/*", "*/") as (String, String)?)

    static func sprache(_ n: String) -> Sprache? {
        switch n.lowercased() {
        case "py", "python":
            return Sprache(woerter: w("and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return True try while with yield match case self print"), zeile: ["#"])
        case "cs", "csharp", "c#":
            return Sprache(woerter: w("abstract as async await base bool break case catch char class const continue decimal default delegate do double else enum event false finally float for foreach get if in int interface internal is lambda long namespace new null object out override private protected public readonly record ref return sealed set short static string struct switch this throw true try typeof using var virtual void while yield"), zeile: cstil.zeile, block: cstil.block)
        case "java":
            return Sprache(woerter: w("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for if implements import instanceof int interface long new null package private protected public return short static super switch this throw throws true false try var void volatile while record"), zeile: cstil.zeile, block: cstil.block)
        case "js", "javascript", "ts", "typescript", "jsx", "tsx":
            return Sprache(woerter: w("async await break case catch class const continue debugger default delete do else export extends false finally for from function if import in instanceof let new null of return static super switch this throw true try typeof undefined var void while yield interface type enum implements readonly"), zeile: cstil.zeile, block: cstil.block, anfuehrung: [0x22, 0x27, 0x60])
        case "swift":
            return Sprache(woerter: w("actor as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate for func guard if import in init inout internal is let nil nonisolated open operator override private protocol public repeat rethrows return self Self static struct subscript super switch throw throws true try typealias var where while some any"), zeile: cstil.zeile, block: cstil.block)
        case "sql":
            return Sprache(woerter: w("select from where and or not in is null like between join inner left right outer full cross on group by order having limit offset insert into values update set delete create table alter drop index view primary key foreign references unique default as distinct union all case when then else end exists count sum avg min max asc desc top with begin commit rollback"), zeile: ["--"], block: ("/*", "*/"), gross: false)
        case "sh", "bash", "zsh", "shell":
            return Sprache(woerter: w("if then else elif fi for while until do done case esac function in return exit export local echo cd set unset source alias"), zeile: ["#"], anfuehrung: [0x22, 0x27, 0x60])
        case "html", "xml":
            return Sprache(woerter: [], block: ("<!--", "-->"), tags: true)
        case "css":
            return Sprache(woerter: w("important inherit initial auto none"), block: ("/*", "*/"))
        case "json":
            return Sprache(woerter: w("true false null"), anfuehrung: [0x22])
        default: return nil
        }
    }

    /// Rät die Sprache eines Zauns ohne Angabe (nur zum Einfärben, die Datei bleibt unverändert). Gibt einen Namen für `sprache(_:)` oder nil.
    /// shortcut: einfache Treffer-Punkte je Sprache, mindestens 2 nötig; bei Fehlgriffen Gewichte nachschärfen.
    static func erkenne(_ code: String) -> String? {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 6 else { return nil }
        if (t.hasPrefix("{") && t.hasSuffix("}") || t.hasPrefix("[") && t.hasSuffix("]")), t.range(of: #""[^"\n]*"\s*:"#, options: .regularExpression) != nil { return "json" }
        let regeln: [(String, [(String, Int)])] = [
            ("html", [(#"(?i)<!doctype html|<html[ >]"#, 3), (#"</?(div|span|p|a|ul|li|body|head|h[1-6]|img|table|script|style)[ >/]"#, 2)]),
            ("sql", [(#"(?im)^\s*select\b.+\bfrom\b"#, 3), (#"(?im)^\s*(insert\s+into|update\s+\w+\s+set|delete\s+from|create\s+table|alter\s+table|drop\s+table)\b"#, 3), (#"(?i)\b(where|group by|order by|inner join|left join)\b"#, 1)]),
            ("sh", [(#"^#!/(usr/)?bin/(env )?(ba|z)?sh"#, 4), (#"(?m)^\s*(\$ |sudo |cd |ls\b|grep |echo |chmod |brew |git |npm |pip )"#, 2), (#"\bfi\b|\bdone\b|\besac\b|\$\{?\w+\}?"#, 1)]),
            ("python", [(#"(?m)^\s*def \w+\(.*\)( -> [^:]+)?:\s*$"#, 3), (#"(?m)^\s*(if|elif|else|for|while|try|except|with|class)\b.*:\s*$"#, 2), (#"(?m)^(import \w+|from \w+ import )"#, 2), (#"\bprint\("#, 1), (#"\bself\.\w+|\bNone\b|\bTrue\b|\bFalse\b|\belif\b"#, 1)]),
            ("swift", [(#"(?m)^\s*(import (SwiftUI|Foundation|UIKit|AppKit|Combine))"#, 4), (#"\bfunc \w+.*\{"#, 2), (#"\bguard (let|var)\b|\bif let \w+|->\s*\w+\s*\{"#, 2), (#"(?m)^\s*(struct|class|enum|extension|protocol|actor) \w+.*\{"#, 1), (#"\b(let|var) \w+(: \w+)? ="#, 1)]),
            ("js", [(#"\bconsole\.log\("#, 3), (#"\bfunction\b.*\{|=>\s*[{(]|=>\s*\w"#, 2), (#"\b(const|let) \w+ ="#, 1), (#"===|!=="#, 1), (#"require\(|\bimport .* from ['"]"#, 2)]),
            ("cs", [(#"\busing System|\bnamespace \w+|Console\.(Write|Read)"#, 3), (#"\b(public|private|internal) (static |async )*(void|int|string|bool|class|record)\b"#, 2)]),
            ("java", [(#"System\.out\.print|public static void main"#, 4), (#"\bpublic class \w+|\bimport java\."#, 2)]),
            ("css", [(#"(?m)^\s*[.#]?[\w-]+(\s*[,>+ ]\s*[.#]?[\w-]+)*\s*\{[^}]*:[^}]*;"#, 3), (#"(?m)^\s*(color|margin|padding|display|font-size|background)\s*:"#, 2)]),
        ]
        var beste: (String, Int)?
        for (name, rs) in regeln {
            var p = 0
            for (re, w) in rs where t.range(of: re, options: .regularExpression) != nil { p += w }
            if p >= 2, p > (beste?.1 ?? 0) { beste = (name, p) }
        }
        return beste?.0
    }

    private static func ident(_ c: UInt16, erst: Bool) -> Bool {
        c == 0x5F || c == 0x24 || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (!erst && c >= 0x30 && c <= 0x39)
    }

    static func faerbe(_ ts: NSTextStorage, _ t: String, _ off: Int, _ sp: Sprache) {
        let u = Array(t.utf16), n = u.count
        let fett = Hervorhebung.fett(Hervorhebung.mono(14))
        func passt(_ s: String, _ i: Int) -> Bool { let p = Array(s.utf16); return i + p.count <= n && Array(u[i..<i + p.count]) == p }
        func setze(_ a: Int, _ b: Int, _ attr: [NSAttributedString.Key: Any]) { ts.addAttributes(attr, range: NSRange(location: off + a, length: b - a)) }
        let kommentar: [NSAttributedString.Key: Any] = [.foregroundColor: Farbe.nt(0.4), .obliqueness: 0.2]
        let text: [NSAttributedString.Key: Any] = [.foregroundColor: Farbe.nt(0.6)]
        var i = 0
        while i < n {
            let c = u[i]
            if let z = sp.zeile.first(where: { passt($0, i) }) { _ = z; setze(i, n, kommentar); return }
            if let (a, e) = sp.block, passt(a, i) {
                let ende = (i..<n).first { passt(e, $0) && $0 >= i + a.utf16.count }.map { $0 + e.utf16.count } ?? n
                setze(i, ende, kommentar); i = ende; continue
            }
            if sp.anfuehrung.contains(c) {
                var j = i + 1
                while j < n, u[j] != c { j += u[j] == 0x5C ? 2 : 1 }
                j = min(n, j + 1); setze(i, j, text); i = j; continue
            }
            if sp.tags, c == 0x3C {
                var j = i + 1
                if j < n, u[j] == 0x2F { j += 1 }
                let s = j
                while j < n, ident(u[j], erst: false) || u[j] == 0x2D { j += 1 }
                if j > s { setze(s, j, [.font: fett]) }
                i = max(j, i + 1); continue
            }
            if c >= 0x30 && c <= 0x39 && (i == 0 || !ident(u[i - 1], erst: false)) {
                var j = i
                while j < n, ident(u[j], erst: false) || u[j] == 0x2E { j += 1 }
                i = j; continue
            }
            if ident(c, erst: true) {
                var j = i
                while j < n, ident(u[j], erst: false) { j += 1 }
                let wort = String(decoding: u[i..<j], as: UTF16.self)
                if sp.woerter.contains(sp.gross ? wort : wort.lowercased()) { setze(i, j, [.font: fett]) }
                i = j; continue
            }
            i += 1
        }
    }
}
