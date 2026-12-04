import AppKit
import SwiftUI
import Testing
@testable import Tuner

/// Grey text has to stay legible on every background a row can show, in
/// light and dark. The Increase Contrast appearances can't be checked here:
/// NSAppearance(named:) hands back plain Aqua or Dark Aqua for them. Their
/// greys are only ever darker (light) or lighter (dark) than these, on the
/// same backgrounds, so they pass if these do.
@MainActor
struct RowContrastTests {
    nonisolated static let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]

    @Test(arguments: appearances, Theme.RowState.allCases)
    func mutedTextPassesAA(appearance: NSAppearance.Name, state: Theme.RowState) {
        let text = resolve(Theme.rowMuted(state), in: appearance)
        let background = resolve(Theme.rowBackground(state), in: appearance)
        let ratio = contrast(text, background)
        #expect(ratio >= 4.5, "\(appearance.rawValue) \(state): \(ratio)")
    }

    // Worked examples, computed by hand from the WCAG formula, so the
    // helper is checked against known answers before it checks the theme.
    @Test func contrastHelperMatchesKnownRatios() {
        let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        #expect(abs(contrast(black, white) - 21) < 0.01)
        #expect(abs(contrast(NSColor(hex: 0x737373), white) - 4.74) < 0.01)
        #expect(abs(contrast(NSColor(hex: 0x8E8E8E), NSColor(hex: 0x363636)) - 3.69) < 0.01)
    }
}

/// A line must never end on "w/", "b2b" or "&": each is joined to the
/// next word with a no-break space, and "b2b" to the word before it too.
struct ConnectorTests {
    static let nbsp = "\u{00A0}"

    @Test(arguments: [
        // The dial broke this one as "Soup To Nuts w/" | "Maï-Linh".
        ("Soup To Nuts w/ Maï-Linh", "Soup To Nuts w/\(nbsp)Maï-Linh"),
        ("Up Ya Archives w/ Tim Reaper & Harmony", "Up Ya Archives w/\(nbsp)Tim Reaper &\(nbsp)Harmony"),
        ("Theo Parrish b2b Gilles Peterson", "Theo Parrish\(nbsp)b2b\(nbsp)Gilles Peterson"),
        ("Kode9 B2B Burial", "Kode9\(nbsp)B2B\(nbsp)Burial"),
        // Nothing to join to: left alone.
        ("Late Night w/", "Late Night w/"),
        ("& Friends", "&\(nbsp)Friends"),
        // Not a connector on its own.
        ("Rock w/o Roll", "Rock w/o Roll"),
        ("dj vodka", "dj vodka"),
        ("", ""),
    ])
    func joinsConnectors(input: String, expected: String) {
        #expect(input.keepingConnectorsTogether == expected)
    }
}

@MainActor
private func resolve(_ color: Color, in appearance: NSAppearance.Name) -> NSColor {
    var resolved = NSColor.black
    NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
        resolved = NSColor(color).usingColorSpace(.sRGB)!
    }
    return resolved
}

private func contrast(_ a: NSColor, _ b: NSColor) -> Double {
    func luminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB)!
        func channel(_ v: CGFloat) -> Double {
            let v = Double(v)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
    let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
    return (high + 0.05) / (low + 0.05)
}
