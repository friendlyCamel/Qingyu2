// friendlyCamel-2026-12-21
import AppKit
import PDFKit

let app = NSApplication.shared
let desk = Desk()
app.setActivationPolicy(desk.isTest ? .accessory : .regular)
app.delegate = desk
app.run()
