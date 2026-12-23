import Foundation

extension String {
    var hasHan: Bool { range(of:#"\p{Han}"#,options:.regularExpression) != nil }
    var trimmed: String { trimmingCharacters(in:.whitespacesAndNewlines) }
    func sub(_ pattern:String,_ into:String) -> String {
        replacingOccurrences(of:pattern,with:into,options:.regularExpression)
    }
}
struct Phrase: Hashable {
    var text: String
    var fixed: Bool
    init(_ text:String,_ fixed:Bool = false) { self.text = text; self.fixed = fixed }
}
struct Block {
    var parts:[Phrase]
    var raw:String { parts.map(\.text).joined() }
    var needsTranslation:Bool { parts.contains { !$0.fixed && $0.text.hasHan } }
}

// Split at TeX structure, keeping inline math and references in sentence context.
struct TeXScan {
    let c:[Character]
    var blocks = [Block]()
    var files = [String]()
    private var pending = [Phrase]()
    private var word = ""
    private var i = 0
    private static let literalEnvs:Set<String> = [
        "verbatim","verbatim*","Verbatim","Verbatim*","lstlisting","minted","comment","filecontents",
        "filecontents*","luacode","luacode*","pycode","alltt","BVerbatim","LVerbatim"
    ]
    private static let mathEnvs:Set<String> = [
        "math","displaymath","equation","equation*","align","align*","alignat","alignat*","gather",
        "gather*","multline","multline*","eqnarray","eqnarray*","split","flalign","flalign*","aligned"
    ]
    private static let inline:Set<String> = [
        "ref","eqref","autoref","cref","Cref","pageref","vref","nameref","subref","cite","citep","citet",
        "citeauthor","citeyear","parencite","textcite","nocite","url","path","texttt","SI","si","num",
        "gls","Gls","ac","acrshort","acrlong","lstinline","hyperref","crefrange","CrefRange"
    ]
    private static let protected:Set<String> = [
        "label","includegraphics","include","includeonly","input","subfile","includepdf","bibliography","bibliographystyle",
        "addbibresource","addglobalbib","graphicspath","href","hypertarget","hyperlink","bibitem","index",
        "documentclass","usepackage","RequirePackage","LoadClass","setmainfont","setsansfont","setmonofont",
        "setCJKmainfont","setCJKsansfont","setCJKmonofont","fontspec","CJKfontspec","includegraphicswithalt",
        "geometry","inputminted","lstinputlisting","lstset","color","textcolor","pagecolor","colorbox",
        "hypersetup","pagestyle","thispagestyle","newlabel","labelcref","pdfbookmark","externaldocument"
    ]
    init(_ source:String) {
        c = Array(source)
        scan()
    }
    private func char(_ n:Int)->Character { n < c.count ? c[n] : "\0" }
    private func str(_ a:Int,_ b:Int)->String { String(c[a..<b]) }
    private func through(_ start:Int,_ marker:String) -> Int? {
        let token = Array(marker)
        var n = start
        while n + token.count <= c.count {
            if c[n] == token[0] {
                var slashes = 0
                while n > slashes && c[n-slashes-1] == "\\" { slashes += 1 }
                if slashes % 2 == 0 && c[n..<(n+token.count)].elementsEqual(token) { return n + token.count }
            }
            n += 1
        }
        return nil
    }
    private func spaces(_ n:Int)->Int {
        var p = n
        while char(p).isWhitespace { p += 1 }
        return p
    }
    private func group(_ n:Int, open:Character = "{", close:Character = "}") -> (end:Int,body:String)? {
        let start = spaces(n)
        guard char(start) == open else { return nil }
        var p = start+1, depth = 1, braces = 0
        while p < c.count {
            if c[p] == "\\" { p += 2; continue }
            if c[p] == "%" { while p < c.count && c[p] != "\n" { p += 1 };continue }
            if open == "[" && c[p] == "{" { braces += 1 }
            if open == "[" && c[p] == "}" { braces -= 1 }
            if braces == 0 {
                if c[p] == open { depth += 1 }
                if c[p] == close {
                    depth -= 1
                    if depth == 0 {return (p+1,str(start+1,p))}
                }
            }
            p += 1
        }
        return nil
    }
    private mutating func words() {
        if !word.isEmpty { pending.append(Phrase(word)); word = "" }
    }
    private mutating func flush() {
        words()
        if !pending.isEmpty { blocks.append(Block(parts:pending)); pending = [] }
    }
    private mutating func keep(to end:Int, inline:Bool = false) {
        let mark = Phrase(str(i,end),true)
        if inline { words();pending.append(mark) }
        else { flush(); blocks.append(Block(parts:[mark])) }
        i = end
    }
    private mutating func command() {
        var p = i+1
        if p == c.count { keep(to:p);return }
        if c[p] == "(" || c[p] == "[" {
            let display = c[p] == "["
            if let end = through(p+1,display ? "\\]" : "\\)"), !str(i,end).hasHan {
                keep(to:end,inline:!display);return
            }
        }
        if !c[p].isASCII || (!c[p].isLetter && c[p] != "@") {
            keep(to:p+1,inline:"%_&$#{} ".contains(c[p]))
            return
        }
        while char(p).isASCII && (char(p).isLetter || char(p) == "@") { p += 1 }
        let name = str(i+1,p)
        if char(p) == "*" { p += 1 }
        if name == "verb" || name == "Verb" || name == "lstinline" {
            if name == "lstinline",let opts = group(p,open:"[",close:"]") { p = opts.end }
            if p < c.count && !char(p).isWhitespace && char(p) != "{" {
                let delim = c[p];p += 1
                while p < c.count && c[p] != delim && c[p] != "\n" { p += 1 }
                if char(p) == delim { p += 1 }
                keep(to:p,inline:true);return
            }
        }
        if (name == "begin" || name == "end"), let g = group(p) {
            p = g.end
            let env = g.body
            if name == "begin" && (Self.literalEnvs.contains(env) || Self.mathEnvs.contains(env)) {
                if let end = through(p,"\\end{"+env+"}"), Self.literalEnvs.contains(env) || !str(p,end).hasHan {
                    keep(to:end);return
                }
            }
            if name == "begin" && ["tabular","tabular*","tabularx","longtable","array"].contains(env) {
                if let opt = group(p,open:"[",close:"]") { p = opt.end }
                if ["tabular*","tabularx"].contains(env),let w = group(p) { p = w.end }
                if let args = group(p) { p = args.end }
            }
            keep(to:p);return
        }
        if Self.inline.contains(name) || Self.protected.contains(name) || name.hasPrefix("cite") {
            while let opt = group(p,open:"[",close:"]") { p = opt.end }
            if name != "hyperref", let g = group(p) {
                p = g.end
                if ["input","include","subfile"].contains(name) {
                    let path = g.body.trimmed
                    if !path.contains("\\") && !path.contains("#") { files.append(path) }
                }
                if ["SI","inputminted","crefrange","CrefRange"].contains(name),let g2 = group(p) { p = g2.end }
            } else if name == "input" {
                let start = spaces(p)
                p = start
                while p < c.count && !c[p].isWhitespace && !"%\\{}".contains(c[p]) { p += 1 }
                if p>start {files.append(str(start,p))}
            }
            keep(to:p,inline:Self.inline.contains(name) || name.hasPrefix("cite"))
            return
        }
        keep(to:p)
    }
    private mutating func scan() {
        while i < c.count {
            let ch = c[i]
            switch ch {
            case "%":
                var end = i+1
                while end < c.count && c[end] != "\n" { end += 1 }
                keep(to:min(c.count,end+1))
            case "\\": command()
            case "$":
                let display = char(i+1) == "$"
                let n = display ? 2 : 1
                if let end = through(i+n,display ? "$$":"$"), !str(i,end).hasHan {
                    keep(to:end,inline:!display)
                } else { keep(to:i+n) }
            case "{","}","[","]","&","#","^","_": keep(to:i+1)
            case "~": keep(to:i+1,inline:true)
            case "\n":
                var p = i+1
                while char(p) == " " || char(p) == "\t" { p += 1 }
                if char(p) == "\n" { keep(to:p+1) }
                else { word.append(ch);i += 1 }
            default:
                word.append(ch);i += 1
                if word.count >= 360 && "。！？；".contains(ch) { flush() }
            }
        }
        flush()
    }
}
