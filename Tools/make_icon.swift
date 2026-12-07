// Draws the app icon (1024x1024 PNG) in the macOS icon style.
// Usage: swift Tools/make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824x824 rounded square centered, with a soft shadow.
let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)

ctx.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.white.setFill()
path.fill()
ctx.restoreGState()

ctx.saveGState()
path.addClip()
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.36, green: 0.42, blue: 1.00, alpha: 1),   // indigo
    NSColor(calibratedRed: 0.62, green: 0.32, blue: 0.98, alpha: 1),   // violet
    NSColor(calibratedRed: 0.98, green: 0.38, blue: 0.62, alpha: 1),   // pink
])!
gradient.draw(in: rect, angle: -60)
// Soft light from the top.
let gloss = NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
gloss.draw(in: CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
ctx.restoreGState()

// The symbol: same as the menu bar icon.
let config = NSImage.SymbolConfiguration(pointSize: 460, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let sym = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let s = sym.size
    let r = CGRect(x: (size - s.width) / 2, y: (size - s.height) / 2 - 6, width: s.width, height: s.height)
    ctx.saveGState()
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.25)
    sh.shadowBlurRadius = 18
    sh.shadowOffset = NSSize(width: 0, height: -8)
    sh.set()
    sym.draw(in: r)
    ctx.restoreGState()
}
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
