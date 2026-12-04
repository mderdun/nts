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
        nil
    }
}

/// Turns a two-finger trackpad gesture into at most one swipe, left or
/// right, so a sideways swipe can flip between NTS 1 and NTS 2 without a
/// vertical scroll of the list setting it off.
struct SwipeTracker {
    /// Which way the fingers moved.
    enum Direction: Equatable { case left, right }
    enum Phase { case began, changed, ended }

    mutating func track(_ phase: Phase, dx: CGFloat, dy: CGFloat) -> Direction? {
        nil
    }
}
