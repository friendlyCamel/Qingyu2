import AppKit

extension Desk {
    func makeMenus() {
        let bar = NSMenu()
        func group(_ name:String, parent:NSMenu? = nil,content:NSMenu? = nil) -> NSMenu {
            let item = NSMenuItem(title:name,action:nil,keyEquivalent:"")
            (parent ?? bar).addItem(item)
            let menu = content ?? NSMenu()
            menu.title = name
            item.submenu = menu
            return menu
        }
        let app = group("晴雨貳号")
        app.addItem(withTitle:"关于晴雨貳号",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"隐藏晴雨貳号",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"退出晴雨貳号",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let f = group("文件")
        menuItem(f,"新建文稿…","n"){ self.new() }
        menuItem(f,"打开…","o"){ self.open() }
        let recent = group("最近使用",parent:f)
        for entry in history {
            if let u = historyFile(entry),u.exists {
                menuItem(recent,u.folder.lastPathComponent+" / "+u.lastPathComponent) { self.openURL(u) }
            }
        }
        if !history.isEmpty {
            recent.addItem(.separator())
            menuItem(recent,"清除记录"){ self.history = []; try? Data("[]".utf8).write(to:self.historyURL,options:.atomic); self.makeMenus() }
        }
        f.addItem(.separator())
        menuItem(f,"保存","s"){ self.save() }
        menuItem(f,"导出 PDF…","e",flags:[.command,.shift]){ self.export() }
        menuItem(f,"在访达中显示文稿","f",flags:[.command,.option]){ self.reveal() }
        menuItem(f,"打开文稿文件夹"){ NSWorkspace.shared.open(manuscripts) }
        f.addItem(.separator())
        f.addItem(withTitle:"关闭",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let e = group("编辑")
        e.addItem(withTitle:"撤销",action:Selector(("undo:")),keyEquivalent:"z")
        e.addItem(withTitle:"重做",action:Selector(("redo:")),keyEquivalent:"Z")
        e.addItem(.separator())
        e.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        e.addItem(withTitle:"复制",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        e.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        e.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        e.addItem(.separator())
        menuItem(e,"查找与替换…","f"){ self.find() }
        menuItem(e,"跳到行…","l"){ self.askLine() }
        menuItem(e,"注释或取消注释","/"){ self.commentLines() }
        let insert = group("插入")
        menuItem(insert,"图片…","i",flags:[.command,.shift]){ self.choosePicture() }
        menuItem(insert,"表格…","t",flags:[.command,.shift]){ self.insertTable() }
        _ = group("公式",parent:insert,content:snippets(equations))
        _ = group("格式",parent:insert,content:snippets(styles))
        let build = group("编译")
        menuItem(build,"保存并编译","r"){ self.compile() }
        let translate = menuItem(build,"编译时中译英","r",flags:[.command,.shift]){
            guard !self.busy else {return}
            self.language.state = self.inEnglish ? .off : .on
            self.changeLanguage()
        }
        translate.state = language.state
        menuItem(build,"查看英文源码…"){ self.viewTranslation() }
        menuItem(build,"打开中英术语表…"){
            if !glossaryFile.exists,let sample = try? Data(contentsOf:resources.appendingPathComponent("terms.txt")) {
                try? sample.write(to:glossaryFile,options:.withoutOverwriting)
            }
            if !NSWorkspace.shared.open(glossaryFile) { self.warn("无法打开术语表，请检查文件权限。") }
        }
        menuItem(build,"查看编译日志","l",flags:[.command,.shift]){ self.showLog() }
        let v = group("显示")
        menuItem(v,"增大源码字号","="){ self.font(1) }
        menuItem(v,"减小源码字号","-"){ self.font(-1) }
        menuItem(v,"恢复默认字号","0"){ self.font(14-self.editor.fontSize) }
        v.addItem(.separator())
        menuItem(v,"预览适合页宽"){ self.widthZoom() }
        menuItem(v,"预览适合整页"){ self.wholePage() }
        menuItem(v,"切换全屏","f",flags:[.control,.command]){ self.window.toggleFullScreen(nil) }
        let ai=group("AI 协作")
        menuItem(ai,"连接与审阅…","k",flags:[.command,.shift]){ self.collaboration.panel() }
        menuItem(ai,"停止共享"){ self.collaboration.reset();self.status("共享已关闭") }
        ai.addItem(.separator())
        menuItem(ai,"复制 Codex 连接命令"){ self.collaboration.copyConfig(1) }
        menuItem(ai,"复制 Claude Code 连接命令"){ self.collaboration.copyConfig(2) }
        menuItem(ai,"复制通用 MCP 配置"){ self.collaboration.copyConfig(3) }
        let help = group("帮助")
        menuItem(help,"使用说明"){ self.readGuide() }
        menuItem(help,"打开中英文示例"){ self.openURL(example) }
        NSApp.mainMenu = bar
    }
    func font(_ delta:CGFloat) {
        if editor.hasMarkedText() { return }
        editor.fontSize = min(26,max(11,editor.fontSize+delta))
        editor.style()
        UserDefaults.standard.set(editor.fontSize,forKey:"CodeSize")
        editor.scrollRangeToVisible(editor.selectedRange())
    }
    func find() {
        window.makeFirstResponder(editor)
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        editor.performTextFinderAction(item)
    }
    func go(_ line:Int) {
        let p = editor.starts[min(max(0,line-1),editor.starts.count-1)]
        editor.select(NSMakeRange(p,0))
        editor.showFindIndicator(for:(editor.string as NSString).lineRange(for:NSMakeRange(p,0)))
    }
    func askLine() {
        let a = NSAlert()
        a.messageText = "跳到行"
        let input = NSTextField(frame:NSRect(x:0,y:0,width:245,height:25))
        input.placeholderString = "1 – \(editor.starts.count)"
        a.accessoryView = input
        a.window.initialFirstResponder = input
        a.addButton(withTitle:"前往")
        a.addButton(withTitle:"取消")
        if a.runModal() == .alertFirstButtonReturn { go(input.integerValue) }
    }
    func outline(_ v:NSView) {
        let m = NSMenu()
        let re = try! NSRegularExpression(pattern:#"^\s*\\(chapter|section|subsection|subsubsection|title)\*?(?:\[[^\]]*\])?\{([^}]+)"#)
        for (i,s) in editor.string.components(separatedBy:"\n").enumerated() {
            let ns = s as NSString
            if let match = re.firstMatch(in:s,range:NSMakeRange(0,ns.length)) {
                let level = ns.substring(with:match.range(at:1))
                let title = ns.substring(with:match.range(at:2))
                let item = menuItem(m,title){ [weak self] in self?.go(i+1) }
                item.indentationLevel = level == "subsection" ? 1 : (level == "subsubsection" ? 2 : 0)
            }
        }
        if m.items.isEmpty { m.addItem(withTitle:"尚无章节标题",action:nil,keyEquivalent:"") }
        showMenu(m,v)
    }
    func readGuide() {
        let text = (try? String(contentsOf:resources.appendingPathComponent("guide.txt"),encoding:.utf8)) ?? ""
        showText("晴雨貳号   ·   使用说明",text)
    }
    func showLog() {
        guard let r = result else { status("尚无编译日志，按 ⌘R 开始"); return }
        let msg = r.error.map { err in "编译失败    " + (r.line.map{"第 \($0) 行  "} ?? "") + err + "\n\n" } ?? ""
        showText("XeLaTeX   ·   编译日志",msg + r.notes,log:true)
    }
    func showText(_ name:String,_ contents:String,log:Bool = false) {
        logPanel?.close()
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:695,height:510),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.title = name
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.textContainerInset = NSSize(width:18,height:16)
        view.string = contents
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        view.textStorage?.addAttributes([.paragraphStyle:p,.font:log ? NSFont.monospacedSystemFont(ofSize:12,weight:.regular) : NSFont.systemFont(ofSize:14),.foregroundColor:ink],range:NSMakeRange(0,(contents as NSString).length))
        view.backgroundColor = paper
        panel.contentView = scroll
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        logPanel = panel
    }
}
