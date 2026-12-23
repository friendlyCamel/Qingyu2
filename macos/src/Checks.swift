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
