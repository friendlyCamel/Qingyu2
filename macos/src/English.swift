import Foundation
import Translation

struct EnglishVersion {
    var tex: String
    var files = [String:String]()
    var count = 0
    var originals = [URL:Data]()
    var current: Bool { originals.allSatisfy { url, bytes in (try? Data(contentsOf:url)) == bytes } }
}
extension URL {
    var englishPDF: URL { folder.appendingPathComponent(deletingPathExtension().lastPathComponent + "-en.pdf") }
}
let glossaryFile = root.appendingPathComponent("术语表.txt")
struct Lexicon {
    static let labels = ["引言":"Introduction", "绪论":"Introduction", "介绍":"Introduction", "相关工作":"Related Work",
        "研究背景":"Background", "背景":"Background", "摘要":"Abstract", "关键词":"Keywords", "系统设计":"System Design",
        "方法":"Methods","研究方法":"Methods","算法":"Algorithm","实验":"Experiments","实验设置":"Experimental Setup",
        "实验结果":"Experimental Results","实验与分析":"Experiments and Analysis","结果":"Results", "分析":"Analysis",
        "讨论":"Discussion", "结论":"Conclusion", "总结":"Conclusion","致谢":"Acknowledgments","参考文献":"References",
        "附录":"Appendix","目录":"Contents","图":"Figure","表":"Table","编号":"No.","时间":"Time","位移":"Displacement"]
    var terms = [String:String]()
    var pattern: NSRegularExpression
    init(_ text:String) {
        let defaults = (try? String(contentsOf:glossaryFile,encoding:.utf8)) ?? ""
        let common = defaults.components(separatedBy:.newlines).filter { !$0.trimmed.hasPrefix("#") }
        let personal = text.components(separatedBy:.newlines).filter { $0.trimmed.hasPrefix("% !EN ") }.map { String($0.trimmed.dropFirst(6)) }
        for line in common + personal {
            let pair = line.split(separator:"=",maxSplits:1).map { String($0).trimmed }
            if pair.count==2 && pair[0].hasHan && !pair[1].isEmpty && !pair[1].hasHan {
                terms[pair[0]] = pair[1]
            }
        }
        let escaped = terms.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for:$0) }
        let words = #"[A-Za-z][A-Za-z0-9'’-]*(?:[ \t]+[A-Za-z][A-Za-z0-9'’-]*)*"#
        pattern = (try? NSRegularExpression(pattern:(escaped+[words]).joined(separator:"|"))) ?? (try! NSRegularExpression(pattern:words))
    }
    func parse(_ block:Block)->[Phrase] {
        var list = [Phrase]()
        for part in block.parts {
            if part.fixed {list.append(part);continue}
            let raw = part.text.sub(#"(?<=[\p{Han}，、。；])[\t ]*\n[\t ]*(?=\p{Han})"#,"").sub(#"[ \t]*\n[ \t]*"#," ")
            let ns = raw as NSString
            var start = 0
            for m in pattern.matches(in:raw,range:NSMakeRange(0,ns.length)) {
                if m.range.location>start { list.append(Phrase(ns.substring(with:NSMakeRange(start,m.range.location-start)))) }
                let src = ns.substring(with:m.range)
                list.append(Phrase(terms[src].map(literal) ?? src,true))
                start = NSMaxRange(m.range)
            }
            if start<ns.length { list.append(Phrase(ns.substring(from:start))) }
        }
        if let first = list.first,!first.fixed { list[0].text = first.text.sub(#"^\s+"#,"") }
        if let last = list.last,!last.fixed { list[list.count-1].text = last.text.sub(#"\s+$"#,"") }
        return list.filter { !$0.text.isEmpty }
    }
}

@available(macOS 26.4,*)
actor EnglishTranslator {
    static let shared = EnglishTranslator()
    let zh = Locale.Language(identifier:"zh-Hans")
    let en = Locale.Language(identifier:"en-US")
    var memory = [[Phrase]:String]()
    private static let symbols:[Character:String] = ["，":", ","。":". ","、":", ","；":"; ","：":": ","！":"! ","？":"? ","（":"(","）":")","“":"“","”":"”"]
    func plain(_ s:String)->String {
        literal(s.map { Self.symbols[$0] ?? String($0) }.joined().sub(#"[ \t]{2,}"#," "))
    }
    // A model response is plain data. Only exact protected tokens may re-enter the TeX stream.
    func restore(_ translated:String,protect tokens:[String])->String? {
        var pos = translated.startIndex
        var text = ""
        // English can reverse the order of two terms around 的. Match in target order,
        // consuming each original exactly once, including repeated identifiers.
        var pending = tokens.sorted { $0.count > $1.count }
        while !pending.isEmpty {
            var first:Range<String.Index>?, selected = 0
            for (i,key) in pending.enumerated() {
                let limit = pos..<translated.endIndex
                let found = translated.range(of:key,options:.literal,range:limit)
                if let range = found, first == nil || range.lowerBound < first!.lowerBound {
                    first = range
                    selected = i
                    if range.lowerBound == pos {break}
                }
            }
            guard let match = first else {return nil}
            let token = pending.remove(at:selected)
            var fragment = String(translated[pos..<match.lowerBound])
            if fragment.hasHan || fragment.contains("\\") || fragment.contains("$") { return nil }
            if token.hasPrefix("~") { fragment = fragment.sub(#"\s+$"#,"") }
            if token == #"\%"# { fragment = fragment.sub(#"[ \t]*[%％]?[ \t]*$"#,"") }
            text += plain(fragment) + token
            pos = match.upperBound
            if token == #"\%"# && pos < translated.endIndex && "%％".contains(translated[pos]) {
                pos = translated.index(after:pos)
            }
        }
        let end = String(translated[pos...])
        guard !end.hasHan && !end.contains("\\") && !end.contains("$") else { return nil }
        return (text + plain(end)).trimmed
    }
    private func fallback(_ parts:[Phrase], _ tr:TranslationSession) async throws -> String {
        var result = ""
        for p in parts {
            var next = p.text
            if !p.fixed {
                if p.text.hasHan {
                    let response = try await tr.translate(p.text.trimmed)
                    guard !response.targetText.hasHan && !response.targetText.trimmed.isEmpty else {
                        throw problem("有词语未译出，可用 % !EN 中文 = English 指定译法。“\(p.text.trimmed.prefix(28))”")
                    }
                    next = plain(response.targetText.trimmed)
                } else { next = plain(p.text) }
            }
            if next == #"\%"# { result = result.sub(#"(?:\\%|%)?\s*$"#,"") }
            if let prev = result.last,let cur = next.first,!prev.isWhitespace,!cur.isWhitespace,
               !"([~".contains(prev), !".,;:?!~)]".contains(cur), next != #"\%"# {result += " "}
            result += next
        }
        return result.trimmed
    }
    func convert(_ block:Block,_ lex:Lexicon,_ tr:TranslationSession) async throws -> String {
        if !block.needsTranslation { return block.raw }
        let source = block.raw
        let trimmed = source.trimmed
        let pre = String(source.prefix { $0.isWhitespace })
        let post = String(source.reversed().prefix { $0.isWhitespace }.reversed())
        let parts = lex.parse(block)
        var result:String
        if let term = lex.terms[trimmed] ?? Lexicon.labels[trimmed] {
            result = literal(term)
        } else if let cached = memory[parts] {
            result = cached
        } else {
            var original = AttributedString()
            var tokens = [String]()
            for p in parts {
                var part = AttributedString(p.text)
                if p.fixed { part.translation.skipsTranslation = true; tokens.append(p.text) }
                original.append(part)
            }
            var checked:String?
            if parts.contains(where:{!$0.fixed && $0.text.hasHan}) {
                do {
                    let response = try await tr.translate(original)
                    checked = restore(response.targetText,protect:tokens)
                } catch {
                    if tokens.isEmpty { throw error }
                }
            }
            if let s = checked,!s.isEmpty { result = s }
            else { result = try await fallback(parts,tr) }
            if memory.count>4000 { memory.removeAll(keepingCapacity:true) }
            memory[parts] = result
        }
        let before = trimmed.filter { $0 == "\n" }.count
        let after = result.filter { $0 == "\n" }.count
        // Preserve source line numbers and TeX paragraph boundaries after joining soft wraps.
        var remaining = max(0,before-after)
        if remaining>0 {
            let width = max(1,result.count/(remaining+1))
            let pins = parts.filter(\.fixed).map(\.text).filter { $0.contains(" ") }
            var column = 0, wrapped = "", index = result.startIndex
            while index < result.endIndex {
                if let frozen = pins.first(where:{result[index...].hasPrefix($0)}) {
                    wrapped += frozen;column += frozen.count;index = result.index(index,offsetBy:frozen.count)
                    continue
                }
                let ch = result[index]
                if remaining>0 && column>=width && ch == " " { remaining -= 1;column = 0;wrapped += "\n" }
                else {wrapped.append(ch);column += 1}
                index = result.index(after:index)
            }
            result = wrapped
        }
        return pre + String(repeating:"%\n",count:remaining) + result + post
    }
    func translate(_ body:String, at file:URL) async throws -> EnglishVersion {
        let root = file.folder.resolvingSymlinksInPath().standardizedFileURL
        var original = [URL:Data]()
        var plans = [(String,TeXScan)]()
        var queue = [(file.lastPathComponent,body)]
        var found = Set([file.lastPathComponent])
        var index = 0
        while index<queue.count {
            let (name,source) = queue[index]
            index += 1
            let plan = TeXScan(source)
            plans.append((name,plan))
            for path in plan.files where !path.isEmpty && !path.hasPrefix("/") {
                let relative = path.hasSuffix(".tex") ? path : path+".tex"
                let target = root.appendingPathComponent(relative).standardizedFileURL.resolvingSymlinksInPath()
                guard target.path.hasPrefix(root.path+"/") && target.exists else {continue}
                let name = String(target.path.dropFirst(root.path.count+1))
                guard found.insert(name).inserted else {continue}
                let data = try Data(contentsOf:target)
                guard var text = String(data:data,encoding:.utf8) else {throw problem("子文件 \(name) 需要使用 UTF-8 编码。")}
                if text.first=="\u{feff}" {text.removeFirst()}
                original[target] = data
                queue.append((name,text.replacingOccurrences(of:"\r\n",with:"\n")))
            }
        }
        let lex = Lexicon(queue.map{$0.1}.joined(separator:"\n"))
        // The local language service may still be starting after login.
        var status = await LanguageAvailability(preferredStrategy:.highFidelity).status(from:zh,to:en)
        for _ in 0..<2 where status != .installed {
            try await Task.sleep(nanoseconds: 650_000_000)
            status = await LanguageAvailability(preferredStrategy:.highFidelity).status(from:zh,to:en)
        }
        guard status == .installed else {
            throw problem("请在「系统设置 → 通用 → 语言与地区 → 翻译语言」中下载简体中文和英语（美国）。")
        }
        let session = TranslationSession(installedSource:zh,target:en,preferredStrategy:.highFidelity)
        var version = EnglishVersion(tex:"")
        version.originals = original
        for (name,plan) in plans {
            var text = ""
            for block in plan.blocks {
                try Task.checkCancellation()
                if block.needsTranslation { version.count += 1 }
                var output = try await convert(block,lex,session)
                if output.hasPrefix("\\documentclass") || output.hasPrefix("\\usepackage") {
                    // ctex's plain scheme uses English date, caption names, abstracts and headings.
                    if output.range(of:#"\{ctex(?:art|rep|book|beamer)?\}$"#,options:.regularExpression) != nil {
                        if output.range(of:#"scheme\s*="#,options:.regularExpression) != nil {
                            output = output.sub(#"scheme\s*=\s*(?:chinese|chinese-traditional|plain)"#,"scheme=plain")
                        } else if let open = output.firstIndex(of:"[") {
                            output.insert(contentsOf:"scheme=plain,",at:output.index(after:open))
                        } else if let brace = output.firstIndex(of:"{") {
                            output.insert(contentsOf:"[scheme=plain]",at:brace)
                        }
                    }
                }
                text += output
            }
            if name==file.lastPathComponent {version.tex = text}
            else {version.files[name] = text}
        }
        return version
    }
}
