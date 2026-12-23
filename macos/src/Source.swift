import AppKit
import UniformTypeIdentifiers

func shade(_ light: Int, _ dark: Int) -> NSColor {
    NSColor(name: nil) { ap in
        let x = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(srgbRed: CGFloat(x>>16)/255, green: CGFloat((x>>8)&255)/255, blue: CGFloat(x&255)/255, alpha: 1)
    }
}
let paper = shade(0xFFFFFF,0x202329)
let ink = shade(0x23333D,0xECF0F3)
let muted = shade(0x65717D,0xAEBBC4)
let pine = shade(0x096D65,0x66D8C1)
let thin = shade(0xDCE1E5,0x3D454D)
let tint = shade(0xF7F9FA,0x272B31)
let stageColor = shade(0xE6EAEE,0x171B20)
let accent = shade(0x096A62,0x11796F)
let formats: [UTType] = [.png,.jpeg,.pdf]
let marked: [(NSRegularExpression,NSColor)] = [
    (#"\\[a-zA-Z@]+\*?|\\[^\s]"#, shade(0x075F9A,0x79BFFF)),
    (#"[\{\}\[\]&]"#,shade(0x895CA5,0xCAA4E4)),
    (#"(?<=\\(?:begin|end)\{)[^{}%\n]+"#,pine),
    (#"(?<!\\)\$[^$\n]*\$|\\\(.*?\\\)"#, shade(0xA0451D,0xFFB58F)),
    (#"(?<!\\)%.*"#,shade(0x638176,0x8CAE9E))
].map { (try! NSRegularExpression(pattern:$0.0),$0.1) }

final class SourceView: NSTextView {
    var importImage: ((URL?, Data?) -> Void)?
    var starts = [0]
    var fontSize: CGFloat = 14
    var tintWork: DispatchWorkItem?
    var codeFont: NSFont { NSFont(name:"Menlo",size:fontSize) ?? .monospacedSystemFont(ofSize:fontSize,weight:.regular) }
    override var textContainerOrigin: NSPoint {
        var p = super.textContainerOrigin
        p.x = 49
        return p
    }
    func prepare() {
        isRichText = false
        isEditable = true
        isSelectable = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        allowsUndo = true
        isHorizontallyResizable = false
        isVerticallyResizable = true
        minSize = NSSize(width: 0,height: 0)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: 31, height: 15)
        textContainer?.widthTracksTextView = true
        textContainer?.containerSize = NSSize(width: bounds.width-62, height: CGFloat.greatestFiniteMagnitude)
        backgroundColor = paper
        insertionPointColor = pine
        usesFontPanel = false
        registerForDraggedTypes([.fileURL])
        style()
    }
    func style() {
        font = codeFont
        textColor = ink
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        p.tabStops = []
        p.defaultTabInterval = 2 * (" " as NSString).size(withAttributes:[.font:codeFont]).width
        defaultParagraphStyle = p
        let attrs: [NSAttributedString.Key:Any] = [.foregroundColor:ink, .font:codeFont, .paragraphStyle:p]
        textStorage?.setAttributes(attrs, range:NSMakeRange(0,(string as NSString).length))
        typingAttributes = attrs
        indexLines()
        colorize()
    }
    func indexLines() {
        starts = [0]
        for (i,c) in string.utf16.enumerated() where c == 10 { starts.append(i+1) }
        needsDisplay = true
    }
    func lineFor(_ pos: Int) -> Int {
        var a = 0, b = starts.count
        while a < b { let mid = (a+b)/2; if starts[mid] <= pos { a=mid+1 } else { b=mid } }
        return max(0,a-1)
    }
    override func didChangeText() {
        indexLines()
        super.didChangeText()
        tintWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.colorize() }
        tintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now()+0.09, execute:work)
    }
    func colorize() {
        guard !hasMarkedText(), let lm = layoutManager else { return }
        let raw = string
        let full = NSRange(location:0,length:(raw as NSString).length)
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange:full)
        for (re,color) in marked {
            re.enumerateMatches(in:raw,range:full) { hit,_,_ in
                if let hit = hit { lm.addTemporaryAttribute(.foregroundColor,value:color,forCharacterRange:hit.range) }
            }
        }
        needsDisplay = true
    }
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let lm = layoutManager, let tc = textContainer else { return }
        let origin = textContainerOrigin
        let range = lm.glyphRange(forBoundingRect: rect.offsetBy(dx:-origin.x,dy:-origin.y), in: tc)
        let active = lineFor(selectedRange().location)
        let currentFont = NSFont.monospacedDigitSystemFont(ofSize:max(fontSize-2.5,10),weight:.regular)
        func number(_ n: Int, _ y: CGFloat) {
            let s = "\(n+1)" as NSString
            let attrs: [NSAttributedString.Key:Any] = [.font: currentFont, .foregroundColor: n == active ? pine : shade(0x8E9AA3,0x7F8B95)]
            s.draw(at: NSPoint(x:37-s.size(withAttributes:attrs).width,y:y+origin.y+1.5),withAttributes:attrs)
        }
        lm.enumerateLineFragments(forGlyphRange:range) { box,_,_,r,_ in
            let pos = lm.characterIndexForGlyph(at:r.location)
            let n = self.lineFor(pos)
            if self.starts[n] == pos { number(n,box.minY) }
        }
        if lm.extraLineFragmentTextContainer != nil { number(starts.count-1,lm.extraLineFragmentRect.minY) }
    }
    func select(_ r: NSRange) {
        window?.makeFirstResponder(self)
        setSelectedRange(r)
        scrollRangeToVisible(r)
    }
    func replace(_ r: NSRange, _ new: String, select part: String? = nil) {
        window?.makeFirstResponder(self)
        setSelectedRange(r)
        breakUndoCoalescing()
        insertText(new, replacementRange:r)
        breakUndoCoalescing()
        if let text = part, !text.isEmpty {
            let inner = (new as NSString).range(of:text, options:.backwards)
            if inner.location != NSNotFound {
                select(NSRange(location:r.location+inner.location,length:inner.length))
                return
            }
        }
        scrollRangeToVisible(selectedRange())
    }
    override func insertTab(_ sender: Any?) { insertText("  ", replacementRange: selectedRange()) }
    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        let line = ns.substring(with: NSRange(location:starts[lineFor(loc)], length:loc-starts[lineFor(loc)]))
        let leading = line.prefix { $0 == " " || $0 == "\t" }
        insertText("\n" + leading, replacementRange: selectedRange())
    }
    private func imageFile(_ p: NSPasteboard) -> URL? {
        guard let u = (p.readObjects(forClasses:[NSURL.self], options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first,
              let type = UTType(filenameExtension:u.pathExtension),formats.contains(where:{type.conforms(to:$0)}) else { return nil }
        return u
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        if imageFile(sender.draggingPasteboard) != nil { return .copy }
        return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender:NSDraggingInfo) -> NSDragOperation {
        if imageFile(sender.draggingPasteboard) != nil { return .copy }
        return super.draggingUpdated(sender)
    }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        if let u = imageFile(sender.draggingPasteboard) {
            let point = convert(sender.draggingLocation,from:nil)
            setSelectedRange(NSRange(location:characterIndexForInsertion(at:point),length:0))
            importImage?(u,nil)
            return true
        }
        return super.performDragOperation(sender)
    }
    override func paste(_ sender: Any?) {
        let p = NSPasteboard.general
        if let u = imageFile(p) { importImage?(u,nil); return }
        if p.string(forType:.string) == nil {
            if let data = p.data(forType:.png) { importImage?(nil,data); return }
            if let tiff = p.data(forType:.tiff), let rep = NSBitmapImageRep(data:tiff),
                let bytes = rep.representation(using:.png, properties:[:]) { importImage?(nil,bytes); return }
        }
        super.paste(sender)
    }
}
