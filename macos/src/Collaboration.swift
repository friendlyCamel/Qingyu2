import AppKit
import CoreFoundation

private func qyMessage(_ port:CFMessagePort?,_ code:Int32,_ data:CFData?,
                       _ info:UnsafeMutableRawPointer?) -> Unmanaged<CFData>? {
    guard let data=data, CFDataGetLength(data)<=512*1024,let info=info,
          let packet=QYProtocol.decode(data as Data) as? JObject else {return nil}
    let host=Unmanaged<Collaboration>.fromOpaque(info).takeUnretainedValue()
    return .passRetained(QYProtocol.encode(host.receive(packet)) as CFData)
}
struct Suggestion {
    let id=UUID()
    let revision:String
    let range:NSRange?
    let before:String
    let after:String
    let reason:String
}
final class Collaboration {
    unowned let desk:Desk
    var port:CFMessagePort?
    private var timer:Timer?
    private var owner=""
    private var labelName=""
    private var until=Date.distantPast
    private var selected:NSRange?
    private var mode="off"
    private var revision=UUID().uuidString
    private var pending:Suggestion?
    private var last="none"
    private var lastOwner=""
    private var applying=false
    var build="idle"
    init(_ d:Desk){desk=d}
    var active:Bool {mode=="selection" || mode=="document"}
    func start(_ endpoint:String = QYProtocol.name) {
        var ctx=CFMessagePortContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),
                                     retain:nil,release:nil,copyDescription:nil)
        var ignored:DarwinBoolean=false
        guard let p=CFMessagePortCreateLocal(nil,endpoint as CFString,qyMessage,&ctx,&ignored),
              !ignored.boolValue else {desk.agent.text="协作不可用";return}
        port=p
        CFMessagePortSetDispatchQueue(p,DispatchQueue.main)
        timer=Timer.scheduledTimer(withTimeInterval:5,repeats:true){ [weak self] _ in self?.expire() }
    }
    func stop() {
        reset()
        timer?.invalidate()
        if let p=port {CFMessagePortInvalidate(p)}
        port=nil
    }
    private func refresh() {
        let s=pending != nil ? "待审建议" : (["off":"AI 协作","pending":"连接请求","selection":"共享选段","document":"共享全文"][mode] ?? "AI 协作")
        desk.agent.text=s
        desk.agent.setAccessibilityLabel(s)
        desk.agent.toolTip=mode=="off" ? "连接本机 MCP 客户端" : "\(s) · \(labelName) · 点击管理或停止共享"
    }
    func reset(_ outcome:String="disconnected") {
        if !owner.isEmpty { lastOwner=owner;last=outcome }
        owner="";labelName="";mode="off";selected=nil;pending=nil
        revision=UUID().uuidString;build="idle";refresh()
    }
    private func expire(){
        if mode != "off" && Date() >= until {reset("expired");desk.status("AI 协作已到期")}
    }
    func changed(){
        build="idle"
        revision=UUID().uuidString
        if applying {return}
        if mode=="selection" {reset("stale");desk.status("文稿有改动，已停止共享选段");return}
        if pending != nil {pending=nil;last="stale";refresh();desk.status("旧建议已失效，请让 Agent 重新读取")}
    }
    private var code:String {String(owner.prefix(8)).uppercased()}
    private var scope:NSRange {selected ?? NSRange(location:0,length:(desk.editor.string as NSString).length)}
    private var text:String {(desk.editor.string as NSString).substring(with:scope)}
    func allow(_ selection:Bool)->Bool {
        expire()
        guard mode=="pending",desk.file != nil,!desk.editor.hasMarkedText() else {return false}
        let r=desk.editor.selectedRange()
        if selection && r.length==0 {return false}
        selected=selection ? r : nil
        mode=selection ? "selection":"document"
        revision=UUID().uuidString;until=Date().addingTimeInterval(900)
        last="none";build="idle";refresh();desk.status("已授权 \(labelName)，点击底栏可随时停止")
        return true
    }
    private func current()->JObject {
        var out:JObject=["state":mode,"pairing_code":code,"review":pending != nil ? "pending":last,
                         "expires_in":max(0,Int(until.timeIntervalSinceNow))]
        if active {
            out["revision"]=revision
            if mode=="document" {out["compile"]=desk.busy ? "running":build}
        } else if mode=="pending" {out["hint"]="请在晴雨貳号底栏点「连接请求」，核对配对码，选择共享范围。"}
        return out
    }
    func receive(_ packet:JObject)->JObject {
        expire()
        guard let session=packet["session"] as? String, UUID(uuidString:session) != nil,
              let name=packet["name"] as? String,let args=packet["args"] as? JObject,
              QYProtocol.valid(name,args) else {return ["error":"invalid_request"]}
        if name=="qingyu_disconnect" {
            if owner==session {reset()}
            return ["state":"off"]
        }
        if name=="qingyu_connect" && mode=="off" {
            guard desk.file != nil else {return ["error":"no_document"]}
            owner=session
            labelName=String((packet["client"] as? String ?? "MCP").prefix(36).filter{$0.isLetter || $0.isNumber || "-_. ".contains($0)})
            if labelName.isEmpty {labelName="MCP"}
            mode="pending";last="none";until=Date().addingTimeInterval(180)
            refresh();desk.status("Agent 请求连接 · 核对 \(code) 后点「连接请求」",pine)
        }
        if session != owner {
            if name=="qingyu_status" {return ["state":"off","review":lastOwner==session ? last:"none"]}
            return ["error":name=="qingyu_connect" ? "busy":"not_authorized"]
        }
        if name=="qingyu_status" || name=="qingyu_connect" {return current()}
        guard active else {return ["error":"awaiting_consent"]}
        if desk.editor.hasMarkedText() || desk.loading {return ["error":"editor_busy"]}
        if let rev=args["revision"] as? String,rev != revision {return ["error":"stale_revision"]}
        if name=="qingyu_read" {
            let offset=args["offset"] as? Int ?? 0
            if offset>0 && args["revision"]==nil {return ["error":"revision_required"]}
            let chars=text.unicodeScalars
            guard let start=chars.index(chars.startIndex,offsetBy:offset,limitedBy:chars.endIndex) else {return ["error":"invalid_offset"]}
            let end=chars.index(start,offsetBy:args["limit"] as? Int ?? 6000,limitedBy:chars.endIndex) ?? chars.endIndex
            var out=current()
            out["text"]=String(chars[start..<end]);out["offset"]=offset
            if end != chars.endIndex {out["next_offset"]=offset+chars.distance(from:start,to:end)}
            return out
        }
        guard pending==nil else {return ["error":"review_pending"]}
        if name=="qingyu_propose" {
            guard let before=args["original"] as? String,let after=args["replacement"] as? String,
                  let reason=args["explanation"] as? String,!before.utf8.elementsEqual(after.utf8),
                  !after.unicodeScalars.contains("\r") else {return ["error":"invalid_edit"]}
            let all=text as NSString
            if before.isEmpty && all.length>0 {return ["error":"original_not_found"]}
            let r=before.isEmpty ? NSRange(location:0,length:0):all.range(of:before,options:.literal)
            guard r.location != NSNotFound else {return ["error":"original_not_found"]}
            if r.length>0 {
                let next=NSRange(location:r.location+1,length:all.length-r.location-1)
                if all.range(of:before,options:.literal,range:next).location != NSNotFound {return ["error":"ambiguous_original"]}
            }
            pending=Suggestion(revision:revision,range:NSRange(location:scope.location+r.location,length:r.length),
                               before:before,after:after,reason:reason)
        } else if name=="qingyu_request_compile" {
            guard mode=="document" else {return ["error":"full_document_required"]}
            pending=Suggestion(revision:revision,range:nil,before:"",after:"",reason:"请求保存并编译当前文稿")
        } else {return ["error":"unknown_tool"]}
        refresh();desk.status("收到 \(labelName) 的建议，点击「待审建议」",pine)
        return current()
    }
    func reject(){pending=nil;last="rejected";refresh();desk.status("已拒绝，源码保持原样")}
    func apply(_ compile:Bool)->Bool {
        expire()
        guard let p=pending,active,p.revision==revision,!desk.editor.hasMarkedText(),!desk.busy,
              !desk.loading,let file=desk.file,(try? Data(contentsOf:file))==desk.saved else {return false}
        let wasSelected=mode=="selection"
        if let r=p.range {
            let s=desk.editor.string as NSString
            guard NSMaxRange(r)<=s.length, s.substring(with:r).utf8.elementsEqual(p.before.utf8) else {return false}
            pending=nil;applying=true
            desk.editor.replace(r,p.after)
            applying=false
            revision=UUID().uuidString
            desk.status("已采纳建议，可用 ⌘Z 撤销",pine)
        } else {pending=nil}
        last="accepted"
        if wasSelected {reset("accepted")} else {refresh()}
        if compile || p.range==nil {desk.compile()}
        return true
    }
    private func box(_ s:String,_ height:CGFloat)->NSScrollView {
        let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:525,height:height))
        scroll.hasVerticalScroller=true
        scroll.borderType = .bezelBorder
        let tv=NSTextView(frame:NSRect(x:0,y:0,width:500,height:height))
        tv.isEditable=false;tv.isRichText=false;tv.font = .monospacedSystemFont(ofSize:13, weight:.regular)
        tv.textContainerInset=NSSize(width:6,height:5)
        tv.autoresizingMask=[.width];tv.string=s
        scroll.documentView=tv
        return scroll
    }
    func panel(){
        expire()
        let a=NSAlert()
        if port == nil {desk.warn("请关闭其他晴雨貳号实例后重新打开。");return}
        if mode=="off" {
            a.messageText="AI 协作 · 等待本机客户端"
            a.informativeText="配置好 MCP 后，在 Agent 中说「调用 qingyu_connect，等我确认」。核对配对码后再授权。共享默认关闭。"
            for title in ["关闭","复制 Codex 命令","复制 Claude Code 命令","复制 MCP JSON"] {a.addButton(withTitle:title)}
            let index=a.runModal().rawValue-1000
            if index>0 && index<=3 {copyConfig(index)}
        } else if mode=="pending" {
            let previous=owner
            a.messageText="核对配对码   \(code)"
            a.informativeText="客户端自报名称 · \(labelName)\n共享范围包括未保存的文字。客户端可能将内容发送到外部模型。未公开文稿请谨慎授权。\n\n授权最多 15 分钟，切换文稿即断开。选段共享在修改后结束。"
            a.addButton(withTitle:"拒绝")
            a.addButton(withTitle:"仅共享选段").isEnabled=desk.editor.selectedRange().length>0
            a.addButton(withTitle:"共享整篇")
            let answer=a.runModal()
            guard previous==owner && mode=="pending" else {return}
            if answer != .alertSecondButtonReturn && answer != .alertThirdButtonReturn {reset("denied")}
            else if !allow(answer == .alertSecondButtonReturn) {desk.status("请重新选择或发起连接")}
        } else if let p=pending {
            a.messageText=p.range==nil ? "允许保存并编译？":"审阅修改 · \(labelName)"
            a.informativeText="\(p.reason)\n\n请核对 LaTeX 命令。采纳后遵循当前的自动编译设置。"
            if p.range != nil {
                let stack=NSStackView(views:[label("原文"),box(p.before,112),label("建议替换为"),box(p.after,155)])
                stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=7
                stack.frame=NSRect(x:0,y:0,width:525,height:326)
                for v in stack.views where v is NSScrollView {
                    v.widthAnchor.constraint(equalToConstant:525).isActive=true
                    v.heightAnchor.constraint(equalToConstant:v.frame.height).isActive=true
                }
                a.accessoryView=stack
            }
            for title in ["稍后","拒绝",p.range==nil ? "保存并编译":"采纳"] {a.addButton(withTitle:title)}
            if p.range != nil {a.addButton(withTitle:"采纳并编译")}
            let answer=a.runModal().rawValue-1000
            guard pending?.id==p.id else {return}
            if answer==1 {reject()}
            if answer>=2 && !apply(answer==3) {desk.warn("建议已过期、外部文件发生变化或编辑器正忙。请确认当前文稿后再试。")}
        } else {
            a.messageText=mode=="selection" ? "正在共享选段":"正在共享整篇"
            a.informativeText="\(labelName) · \(code)\n授权剩余约 \(max(1,Int(ceil(until.timeIntervalSinceNow/60)))) 分钟。建议需要你审阅后才能应用。"
            a.addButton(withTitle:"继续协作");a.addButton(withTitle:"停止共享")
            if a.runModal() == .alertSecondButtonReturn {reset()}
        }
    }
    func copyConfig(_ option:Int) {
        guard let exe=Bundle.main.executablePath else {return}
        let quoted="'"+exe.replacingOccurrences(of:"'",with:"'\\''")+"' --mcp"
        let config=["mcpServers":["qingyu":["command":exe,"args":["--mcp"]] as JObject]]
        let s=option==1 ? "codex mcp add qingyu -- "+quoted :
             option==2 ? "claude mcp add --transport stdio --scope user qingyu -- "+quoted :
             String(decoding:QYProtocol.encode(config),as:UTF8.self)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s,forType:.string)
        desk.status("已复制连接配置",pine)
    }
}
