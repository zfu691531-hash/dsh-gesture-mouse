import AppKit
import CoreGraphics

final class SyntheticMouse {
    private(set) var dragging = false

    var authorized: Bool {
        CGPreflightPostEventAccess()
    }

    func requestAccess() {
        _ = CGRequestPostEventAccess()
    }

    func move(dx: Double, dy: Double) {
        guard authorized, let current = CGEvent(source: nil)?.location else { return }
        let target = CGPoint(x: current.x + dx, y: current.y + dy)
        postMouse(type: dragging ? .leftMouseDragged : .mouseMoved, at: target, button: .left)
    }

    func click(clickState: Int = 1) {
        guard authorized, let current = CGEvent(source: nil)?.location else { return }
        postMouse(type: .leftMouseDown, at: current, button: .left, clickCount: max(1, clickState))
        postMouse(type: .leftMouseUp, at: current, button: .left, clickCount: max(1, clickState))
    }

    func beginDrag() {
        guard authorized, !dragging, let current = CGEvent(source: nil)?.location else { return }
        dragging = true
        postMouse(type: .leftMouseDown, at: current, button: .left)
    }

    func endDrag() {
        guard dragging, let current = CGEvent(source: nil)?.location else { return }
        postMouse(type: .leftMouseUp, at: current, button: .left)
        dragging = false
    }

    func scroll(dx: Double, dy: Double) {
        guard authorized,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func postMouse(type: CGEventType, at point: CGPoint, button: CGMouseButton, clickCount: Int = 1) {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        event.post(tap: .cghidEventTap)
    }
}
