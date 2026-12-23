import Foundation

let fm = FileManager.default
let root: URL = {
    if CommandLine.arguments.contains("--selftest") {
        return fm.temporaryDirectory.appendingPathComponent("Qingyu-test-" + UUID().uuidString, isDirectory: true)
    }
    let local = Bundle.main.bundleURL.deletingLastPathComponent()
    if local.appendingPathComponent(".recent.json").exists || local.appendingPathComponent(".qingyu-portable").exists {
        return local
    }
    return fm.urls(for:.documentDirectory, in:.userDomainMask)[0].appendingPathComponent("晴雨貳号", isDirectory:true)
}()
let resources = Bundle.main.resourceURL!
let manuscripts = root.appendingPathComponent("文稿", isDirectory: true)
let example = root.appendingPathComponent("示例/main.tex")
let welcomeLine = "从这里开始写作。"
let special: [Character:String] = [
    "\\": #"\textbackslash{}"#, "&": #"\&"#, "%": #"\%"#, "#": #"\#"#, "$": #"\$"#,
    "_": #"\_"#, "{": #"\{"#, "}": #"\}"#, "~": #"\textasciitilde{}"#, "^": #"\textasciicircum{}"#
]
func literal(_ text: String) -> String { text.map { special[$0] ?? String($0) }.joined() }
func problem(_ why: String) -> NSError {
    NSError(domain: "Qingyu2", code: 1, userInfo: [NSLocalizedDescriptionKey: why])
}
extension URL {
    var pdf: URL { deletingPathExtension().appendingPathExtension("pdf") }
    var exists: Bool { fm.fileExists(atPath: path) }
    var folder: URL { deletingLastPathComponent() }
}
func newManuscript(_ name: String, sample: Bool, in directory: URL = manuscripts) throws -> URL {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !name.hasPrefix("."), !name.hasSuffix("."), name.utf8.count <= 180,
          !name.contains(where: { "/\\:*?\"<>|".contains($0) || $0.isNewline || $0.isControlCode }) else {
        throw problem("请输入有效的文稿名，避免使用斜杠、冒号、问号等文件名特殊字符。")
    }
    let folder = directory.appendingPathComponent(name, isDirectory: true)
    let file = folder.appendingPathComponent("main.tex")
    let fig = folder.appendingPathComponent("figures", isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    guard !folder.exists else { throw problem("已有同名文稿。请换个名字，或打开原来的 main.tex。") }
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    try fm.createDirectory(at: fig, withIntermediateDirectories: false)
    let template = resources.appendingPathComponent(sample ? "example.tex" : "blank.tex")
    var body = try String(contentsOf: template, encoding: .utf8)
    if sample {
        try fm.copyItem(at: resources.appendingPathComponent("wave.pdf"), to: fig.appendingPathComponent("wave.pdf"))
    } else {
        body = body.replacingOccurrences(of: "__TITLE__", with: literal(name))
    }
    try Data(body.utf8).write(to: file, options: .withoutOverwriting)
    return file
}
extension Character {
    var isControlCode: Bool { unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
}
struct BuildResult {
    var data: Data?
    var english: EnglishVersion?
    var notes: String
    var error: String?
    var line: Int?
    var warning = false
    var elapsed: TimeInterval = 0
    init(data: Data? = nil, notes: String, error: String? = nil) {
        self.data = data
        self.notes = notes
        self.error = error
        if data != nil {
            warning = notes.contains("Missing character:") || notes.contains("undefined references") ||
                notes.contains("undefined citations") || notes.contains("LaTeX Warning: File") ||
                notes.contains("multiply defined") || notes.contains("Overfull \\hbox") ||
                notes.contains("Overfull \\vbox")
        } else if error == nil {
            let lines = notes.components(separatedBy: .newlines)
            let pattern = try! NSRegularExpression(pattern: #"^(?:.*\.tex:|l\.)(\d+)(?::|\s+)\s*(.*)$"#)
            for s in lines {
                let ns = s as NSString
                if let match = pattern.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
                    line = Int(ns.substring(with: match.range(at: 1)))
                    let message = ns.substring(with: match.range(at: 2))
                    if !message.isEmpty { self.error = message }
                    break
                }
            }
            self.error = self.error ?? lines.first { $0.hasPrefix("!") } ?? "请查看日志中的第一处错误。"
        }
    }
}
enum Engine {
    static let bin = "/Library/TeX/texbin"
    static let path = bin + "/xelatex"
    static func build(_ file: URL, english:EnglishVersion? = nil) -> BuildResult {
        let start = Date()
        let dir = fm.temporaryDirectory.appendingPathComponent("Qingyu2-" + UUID().uuidString, isDirectory: true)
        var notes = ""
        do {
            guard fm.isExecutableFile(atPath: path) else {
                throw problem("找不到 XeLaTeX。请检查这台 Mac 的 MacTeX 安装。")
            }
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: dir) }
            var input = "./" + file.lastPathComponent
            if let translated = english {
                var sources = translated.files
                sources[file.lastPathComponent] = translated.tex
                for (relative,text) in sources {
                    let url = dir.appendingPathComponent(relative).standardizedFileURL
                    guard url.path.hasPrefix(dir.standardizedFileURL.path + "/") else { throw problem("临时路径无效。") }
                    try fm.createDirectory(at:url.folder,withIntermediateDirectories:true)
                    try Data(text.utf8).write(to:url,options:.withoutOverwriting)
                }
                input = dir.appendingPathComponent(file.lastPathComponent).path
            }
            let job = file.deletingPathExtension().lastPathComponent
            let out = dir.appendingPathComponent(job + ".pdf")
            let logfile = dir.appendingPathComponent(job + ".log")
            for pass in 1...3 {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: path)
                task.currentDirectoryURL = file.folder
                task.arguments = ["-no-shell-escape", "-file-line-error", "-halt-on-error", "-interaction=nonstopmode",
                                  "-output-directory=" + dir.path, input]
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = bin + ":/usr/bin:/bin:/usr/sbin:/sbin"
                if english != nil { env["TEXINPUTS"] = dir.path + ":" + (env["TEXINPUTS"] ?? "") }
                env["openout_any"] = "p"
                env["max_print_line"] = "360"
                task.environment = env
                task.standardInput = FileHandle.nullDevice
                let pipe = Pipe()
                task.standardOutput = pipe
                task.standardError = pipe
                try task.run()
                let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timeout)
                let console = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                timeout.cancel()
                let stdout = String(decoding: console, as: UTF8.self)
                let log = (try? String(contentsOf: logfile, encoding: .utf8)) ?? stdout
                notes = "XeLaTeX  ·  第 \(pass) 遍\n" + file.path + "\n\n" + stdout
                if task.terminationStatus != 0 || !out.exists {
                    if task.terminationReason == .uncaughtSignal { throw problem("编译被中断或超时，请检查源文件。") }
                    return BuildResult(notes: notes)
                }
                if pass < 3 && (log.contains("Rerun to get") || log.contains("Please rerun LaTeX") ||
                                log.contains("Rerun LaTeX") || log.contains("Label(s) may have changed") ||
                                (pass == 1 && [".toc", ".lof", ".lot"].contains { dir.appendingPathComponent(job+$0).exists })) {
                    continue
                }
                var result = BuildResult(data: try Data(contentsOf: out), notes: notes)
                result.elapsed = Date().timeIntervalSince(start)
                return result
            }
            throw problem("编译后未找到 PDF。")
        } catch {
            return BuildResult(notes: notes + "\n" + error.localizedDescription, error: error.localizedDescription)
        }
    }
}
