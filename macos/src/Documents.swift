import AppKit
import PDFKit
import UniformTypeIdentifiers

extension Desk {
    func warn(_ why:String,_ title:String = "晴雨貳号") {
        if isTest { print("FAILED \(title) \(why)"); exit(1) }
        let a = NSAlert()
        a.messageText = title
        a.informativeText = why
        a.addButton(withTitle:"知道了")
        a.runModal()
    }
    func status(_ text:String, _ color:NSColor = muted) {
        message.stringValue = text
        message.textColor = color
        message.toolTip = text
    }
    func historyFile(_ path:String) -> URL? {
        if path.hasPrefix("/") { return URL(fileURLWithPath:path) }
        return root.appendingPathComponent(path)
    }
    func remember(_ u:URL) {
        if isTest { return }
        let path = u.path.hasPrefix(root.path+"/") ? String(u.path.dropFirst(root.path.count+1)) : u.path
        history.removeAll { $0 == path }
        history.insert(path, at:0)
        history = Array(history.prefix(15))
        try? JSONEncoder().encode(history).write(to:historyURL,options:.atomic)
        makeMenus()
    }
    func canLeave() -> Bool {
        if !changed || file == nil { return true }
        let a = NSAlert()
        a.messageText = "保存对文稿的修改？"
        a.informativeText = file?.path ?? ""
        a.addButton(withTitle:"保存")
        a.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
        a.addButton(withTitle:"不保存")
        let r = a.runModal()
        if r == .alertThirdButtonReturn { return true }
        return r == .alertFirstButtonReturn && save()
    }
    func modified(_ u:URL) -> Date? { (try? u.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate }
    func load(_ u:URL, freshlyCreated:Bool = false) {
        do {
            let bytes = try Data(contentsOf:u)
            guard var raw = String(data:bytes,encoding:.utf8) else { throw problem("请选择 UTF-8 编码的 .tex 源文件。") }
            collaboration.reset()
            loading = true
            defer { loading = false }
            job = UUID()
            buildTask?.cancel()
            lastEnglish = nil
            autoPending?.cancel()
            setRunning(false)
            result = nil
            info.symbol = "text.alignleft"
            info.needsDisplay = true
            bom = raw.first == "\u{FEFF}"
            if bom { raw.removeFirst() }
            crlf = raw.contains("\r\n")
            raw = raw.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
            file = u
            saved = bytes
            toggle.state = .off
            editor.string = raw
            editor.style()
            editor.undoManager?.removeAllActions()
            changed = false
            window.title = u.folder.lastPathComponent + "  ·  " + u.lastPathComponent + "    —    晴雨貳号"
            sourceName.stringValue = u.lastPathComponent
            sourceName.toolTip = u.path
            let ns = raw as NSString
            let placeholder = ns.range(of:welcomeLine)
            let r = ns.range(of:#"\begin{document}"#)
            let selection = freshlyCreated && placeholder.location != NSNotFound ? placeholder :
                NSRange(location:r.location == NSNotFound ? 0 : min(ns.length,NSMaxRange(r)+1),length:0)
            editor.select(selection)
            if !freshlyCreated || placeholder.location == NSNotFound { editor.scrollToBeginningOfDocument(nil) }
            let output = target(u)
            let visible = inEnglish && !output.exists ? u.pdf : output
            lastPDFDate = modified(visible)
            let preview = (try? Data(contentsOf:visible)).flatMap(PDFDocument.init(data:))
            setPreviewLanguage(visible == u.englishPDF)
            show(preview)
            if !output.exists && inEnglish {status("按 ⌘R 生成英文 PDF",pine)}
            else if preview == nil { status("按 ⌘R 编译并预览",pine) }
            else if let ts = modified(u),let date = lastPDFDate,ts.timeIntervalSince(date)>1 {
                status("源文件已更新，按 ⌘R 重新编译")
            } else { status(inEnglish ? "已载入英文 PDF" : "已载入 PDF",pine) }
            remember(u)
            if freshlyCreated { compile() }
        } catch { warn(error.localizedDescription,"无法打开文稿") }
    }
    func openURL(_ u:URL) {
        guard canLeave() else { return }
        load(u)
        showWindow()
    }
    func open() {
        let a = NSOpenPanel()
        a.directoryURL = file?.folder.folder ?? manuscripts
        a.title = "打开 LaTeX 文稿"
        a.allowedContentTypes = [UTType(filenameExtension:"tex") ?? .plainText]
        a.allowsMultipleSelection = false
        if a.runModal() == .OK,let u = a.url { openURL(u) }
    }
    func new() {
        guard canLeave() else { return }
        let panel = NSAlert()
        panel.messageText = "新建 LaTeX 文稿"
        panel.informativeText = "文稿将保存在 \(manuscripts.path) 下的同名文件夹内。"
        let input = NSTextField(frame:NSRect(x:0,y:39,width:332,height:26))
        input.placeholderString = "文稿名称"
        input.stringValue = "我的文稿"
        var n = 2
        while manuscripts.appendingPathComponent(input.stringValue).exists {
            input.stringValue = "我的文稿 \(n)"; n += 1
        }
        let templates = NSPopUpButton(frame:NSRect(x:-3,y:0,width:338,height:28),pullsDown:false)
        templates.addItems(withTitles:["空白文稿  ·  中英文","完整示例  ·  图片、公式、表格"])
        let box = NSView(frame:NSRect(x:0,y:0,width:332,height:70))
        box.addSubview(input); box.addSubview(templates)
        panel.accessoryView = box
        panel.window.initialFirstResponder = input
        panel.addButton(withTitle:"创建")
        panel.addButton(withTitle:"取消")
        input.selectText(nil)
        while panel.runModal() == .alertFirstButtonReturn {
            do {
                let u = try newManuscript(input.stringValue,sample:templates.indexOfSelectedItem == 1)
                load(u,freshlyCreated:true)
                break
            } catch { warn(error.localizedDescription,"无法创建文稿") }
        }
    }
    func reveal() {
        if let u = file { NSWorkspace.shared.activateFileViewerSelecting([u]) }
        else { NSWorkspace.shared.open(manuscripts) }
    }
    @discardableResult func save() -> Bool {
        guard let u = file else { return false }
        do {
            let data = try Data(contentsOf:u)
            if data != saved {
                toggle.state = .off
                autoPending?.cancel()
                let panel = NSAlert()
                panel.messageText = "磁盘上的文件有新改动"
                panel.informativeText = "选“重新载入”会放弃编辑区的修改。选“覆盖文件”会用编辑区的内容替换磁盘版本。"
                panel.addButton(withTitle:"取消")
                panel.addButton(withTitle:"重新载入")
                panel.addButton(withTitle:"覆盖文件")
                let choice = panel.runModal()
                if choice == .alertSecondButtonReturn { load(u); return false }
                if choice != .alertThirdButtonReturn { return false }
            } else if !changed { return true }
            let raw = (bom ? "\u{FEFF}" : "") + (crlf ? editor.string.replacingOccurrences(of:"\n",with:"\r\n") : editor.string)
            let bytes = Data(raw.utf8)
            try bytes.write(to:u,options:.atomic)
            saved = bytes
            changed = false
            status("源码已保存，按 ⌘R 更新 PDF",pine)
            return true
        } catch {
            toggle.state = .off
            warn(error.localizedDescription,"保存失败，编辑区的内容仍在")
            return false
        }
    }
    func setRunning(_ active:Bool) {
        busy = active
        language.isEnabled = !active
        run.isEnabled = !active
        run.text = active ? "编译中…" : "编译  ⌘R"
    }
    func target(_ u:URL)->URL { inEnglish ? u.englishPDF : u.pdf }
    func setPreviewLanguage(_ english:Bool) {
        previewEnglish = english
        previewLabel.stringValue = english ? "英文 PDF" : "原文 PDF"
        previewLabel.textColor = english ? pine : ink
    }
    @objc func changeLanguage() {
        guard !busy else {return}
        if !isTest { UserDefaults.standard.set(inEnglish,forKey:"EnglishPDF") }
        makeMenus()
        compile()
    }
    func viewTranslation(){
        guard let v = lastEnglish else {
            status("开启中译英并成功编译后可查看英文源码"); return
        }
        var text = v.tex
        for key in v.files.keys.sorted() { text += "\n\n% ===== \(key) =====\n" + (v.files[key] ?? "") }
        showText("上次编译的英文源码   ·   可选择复制",text,log:true)
    }
    func compile() {
        autoPending?.cancel()
        guard !busy,let u = file,save() else { return }
        let token = UUID()
        job = token
        let source = saved
        collaboration.build="running"
        let translate = inEnglish
        let body = editor.string
        setRunning(true)
        status(translate ? "正在本机翻译并编译…" : "正在用 XeLaTeX 编译…",pine)
        buildTask = Task.detached(priority:.userInitiated) { [weak self] in
            let start = Date()
            let r:BuildResult
            do {
                var version:EnglishVersion?
                if translate {
                    if #available(macOS 26.4,*) {
                        version = try await EnglishTranslator.shared.translate(body,at:u)
                    } else { throw problem("中译英功能需要 macOS 26.4 或更高版本。可关闭开关编译原文。") }
                }
                try Task.checkCancellation()
                var built = Engine.build(u,english:version)
                built.english = version
                if let v = version {
                    built.notes = "本机中译英  ·  \(v.count) 个片段  ·  \(v.files.count+1) 个文件\n" + built.notes
                }
                built.elapsed = Date().timeIntervalSince(start)
                r = built
            } catch {
                let why = "中译英未完成  ·  " + error.localizedDescription
                r = BuildResult(notes:why,error:why)
            }
            guard !Task.isCancelled else {return}
            await MainActor.run { [weak self] in
                guard let self = self, self.job == token else { return }
                self.setRunning(false)
                self.collaboration.build="idle"
                if self.saved != source || self.changed || (try? Data(contentsOf:u)) != source || r.english?.current == false {
                    self.status("源码有新修改，等待重新编译")
                    if self.changed || self.saved != source || r.english?.current == false { self.schedule() }
                    return
                }
                self.present(r,for:u)
            }
        }
    }
    func present(_ r:BuildResult,for u:URL) {
        collaboration.build="failed"
        result = r
        info.symbol = r.error != nil ? "exclamationmark.triangle" : "text.alignleft"
        info.needsDisplay = true
        if let raw = r.data,let doc = PDFDocument(data:raw),doc.pageCount>0 {
            do {
                let out = r.english == nil ? u.pdf : u.englishPDF
                try raw.write(to:out,options:.atomic)
                lastPDFDate = modified(out)
                collaboration.build="success"
                if let version = r.english { lastEnglish = version }
                setPreviewLanguage(r.english != nil)
                show(doc,refresh:pdf.document != nil)
                let elapsed = String(format:"%.1f 秒",r.elapsed)
                let done = r.english != nil ? out.lastPathComponent + " 已生成" : "编译成功"
                status(done + (r.warning ? "，有排版提示" : "") + "  ·  " + elapsed, r.warning ? .systemOrange : pine)
            } catch { warn(error.localizedDescription,"PDF 保存失败") }
        } else {
            let whereAt = r.line.map { "第 \($0) 行" } ?? "编译失败"
            status(whereAt + " · " + (r.error ?? "请查看日志"),.systemRed)
            if let line = r.line, toggle.state == .off { go(line) }
        }
    }
    @objc func autoChanged() { if toggle.state == .on { compile() } else { autoPending?.cancel() } }
    func schedule() {
        autoPending?.cancel()
        guard toggle.state == .on && !loading else { return }
        let t = DispatchWorkItem { [weak self] in
            guard let self = self,self.toggle.state == .on else { return }
            if self.editor.hasMarkedText() { self.schedule() }
            else if !self.busy { self.compile() }
        }
        autoPending = t
        DispatchQueue.main.asyncAfter(deadline:.now()+1.25, execute:t)
    }
    func textDidChange(_ n:Notification) {
        guard !loading else { return }
        changed = true
        status("尚未保存")
        collaboration.changed()
        schedule()
    }
    func textViewDidChangeSelection(_ n:Notification) {
        let pos = editor.selectedRange().location
        let line = editor.lineFor(pos)
        cursor.stringValue = "行 \(line+1)    列 \(pos-editor.starts[line]+1)"
        editor.needsDisplay = true
    }
    func export() {
        guard let doc = pdf.document,let u = file else { status("按 ⌘R 编译后再导出"); return }
        if changed || result?.error != nil || busy || inEnglish != previewEnglish || (modified(u) ?? .distantPast) > (lastPDFDate ?? .distantPast) {
            let alert = NSAlert()
            alert.messageText = "导出当前预览？"
            alert.informativeText = "当前预览可能没有包含最新修改。可按 ⌘R 编译成功后再导出。"
            alert.addButton(withTitle:"导出当前预览")
            alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.pdf]
        save.directoryURL = u.folder
        save.nameFieldStringValue = u.folder.lastPathComponent + (previewEnglish ? "-en.pdf" : ".pdf")
        guard save.runModal() == .OK,let dest = save.url else { return }
        do {
            guard let bytes = doc.dataRepresentation() else { throw problem("未能读取预览。") }
            try bytes.write(to:dest,options:.atomic)
            status("已导出 " + dest.lastPathComponent,pine)
        } catch { warn(error.localizedDescription) }
    }
}
