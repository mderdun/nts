import CoreGraphics

/// How a cut-off title scrolls while the pointer rests on it: far enough to
/// show its end, at a steady reading speed.
enum Marquee {
    /// Points per second: slow enough to read while it moves.
    static let speed: CGFloat = 30

    struct Plan: Equatable {
        /// How far the text moves left to show its end.
        let distance: CGFloat
        let duration: Double
    }

    /// Nil when the text fits, or near enough that scrolling would only jiggle.
    static func plan(textWidth: CGFloat, available: CGFloat) -> Plan? {
        let distance = textWidth - available
        guard available > 0, distance >= 1 else { return nil }
        return Plan(distance: distance, duration: Double(distance / speed))
    }
}

/// Turns a two-finger trackpad gesture into at most one swipe, left or
/// right, so a sideways swipe can flip between NTS 1 and NTS 2 without a
/// vertical scroll of the list setting it off.
struct SwipeTracker {
    /// Which way the fingers moved.
    enum Direction: Equatable { case left, right }
    enum Phase { case began, changed, ended }

    /// How far the fingers have to travel sideways.
    static let threshold: CGFloat = 40
    /// Vertical travel that marks the gesture as a scroll, if it comes first.
    static let verticalLock: CGFloat = 10

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    /// Fired already, or locked to vertical: ignore the rest of the gesture.
    private var done = false

    mutating func track(_ phase: Phase, dx: CGFloat, dy: CGFloat) -> Direction? {
        switch phase {
        case .began:
            x = 0; y = 0; done = false
            return nil
        case .ended:
            done = true
            return nil
        case .changed:
            guard !done else { return nil }
            x += dx; y += dy
            if abs(y) >= Self.verticalLock, abs(y) > abs(x) {
                done = true
                return nil
            }
            guard abs(x) >= Self.threshold, abs(x) >= 2 * abs(y) else { return nil }
            done = true
            return x < 0 ? .left : .right
        }
    }
}
