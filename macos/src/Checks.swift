import AppKit
import PDFKit

// The self-test uses a fresh workspace, never the last opened document.
func testApp(_ desk: Desk) {
    precondition(root.lastPathComponent.hasPrefix("Qingyu-test-"))
    defer { try? fm.removeItem(at:root) }
    do {
        let sample = try newManuscript("示例",sample:true,in:root)
        let bytes = try Data(contentsOf:sample)
        desk.load(sample)
        try verifyAgent(desk,sample:sample)
        let built = Engine.build(sample)
        guard let pdf = built.data, let doc = PDFDocument(data:pdf),
              doc.pageCount == 1, doc.string?.contains("简谐振动") == true else {
            print(built.notes)
            throw problem("示例排版失败")
        }
        desk.present(built,for:sample)
        let first = try Data(contentsOf:sample.pdf)
        try Data("\\documentclass{article}\\begin{document}\\unknowncommand\\end{document}".utf8).write(to:sample)
        let broken = Engine.build(sample)
        guard broken.data == nil else { throw problem("应当拒绝错误命令") }
        desk.present(broken,for:sample)
        guard try Data(contentsOf:sample.pdf)==first else {throw problem("上次的 PDF 已变化")}
        try bytes.write(to:sample)
        desk.load(sample)
        if CommandLine.arguments.contains("--translation") {
            desk.language.state = .on
            desk.changeLanguage()
            let until = Date().addingTimeInterval(90)
            while desk.busy && Date()<until {
                _ = RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.03))
            }
            guard let english = desk.result?.english, sample.englishPDF.exists,
                  english.tex.contains("figures/wave.pdf"), english.tex.contains(#"\label{eq:motion}"#),
                  try Data(contentsOf:sample)==bytes, try Data(contentsOf:sample.pdf)==first else {
                print(desk.result?.notes ?? "Translation unavailable")
                throw problem("英文编译失败")
            }
            print("English PDF and source preservation OK")
        }
        print("PASS")
    } catch {
        print(error.localizedDescription)
        try? fm.removeItem(at:root)
        exit(1)
    }
    DispatchQueue.main.async { exit(0) }
}

private func verifyAgent(_ desk:Desk,sample:URL) throws {
    let host=desk.collaboration
    let endpoint=QYProtocol.name+"."+UUID().uuidString
    host.start(endpoint)
    defer {host.stop()}
    let client=MCPBridge(endpoint)
    func request(_ name:String,_ args:JObject=[:])->JObject {
        let done=DispatchSemaphore(value:0)
        final class Box {var data=JObject()}
        let b=Box()
        DispatchQueue.global().async {b.data=client.relay(name,args);done.signal()}
        while done.wait(timeout:.now()) != .success {
            _=RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.02))
        }
        return b.data
    }
    let first=request("qingyu_connect")
    guard first["state"] as? String=="pending" else {throw problem("IPC failed: \(first)")}
    precondition(request("qingyu_read")["error"] != nil)
    let source=desk.editor.string
    let r=(source as NSString).range(of:"位移与时间")
    desk.editor.select(r)
    precondition(host.allow(true))
    let grant=request("qingyu_read")
    precondition(grant["text"] as? String=="位移与时间")
    let rev=grant["revision"] as! String
    let edit:JObject=["revision":rev,"original":"位移与时间","replacement":"位移和时间","explanation":"自测"]
    precondition(request("qingyu_request_compile",["revision":rev])["error"] != nil)
    precondition(request("qingyu_propose",edit)["review"] as? String=="pending")
    precondition(desk.editor.string==source)
    host.reject()
    precondition(desk.editor.string==source)
    precondition(request("qingyu_propose",edit)["review"] as? String=="pending")
    precondition(host.apply(false))
    precondition(desk.editor.string.contains("位移和时间") && !host.active)
    precondition(request("qingyu_read")["error"] != nil)
    desk.editor.undoManager?.undo()
    precondition(desk.editor.string==source)
    _=request("qingyu_connect")
    precondition(host.allow(false))
    let current=request("qingyu_read")
    var fresh=edit
    fresh["revision"]=current["revision"]
    precondition(request("qingyu_propose",fresh)["error"] as? String=="ambiguous_original")
    fresh["original"] = #"\section{位移与时间}"#
    fresh["replacement"] = #"\section{位移和时间}"#
    precondition(request("qingyu_propose",fresh)["review"] as? String=="pending")
    let originalFile=try Data(contentsOf:sample)
    try Data("external change".utf8).write(to:sample)
    precondition(!host.apply(false) && desk.editor.string==source)
    try originalFile.write(to:sample)
    desk.editor.replace(r,"用户正在写作 📝")
    precondition(!host.apply(false))
    precondition(request("qingyu_propose",fresh)["error"] as? String=="stale_revision")
    precondition((request("qingyu_read")["text"] as? String)?.contains("用户正在写作 📝")==true)
    desk.load(sample)
    precondition(!host.active && request("qingyu_read")["error"] != nil && desk.editor.string==source)
    _=request("qingyu_connect")
    precondition(host.allow(false))
    let state=request("qingyu_status")
    precondition(request("qingyu_request_compile",["revision":state["revision"]!])["review"] as? String=="pending")
    precondition(!desk.busy && host.apply(false) && desk.busy)
    let timeout=Date().addingTimeInterval(60)
    while desk.busy && Date()<timeout {
        _=RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.02))
    }
    precondition(request("qingyu_status")["compile"] as? String=="success")
    precondition(request("qingyu_disconnect")["state"] as? String=="off")
    print("MCP IPC, consent, selection, undo, disk conflict, stale edits, document switch and approved compile OK")
}
