import AppKit
import PDFKit
import UniformTypeIdentifiers

final class Desk: NSObject, NSApplicationDelegate, NSTextViewDelegate, NSWindowDelegate, NSSplitViewDelegate {
    let editor = SourceView(frame:NSRect(x:0,y:0,width:560,height:680))
    let window = MainWindow(contentRect:NSRect(x:0,y:0,width:1220,height:810),
                           styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let divider = Divider()
    let sourceScroll = NSScrollView()
    let pdf = PDFView()
    let message = label("就绪",color:muted)
    let cursor = label("行 1    列 1",color:muted)
    let page = label("—",weight:.medium,color:muted)
    let sourceName = label("main.tex",color:muted)
    let toggle = NSSwitch()
    let language = NSSwitch()
    let previewLabel = label("PDF 预览",size:13,weight:.semibold)
    var inEnglish:Bool { language.state == .on }
    var previewEnglish = false
    var buildTask:Task<Void,Never>?
    var lastEnglish:EnglishVersion?
    let run = Tool("编译  ⌘R","play.fill","保存源码并生成 PDF  ⌘R",primary:true,width:108) { _ in }
    let fit = Tool("","arrow.left.and.right","适合页宽",small:true) { _ in }
    let info = Tool("日志","text.alignleft","查看编译日志",small:true) { _ in }
    let agent = Tool("AI 协作","person.2","管理本机 MCP 协作",small:true,width:100) { _ in }
    lazy var collaboration=Collaboration(self)
    var file: URL?
    var pendingOpen: URL?
    var saved = Data()
    var crlf = false
    var bom = false
    var changed = false { didSet { window.isDocumentEdited = changed } }
    var loading = false
    var busy = false
    var beforeStart = true
    var autoPending: DispatchWorkItem?
    var job = UUID()
    var result: BuildResult?
    var followWidth = true
    var lastWidth = CGFloat(0)
    var lastPDFDate:Date?
    var logPanel: NSPanel?
    var isTest: Bool { CommandLine.arguments.contains("--selftest") }
    let historyURL = root.appendingPathComponent(".recent.json")
    var history = [String]()
    var availableHeight: CGFloat { NSScreen.main?.visibleFrame.height ?? 824 }
    func applicationDidFinishLaunching(_ n: Notification) {
        configure()
        makeMenus()
        beforeStart = false
        if isTest { testApp(self); return }
        collaboration.start()
        history = (try? JSONDecoder().decode([String].self,from: Data(contentsOf:historyURL))) ?? []
        let last = history.compactMap { historyFile($0) }.first { $0.exists }
        if let u = pendingOpen ?? last, u.exists { load(u) }
        if file == nil {
            if !example.exists {
                do { try _ = newManuscript("示例",sample:true,in:root) }
                catch { if !example.exists { warn(error.localizedDescription) } }
            }
            if example.exists { load(example) }
        }
        showWindow()
        if file == nil { new() }
    }
    func applicationWillTerminate(_ notification:Notification) { collaboration.stop() }
    func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        DispatchQueue.main.async { [self] in
            adjustZoom()
            if editor.window != nil { window.makeFirstResponder(editor) }
        }
    }
    func application(_ app:NSApplication,open urls:[URL]) {
        guard let u = urls.first(where:{$0.pathExtension.lowercased() == "tex"}) else { return }
        if beforeStart { pendingOpen = u; return }
        openURL(u)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if !window.isVisible || canLeave() { return .terminateNow }
        return .terminateCancel
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { canLeave() }
    func configure() {
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = "晴雨貳号"
        window.minSize = NSSize(width:1040,height:570)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:850)
        let width = isTest ? 1230 : min(1460,screen.width-50)
        let height = isTest ? 832 : min(990,screen.height-38)
        window.setContentSize(NSSize(width:width,height:height))
        window.center()
        window.setFrameAutosaveName(isTest ? "Qingyu2Testing" : "Qingyu2Main")
        window.backgroundColor = paper
        window.contentView = Surface(paper)
        window.tabbingMode = .disallowed
        let mark = label("晴雨貳号",size:19,weight:.bold,color:pine)
        let type = label("LaTeX",size:16,weight:.semibold,color:pine)
        type.font = NSFont(name:"NewYorkMedium-Semibold",size:17) ?? NSFont(name:"Baskerville-SemiBold",size:18)
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(autoChanged)
        toggle.toolTip = "开启后，停笔约 1 秒自动保存并编译当前文稿"
        language.controlSize = .small
        language.target = self
        language.action = #selector(changeLanguage)
        language.toolTip = "在这台 Mac 上把中文翻译为英文，另存为 -en.pdf。原文会保留。"
        if #available(macOS 26.4,*) {
            language.state = !isTest && (UserDefaults.standard.object(forKey:"EnglishPDF") as? Bool ?? true) ? .on : .off
        }
        run.handler = { [weak self] _ in self?.compile() }
        let strip = bar([mark,type,space(9),rule(),space(2),
            Tool("新建","plus.square","新建文稿  ⌘N"){[weak self] _ in self?.new()},
            Tool("打开","folder","打开 .tex 文稿  ⌘O"){[weak self] _ in self?.open()},
            Tool("保存","square.and.arrow.down","保存源码  ⌘S"){[weak self] _ in _ = self?.save()},
            space(3),rule(),space(3),
            Tool("图片","photo","导入 PNG、JPEG 或 PDF"){[weak self] _ in self?.choosePicture()},
            Tool("公式","function","插入公式"){[weak self] v in self?.formulaMenu(v)},
            Tool("表格","tablecells","插入表格"){[weak self] _ in self?.insertTable()},
            Tool("格式","text.alignleft","标题、列表、加粗等"){[weak self] v in self?.formatMenu(v)},
            space(),label("中译英",size:12,weight:.semibold,color:pine),language,space(5),
            label("自动编译",size:12,weight:.medium,color:muted),toggle,space(8),run],
            height:59,gap:5,pad:18,color:paper)
        divider.isVertical = true
        divider.dividerStyle = .thin
        divider.delegate = self
        let left = Surface(paper), right = Surface(stageColor)
        sourceName.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let leftBar = bar([label("源码",size:13,weight:.semibold),space(1),sourceName,space(),
            Tool("大纲","list.bullet.indent","跳转到章节",small:true){[weak self] v in self?.outline(v)},
            Tool("","magnifyingglass","查找  ⌘F",small:true){[weak self] _ in self?.find()},
            rule(),Tool("","minus","缩小字号",small:true){[weak self] _ in self?.font(-1)},
            Tool("","plus","放大字号",small:true){[weak self] _ in self?.font(1)}],
            height:39,gap:5,pad:15,color:tint)
        sourceScroll.drawsBackground = true
        sourceScroll.backgroundColor = paper
        sourceScroll.hasVerticalScroller = true
        sourceScroll.hasHorizontalScroller = false
        sourceScroll.autohidesScrollers = true
        sourceScroll.borderType = .noBorder
        sourceScroll.contentView.drawsBackground = false
        editor.prepare()
        editor.delegate = self
        editor.importImage = { [weak self] u,d in self?.addPicture(u,d) }
        sourceScroll.documentView = editor
        editor.fontSize = isTest ? 14 : min(max(UserDefaults.standard.object(forKey:"CodeSize") as? CGFloat ?? 14,11),26)
        editor.style()
        page.alignment = .center
        page.widthAnchor.constraint(greaterThanOrEqualToConstant:42).isActive = true
        fit.handler = { [weak self] _ in self?.widthZoom() }
        let rightBar = bar([previewLabel,space(),
            Tool("","chevron.left","上一页",small:true){[weak self] _ in self?.pdf.goToPreviousPage(nil)},
            page, Tool("","chevron.right","下一页",small:true){[weak self] _ in self?.pdf.goToNextPage(nil)},
            rule(),Tool("","minus","缩小预览",small:true){[weak self] _ in self?.zoom(-1)},
            Tool("","plus","放大预览",small:true){[weak self] _ in self?.zoom(1)},fit,
            Tool("","doc","适合整页",small:true){[weak self] _ in self?.wholePage()},
            rule(), Tool("导出","square.and.arrow.up","将当前 PDF 另存到其他位置",small:true){[weak self] _ in self?.export()}],
            height:39,gap:4,pad:15,color:tint)
        pdf.autoScales = false
        pdf.displayMode = .singlePageContinuous
        pdf.displayDirection = .vertical
        pdf.backgroundColor = stageColor
        pdf.displaysPageBreaks = true
        pdf.pageBreakMargins = NSEdgeInsets(top:12,left:10,bottom:12,right:10)
        pdf.minScaleFactor = 0.12
        pdf.maxScaleFactor = 5.0
        NotificationCenter.default.addObserver(self,selector:#selector(updatePage),name:.PDFViewPageChanged,object:pdf)
        vertical(left,[leftBar,sourceScroll])
        vertical(right,[rightBar,pdf])
        divider.addArrangedSubview(left)
        divider.addArrangedSubview(right)
        agent.handler = { [weak self] _ in self?.collaboration.panel() }
        info.handler = { [weak self] _ in self?.showLog() }
        message.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let status = bar([cursor,rule(),label("UTF-8",color:muted),rule(),label("XeLaTeX",color:muted),
            space(),message,agent,info,rule(),Tool("文稿位置","folder","在访达中显示当前文稿",small:true){[weak self] _ in self?.reveal()}],
            height:33,gap:12,pad:16,color:tint,bottom:false)
        vertical(window.contentView!,[strip,divider,status])
        window.contentView!.layoutSubtreeIfNeeded()
        divider.setPosition(floor(divider.frame.width*0.49),ofDividerAt:0)
        window.contentView!.layoutSubtreeIfNeeded()
    }
    func splitView(_ sv:NSSplitView,constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex:Int)->CGFloat { 385 }
    func splitView(_ sv:NSSplitView,constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex:Int)->CGFloat { sv.frame.width-397 }
    func splitViewDidResizeSubviews(_ n:Notification) {
        DispatchQueue.main.async { [weak self] in self?.adjustZoom() }
    }
    func windowDidResize(_ notification:Notification) { adjustZoom() }
    @objc func updatePage() {
        guard let doc = pdf.document, let p = pdf.currentPage else { page.stringValue = "—"; return }
        page.stringValue = "\(doc.index(for:p)+1) / \(doc.pageCount)"
    }
    func widthZoom() { followWidth = true; lastWidth = 0; adjustZoom() }
    func wholePage() {
        followWidth = false
        if let p = pdf.currentPage {
            let rect = p.bounds(for:pdf.displayBox)
            pdf.scaleFactor = min((pdf.bounds.width-38)/rect.width,(pdf.bounds.height-30)/rect.height)
            pdf.go(to:p)
        }
    }
    func zoom(_ direction:Int) { followWidth = false; if direction > 0 { pdf.zoomIn(nil) } else { pdf.zoomOut(nil) } }
    func adjustZoom() {
        guard followWidth, pdf.bounds.width > 120, abs(lastWidth-pdf.bounds.width) > 0.5,
              let p = pdf.document?.page(at:0) else { return }
        lastWidth = pdf.bounds.width
        pdf.scaleFactor = (pdf.bounds.width-36) / p.bounds(for:pdf.displayBox).width
    }
    func show(_ doc:PDFDocument?, refresh:Bool = false) {
        let location = refresh ? pdf.currentDestination : nil
        let number = location?.page.flatMap { pdf.document?.index(for:$0) } ?? 0
        let scale = pdf.scaleFactor
        pdf.document = doc
        if !refresh || followWidth { widthZoom() } else { pdf.scaleFactor = scale }
        if let d = location,let p = doc?.page(at:min(number,(doc?.pageCount ?? 1)-1)) {
            pdf.go(to: PDFDestination(page:p,at:d.point))
        } else { pdf.goToFirstPage(nil) }
        updatePage()
    }
}
