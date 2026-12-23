import AppKit
import PDFKit

func label(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, color: NSColor = ink) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize:size,weight:weight)
    field.textColor = color
    field.lineBreakMode = .byTruncatingTail
    field.maximumNumberOfLines = 1
    return field
}
func space(_ width: CGFloat = 0) -> NSView {
    let v = NSView()
    if width > 0 { v.widthAnchor.constraint(equalToConstant:width).isActive = true }
    else { v.widthAnchor.constraint(greaterThanOrEqualToConstant:0).isActive = true }
    return v
}
class Surface: NSView {
    var fill: NSColor
    init(_ color: NSColor) { fill = color; super.init(frame:.zero) }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) { fill.setFill(); dirtyRect.intersection(bounds).fill() }
}
func rule() -> NSView {
    let v = Surface(thin)
    v.widthAnchor.constraint(equalToConstant:1).isActive = true
    v.heightAnchor.constraint(equalToConstant:18).isActive = true
    return v
}
func bar(_ items:[NSView], height:CGFloat, gap:CGFloat, pad:CGFloat, color:NSColor, bottom:Bool = true) -> NSView {
    let v = Surface(color)
    let stack = NSStackView(views:items)
    stack.spacing = gap
    stack.alignment = .centerY
    stack.orientation = .horizontal
    stack.distribution = .fill
    stack.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(stack)
    let border = Surface(thin)
    border.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(border)
    NSLayoutConstraint.activate([
        v.heightAnchor.constraint(equalToConstant:height),
        stack.leadingAnchor.constraint(equalTo:v.leadingAnchor,constant:pad),
        stack.trailingAnchor.constraint(equalTo:v.trailingAnchor,constant:-pad),
        stack.centerYAnchor.constraint(equalTo:v.centerYAnchor),
        border.leadingAnchor.constraint(equalTo:v.leadingAnchor),border.trailingAnchor.constraint(equalTo:v.trailingAnchor),
        border.heightAnchor.constraint(equalToConstant:1),
        bottom ? border.bottomAnchor.constraint(equalTo:v.bottomAnchor) : border.topAnchor.constraint(equalTo:v.topAnchor)
    ])
    return v
}
func vertical(_ parent:NSView, _ items:[NSView]) {
    var start = parent.topAnchor
    for v in items {
        v.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(v)
        NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo:start), v.leadingAnchor.constraint(equalTo:parent.leadingAnchor),
                                      v.trailingAnchor.constraint(equalTo:parent.trailingAnchor)])
        start = v.bottomAnchor
    }
    start.constraint(equalTo:parent.bottomAnchor).isActive = true
}
final class Tool: NSButton {
    var primary = false
    var hovered = false
    var tracker: NSTrackingArea?
    var symbol: String
    var handler: (Tool) -> Void
    var small: Bool
    var text: String { didSet { needsDisplay = true } }
    init(_ name:String, _ symbol:String, _ tip:String, small:Bool = false, primary:Bool = false, width:CGFloat? = nil, _ handler:@escaping (Tool)->Void) {
        self.text = name
        self.symbol = symbol
        self.handler = handler
        self.small = small
        self.primary = primary
        super.init(frame:.zero)
        isBordered = false
        self.title = ""
        self.toolTip = tip
        setAccessibilityLabel(name.isEmpty ? tip : name)
        self.target = self
        self.action = #selector(pressed)
        focusRingType = .none
        let size = (text as NSString).size(withAttributes:[.font:btnFont]).width
        let w = width ?? (name.isEmpty ? (small ? 27 : 34) : ceil(size) + (small ? 36 : 43))
        widthAnchor.constraint(equalToConstant:w).isActive = true
        heightAnchor.constraint(equalToConstant: small ? 26 : 34).isActive = true
    }
    var btnFont: NSFont { .systemFont(ofSize:small ? 12 : 13,weight:primary ? .semibold : .medium) }
    required init?(coder:NSCoder) { fatalError() }
    @objc func pressed() { handler(self) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracker { removeTrackingArea(t) }
        let t = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(t)
        tracker = t
    }
    override func mouseEntered(with event:NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect:NSRect) {
        let bg = NSBezierPath(roundedRect:bounds,xRadius:small ? 6 : 8,yRadius:small ? 6 : 8)
        if primary {
            (hovered ? shade(0x065A55,0x188779) : accent).withAlphaComponent(isEnabled ? 1:0.65).setFill()
            bg.fill()
        } else if hovered && isEnabled {
            pine.withAlphaComponent(0.09).setFill()
            bg.fill()
        }
        if isHighlighted { NSColor.black.withAlphaComponent(0.08).setFill(); bg.fill() }
        let fg = (primary ? NSColor.white : (hovered ? pine : (small ? muted:ink))).withAlphaComponent(isEnabled ? 1:0.4)
        let a: [NSAttributedString.Key:Any] = [.font:btnFont,.foregroundColor:fg]
        let s = text as NSString
        let size = s.size(withAttributes:a)
        let config = NSImage.SymbolConfiguration(pointSize:small ? 13 : 15,weight:.medium).applying(.init(paletteColors:[fg]))
        let img = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(config)
        let gap:CGFloat = text.isEmpty ? 0 : 5
        let iw = img?.size.width ?? 0
        let x = (bounds.width-size.width-iw-gap)/2
        if let i = img { i.draw(in:NSRect(x:x,y:(bounds.height-i.size.height)/2,width:iw,height:i.size.height),
                                  from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil) }
        s.draw(at:NSPoint(x:x+iw+gap,y:(bounds.height-size.height)/2),withAttributes:a)
    }
}
final class Divider: NSSplitView {
    override var dividerThickness: CGFloat { 1 }
    override var dividerColor: NSColor { thin }
}
class MainWindow: NSWindow {
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 36 && event.modifierFlags.contains(.command) {
            (NSApp.delegate as? Desk)?.compile()
        } else { super.keyDown(with:event) }
    }
}
final class OptionMenu: NSObject {
    private let action: () -> Void
    init(_ handler: @escaping () -> Void) { action = handler }
    @objc func run() { action() }
}
@discardableResult func menuItem(_ menu:NSMenu, _ name:String, _ key:String = "",
                         flags:NSEvent.ModifierFlags = .command, _ handle:@escaping ()->Void) -> NSMenuItem {
    let callback = OptionMenu(handle)
    let item = menu.addItem(withTitle:name,action:#selector(OptionMenu.run),keyEquivalent:key)
    item.keyEquivalentModifierMask = flags
    item.target = callback
    item.representedObject = callback
    return item
}
func showMenu(_ menu:NSMenu,_ v:NSView) {
    menu.popUp(positioning:nil,at:NSPoint(x:0,y:v.bounds.maxY+4),in:v)
}
