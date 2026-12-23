import AppKit
import UniformTypeIdentifiers

struct Snippet {
    let name:String
    let before:String
    let text:String
    let after:String
    init(_ name:String,_ before:String,_ text:String,_ after:String) {
        self.name = name; self.before = before; self.text = text; self.after = after
    }
}
let equations = [
    Snippet("行内公式", "$","x^2 + y^2 = r^2","$"),
    Snippet("独立公式", "\n\\[\n  ","E = mc^2","\n\\]\n"),
    Snippet("带编号的公式", "\n\\begin{equation}\n  ",#"a^2 + b^2 = c^2"#,"\n\\end{equation}\n"),
    Snippet("多行对齐", "\n\\begin{align}\n  ","f(x) &= x^2 + 1 \\\\\n  f'(x) &= 2x","\n\\end{align}\n"),
    Snippet("分式", #"\frac{"#, "a","}{b}"),
    Snippet("平方根", #"\sqrt{"#,"x","}"),
    Snippet("求和", #"\sum_{i=1}^{n} "#, "x_i",""),
    Snippet("定积分", #"\int_{a}^{b} "#,"f(x)",#"\,\mathrm{d}x"#),
    Snippet("矩阵", "\\begin{bmatrix}\n  ","a & b \\\\\n  c & d","\n\\end{bmatrix}")
]
let styles = [
    Snippet("一级标题", "\n\\section{","章节标题","}\n"),
    Snippet("二级标题", "\n\\subsection{","小节标题","}\n"),
    Snippet("加粗", #"\textbf{"#,"文字","}"),
    Snippet("斜体", #"\textit{"#,"text","}"),
    Snippet("无序列表","\n\\begin{itemize}\n  \\item ","第一项","\n  \\item 第二项\n\\end{itemize}\n"),
    Snippet("有序列表","\n\\begin{enumerate}\n  \\item ","第一项","\n  \\item 第二项\n\\end{enumerate}\n"),
    Snippet("脚注",#"\footnote{"#,"脚注内容","}"),
    Snippet("交叉引用",#"\ref{"#,"标签","}"),
    Snippet("分页","\n\\newpage\n","","")
]
func tableSnippet(_ rows:Int,_ cols:Int,_ values:[[String]]? = nil,hasBooktabs:Bool = true) -> String {
    let lines = hasBooktabs ? ["\\toprule","\\midrule","\\bottomrule"] : ["\\hline","\\hline","\\hline"]
    var tex = ["","\\begin{table}[htbp]","  \\centering","  \\caption{表格标题}"]
    if cols >= 6 { tex.append("  \\resizebox{\\linewidth}{!}{%") }
    tex += ["  \\begin{tabular}{" + String(repeating:"c",count:cols) + "}","    "+lines[0]]
    for row in 0...rows {
        let cells = (0..<cols).map { col -> String in
            if let v = values {
                return (row < v.count && col < v[row].count) ? literal(v[row][col]) : ""
            }
            return row == 0 ? "列 \(col+1)" : "\(row*10+col+1)"
        }
        tex.append("    "+cells.joined(separator:" & ")+#" \\"#)
        if row == 0 { tex.append("    " + lines[1]) }
    }
    tex += ["    "+lines[2],"  \\end{tabular}"]
    if cols >= 6 { tex.append("  }") }
    tex += ["\\end{table}",""]
    return tex.joined(separator:"\n")
}
func importGraphic(_ src:URL?,_ data:Data?,in folder:URL) throws -> String {
    let dir = folder.appendingPathComponent("figures",isDirectory:true)
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    let ext = src?.pathExtension.lowercased() ?? "png"
    guard ["jpeg","jpg","png","pdf"].contains(ext) else { throw problem("请选择 JPG、PNG 或 PDF 文件。") }
    let raw = src?.deletingPathExtension().lastPathComponent ?? "screenshot"
    let simple = raw.unicodeScalars.map { (CharacterSet.alphanumerics.contains($0) || $0 == "-") ? String($0) : "-" }.joined()
    let base = String(simple.split(separator:"-").joined(separator:"-").prefix(50))
    let stem = base.isEmpty || base.utf8.count > 160 ? "image" : base
    var n = 1
    var target = dir.appendingPathComponent(stem + "." + ext)
    while target.exists && target.standardizedFileURL != src?.standardizedFileURL {
        n += 1
        target = dir.appendingPathComponent(stem + "-\(n)." + ext)
    }
    if let src = src {
        if target.standardizedFileURL != src.standardizedFileURL { try fm.copyItem(at:src,to:target) }
    } else if let data = data { try data.write(to:target,options:.withoutOverwriting) }
    else { throw problem("没有可用的图片数据。") }
    return "figures/" + target.lastPathComponent
}
extension Desk {
    func bodySelection() -> NSRange {
        let raw = editor.string as NSString, r = editor.selectedRange()
        let start = raw.range(of:#"\begin{document}"#)
        let end = raw.range(of:#"\end{document}"#,options:.backwards)
        if start.location != NSNotFound && end.location != NSNotFound &&
            (r.location < NSMaxRange(start) || NSMaxRange(r)>end.location) {
            return NSMakeRange(end.location,0)
        }
        return r
    }
    func snippet(_ s:Snippet) {
        let r = bodySelection()
        var v = (editor.string as NSString).substring(with:r)
        if v.isEmpty || v == welcomeLine { v = s.text }
        var before = s.before, after = s.after
        if let n = equations.firstIndex(where:{$0.name == s.name}), n >= 4 {
            let raw = (editor.string as NSString).substring(to:r.location)
            let row = raw.components(separatedBy:"\n").last ?? ""
            let usesDollar = row.filter({$0 == "$"}).count % 2 == 1
            let inMath = [("\\[","\\]"),("\\(","\\)"),("\\begin{equation","\\end{equation"),
                          ("\\begin{align","\\end{align"),("\\begin{gather","\\end{gather")].contains { b,e in
                guard let j = raw.range(of:b,options:.backwards) else { return false }
                return raw[j.upperBound...].range(of:e) == nil
            }
            if !usesDollar && !inMath { before = "$"+before; after += "$" }
        }
        editor.replace(r,before+v+after,select:v)
    }
    func snippets(_ list:[Snippet]) -> NSMenu {
        let m = NSMenu()
        for (n,s) in list.enumerated() {
            if n == 4 { m.addItem(.separator()) }
            menuItem(m,s.name) { [weak self] in self?.snippet(s) }
        }
        return m
    }
    func formulaMenu(_ v:NSView) { showMenu(snippets(equations),v) }
    func formatMenu(_ v:NSView) { showMenu(snippets(styles),v) }
    func choosePicture() {
        let panel = NSOpenPanel()
        panel.title = "插入图片"
        panel.message = "选择 PNG、JPG 或 PDF。图片会复制到文稿的 figures 文件夹。"
        panel.allowedContentTypes = formats
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK,let u = panel.url { addPicture(u,nil) }
    }
    func addPicture(_ u:URL?,_ data:Data?) {
        guard let file = file else { return }
        do {
            let path = try importGraphic(u,data,in:file.folder)
            let text = "\n\\begin{figure}[htbp]\n  \\centering\n  \\includegraphics[width=0.72\\linewidth]{\(path)}\n  \\caption{图片说明}\n\\end{figure}\n"
            editor.replace(bodySelection(),text,select:"图片说明")
        } catch { warn(error.localizedDescription,"未能插入图片") }
    }
    func insertTable() {
        let a = NSAlert()
        a.messageText = "插入表格"
        a.informativeText = "表格含一行表头。也可以先在 Excel 中复制单元格，再从剪贴板导入。"
        let area = NSView(frame:NSRect(x:0,y:0,width:315,height:70))
        let rows = NSPopUpButton(frame:NSRect(x:63,y:37,width:78,height:26),pullsDown:false)
        let cols = NSPopUpButton(frame:NSRect(x:210,y:37,width:78,height:26),pullsDown:false)
        rows.addItems(withTitles:(1...32).map(String.init))
        cols.addItems(withTitles:(1...12).map(String.init))
        rows.selectItem(at:2)
        cols.selectItem(at:2)
        let r = label("数据行",size:13); r.frame.origin = NSPoint(x:0,y:42)
        let c = label("列数",size:13); c.frame.origin = NSPoint(x:166,y:42)
        [r,c,rows,cols].forEach { area.addSubview($0) }
        let paste = NSButton(checkboxWithTitle:"使用剪贴板数据，首行为表头",target:nil,action:nil)
        paste.frame.origin = NSPoint(x:0,y:4)
        area.addSubview(paste)
        a.accessoryView = area
        a.addButton(withTitle:"插入")
        a.addButton(withTitle:"取消")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var nr = rows.indexOfSelectedItem+1, nc = cols.indexOfSelectedItem+1
        var cells:[[String]]?
        if paste.state == .on {
            guard let content = NSPasteboard.general.string(forType:.string) else { warn("剪贴板中没有数据。"); return }
            let values = content.split(whereSeparator:{$0.isNewline}).map { String($0).components(separatedBy:"\t") }
            let width = values.map(\.count).max() ?? 0
            guard values.count>=2 && values.count<=101 && width>=1 && width<=24 else {
                warn("请复制含表头和数据的单元格区域，最多 101 行、24 列。"); return
            }
            nr = values.count-1; nc = width; cells = values
        }
        let snippet = tableSnippet(nr,nc,cells,hasBooktabs:editor.string.contains("booktabs"))
        editor.replace(bodySelection(),snippet,select:"表格标题")
    }
    func commentLines() {
        let raw = editor.string as NSString
        let r = raw.lineRange(for:editor.selectedRange())
        let body = raw.substring(with:r)
        let rows = body.components(separatedBy:"\n")
        let remove = rows.allSatisfy { $0.isEmpty || $0.hasPrefix("%") }
        let text = rows.map { line -> String in
            if line.isEmpty { return line }
            if remove { return String(line.dropFirst(line.hasPrefix("% ") ? 2 : 1)) }
            return "% "+line
        }.joined(separator:"\n")
        editor.replace(r,text)
        editor.select(NSMakeRange(r.location,(text as NSString).length))
    }
}
