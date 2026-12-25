// Draws a busy, colourful picture at the given path and makes it the desktop.
import AppKit

_ = NSApplication.shared
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 1024, height: 768)
let image = NSImage(size: size, flipped: false) { rect in
    NSGradient(colors: [.systemTeal, .systemIndigo, .systemPink, .systemOrange])!.draw(in: rect, angle: -35)
    for i in 0..<14 {
        (i % 2 == 0 ? NSColor.white : .black).withAlphaComponent(0.5).setFill()
        NSBezierPath(ovalIn: NSRect(x: i * 76, y: 560 + (i % 3) * 60, width: 70, height: 70)).fill()
    }
    return true
}
try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
try NSWorkspace.shared.setDesktopImageURL(url, for: NSScreen.main!, options: [:])
