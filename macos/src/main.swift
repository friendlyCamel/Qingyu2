// friendlyCamel-2026-12-21
import AppKit
import PDFKit

if CommandLine.arguments.dropFirst().first=="--mcp" {
    MCPBridge().run()
    exit(0)
}
let app = NSApplication.shared
let desk = Desk()
app.setActivationPolicy(desk.isTest ? .accessory : .regular)
app.delegate = desk
app.run()
