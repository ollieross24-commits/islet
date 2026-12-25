// Moves the pointer, and clicks if asked: mouse X Y [click]
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let point = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
func post(_ type: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(60_000)
}
post(.mouseMoved, CGPoint(x: point.x - 3, y: point.y + 2))
post(.mouseMoved, point)
if a.count > 3 { post(.leftMouseDown, point); post(.leftMouseUp, point) }
