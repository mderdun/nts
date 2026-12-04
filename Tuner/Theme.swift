import AppKit
import SwiftUI

/// Flat, Braun-leaning palette: white objects on a pale grey ground,
/// near-black ink, greys for everything secondary and a single Braun red.
/// In dark mode the objects are charcoal on a near-black ground, a step
/// lighter than it the way the white is lighter than the grey, and the ink
/// goes pale. Every colour follows the system's appearance.
enum Theme {
    static let ink = adaptive(light: 0x1D1D1D, dark: 0xEDEDED)
    static let paper = adaptive(light: 0xFFFFFF, dark: 0x262626)
    static let ground = adaptive(light: 0xEEEEEE, dark: 0x181818)
    static let line = adaptive(light: 0xDDDDDD, dark: 0x3A3A3A)
    static let faint = adaptive(light: 0xC8C8C8, dark: 0x4C4C4C)
    /// Grey text on white: #737373 is 4.7:1, the lightest grey that reads at
    /// 11pt. With Increase Contrast on it goes to #6B6B6B, 5.3:1. The dark
    /// grey is 4.6:1 on charcoal already.
    static let muted = adaptive(light: 0x737373, dark: 0x8E8E8E, lightIncreased: 0x6B6B6B, darkIncreased: 0xB0B0B0)
    /// Grey text on the grey ground rather than on white, where #737373 is
    /// only 4.1:1. #6B6B6B is 4.6:1 on the ground.
    static let mutedOnGround = adaptive(light: 0x6B6B6B, dark: 0x8E8E8E, darkIncreased: 0xB0B0B0)
    /// Grey text on a row under the pointer or held down, which sits on
    /// hover or pressed instead of white. #6B6B6B is 4.9:1 on hover and
    /// 4.6:1 on pressed; in dark, #9E9E9E is 5.1:1 and 4.5:1.
    static let mutedActive = adaptive(light: 0x6B6B6B, dark: 0x9E9E9E, darkIncreased: 0xB0B0B0)
    static let hover = adaptive(light: 0xF6F6F6, dark: 0x2E2E2E)
    /// A step past hover, for a row held down.
    static let pressed = adaptive(light: 0xEDEDED, dark: 0x363636)
    /// The one colour, sampled from a button on Dieter Rams's T 1000: the
    /// NTS 1 badge, the small playing dots and AirPlay while it's on. The
    /// same in both appearances.
    static let red = Color(hex: 0xE0330C)
    /// The numeral on the red key, white on red in both appearances.
    static let onRed = Color.white

    private static func adaptive(light: UInt32, dark: UInt32, lightIncreased: UInt32? = nil, darkIncreased: UInt32? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .darkAqua?: NSColor(hex: dark)
            case .accessibilityHighContrastDarkAqua?: NSColor(hex: darkIncreased ?? dark)
            case .accessibilityHighContrastAqua?: NSColor(hex: lightIncreased ?? light)
            default: NSColor(hex: light)
            }
        })
    }

    /// A list row at rest, under the pointer, or held down.
    enum RowState: CaseIterable {
        case resting, hovered, pressed
    }

    /// What a row sits on in each state. At rest it's the card.
    static func rowBackground(_ state: RowState) -> Color {
        switch state {
        case .resting: paper
        case .hovered: hover
        case .pressed: pressed
        }
    }

    /// Grey text in a row, for each state.
    static func rowMuted(_ state: RowState) -> Color {
        state == .resting ? muted : mutedActive
    }

    static let panelWidth: CGFloat = 280
    static let gutter: CGFloat = 12
    static let cardRadius: CGFloat = 12

    /// Settle: items land fast and ease the last few pixels. As long as the
    /// bead's detent travel, so the readout lands with it.
    static let settle = Animation.timingCurve(0, 0.5, 0.2, 1, duration: 0.26)
    /// Detent-to-detent travel for the tuning bead, when you drag or click.
    static let detent = Animation.snappy(duration: 0.26, extraBounce: 0)
    /// Things arriving under the pointer: ease-out-quint, no overshoot.
    static let arrive = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.22)
    /// Things leaving: quicker and quieter than they arrived.
    static let leave = Animation.easeOut(duration: 0.12)
    /// A key going down, and coming back up without a wobble.
    static let keyDown = Animation.easeOut(duration: 0.08)
    static let keyUp = Animation.spring(duration: 0.2, bounce: 0)
    /// The one-time sweep round the dial: eases in, travels, eases to a stop.
    static let sweep = Animation.timingCurve(0.77, 0, 0.18, 1, duration: 1.2)
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension EnvironmentValues {
    /// Set by a row's button style, so the grey text inside it can follow
    /// the background it sits on.
    @Entry var rowState: Theme.RowState = .resting
}

/// Grey text inside a row, legible on whatever the row is showing.
private struct RowMutedText: ViewModifier {
    @Environment(\.rowState) private var state

    func body(content: Content) -> some View {
        content.foregroundStyle(Theme.rowMuted(state))
    }
}

extension View {
    func rowMutedText() -> some View {
        modifier(RowMutedText())
    }
}
