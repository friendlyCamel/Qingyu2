import AppKit
import Foundation

let destination = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let cg = NSGraphicsContext.current!.cgContext
        cg.scaleBy(x: CGFloat(px)/1024, y: CGFloat(px)/1024)
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
        }
        let path = NSBezierPath(roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828), xRadius: 188, yRadius: 188)
        cg.saveGState()
        cg.setShadow(offset: CGSize(width:0,height:-14), blur:24, color:NSColor.black.withAlphaComponent(0.22).cgColor)
        color(0x073D3F).setFill()
        path.fill()
        cg.restoreGState()
        NSGradient(starting: color(0x19978A), ending: color(0x07373F))!.draw(in: path, angle:-64)
        path.lineWidth = 4
        NSColor.white.withAlphaComponent(0.22).setStroke()
        path.stroke()
        func stamp(_ txt: String, font: String, size: CGFloat, x: CGFloat, y: CGFloat, fill: Int) {
            let attr: [NSAttributedString.Key:Any] = [.font: NSFont(name:font,size:size) ?? NSFont.systemFont(ofSize:size,weight:.bold), .foregroundColor: color(fill)]
            (txt as NSString).draw(at: NSPoint(x:x,y:y), withAttributes: attr)
        }
        stamp("T",font: "Baskerville-SemiBoldItalic", size: 700, x: 247,y: 96,fill: 0xFCF9EB)
        stamp("x",font: "Baskerville-SemiBoldItalic", size: 322,x: 557,y: 161,fill: 0xFED384)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using:.png, properties:[:])!.write(to:destination.appendingPathComponent(name))
    }
}
