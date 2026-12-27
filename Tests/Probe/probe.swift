import AppKit
import SwiftUI

class Panel: NSPanel {
    override var canBecomeKey: Bool { false }
}
final class ActivePanel: Panel {
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
}
let ink = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : NSColor(white: 0.09, alpha: 1) })

struct Row: View {
    let name: String
    let glass: Glass
    var body: some View {
        HStack(spacing: 10) {
            Text("7:43").font(.system(size: 21, weight: .semibold)).foregroundStyle(ink)
            Text("7:43").font(.system(size: 21, weight: .semibold)).foregroundStyle(.primary)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(width: 330, height: 32)
        .glassEffect(glass, in: UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous))
    }
}
struct Stack: View {
    let name: String
    var body: some View {
        VStack(spacing: 12) {
            Row(name: name + " regular", glass: .regular)
            Row(name: name + " regular interactive", glass: .regular.interactive())
            Row(name: name + " clear", glass: .clear)
            Row(name: name + " clear black 35", glass: .clear.tint(.black.opacity(0.35)))
            Row(name: name + " regular black 35", glass: .regular.tint(.black.opacity(0.35)))
            Text(name + " big card").foregroundStyle(.primary).font(.title2).frame(width: 420, height: 130)
                .glassEffect(.regular, in: .rect(cornerRadius: 30))
            Text(name + " big clear").foregroundStyle(.primary).font(.title2).frame(width: 420, height: 130)
                .glassEffect(.clear, in: .rect(cornerRadius: 30))
        }
        .padding(20)
    }
}
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
var panels: [NSPanel] = []
for (i, type) in [false, true].enumerated() {
    let frame = NSRect(x: 20 + i * 500, y: 100, width: 480, height: 560), style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
    let p: NSPanel = type ? ActivePanel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        : Panel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
    p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.hidesOnDeactivate = false
    if i == 0 { p.contentView = NSHostingView(rootView: Stack(name: "plain")) }
    else { p.contentView = NSHostingView(rootView: Stack(name: "active").environment(\.appearsActive, true)) }
    p.orderFrontRegardless(); panels.append(p)
}
NSApp.run()
