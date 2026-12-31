import AppKit
import Testing
@testable import UnsaidPress

@Suite struct AppIconTests {
    private func brightness(_ color: NSColor, on back: NSColor) -> Double {
        let color = color.usingColorSpace(.sRGB)!, back = back.usingColorSpace(.sRGB)!
        func part(_ path: KeyPath<NSColor, CGFloat>) -> Double {
            let value = color[keyPath: path] * color.alphaComponent + back[keyPath: path] * (1 - color.alphaComponent)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * part(\.redComponent) + 0.7152 * part(\.greenComponent) + 0.0722 * part(\.blueComponent)
    }

    /// The first icon came out black on black in the dark look.
    @Test(arguments: AppIcon.Look.allCases, [false, true]) func theLetterStandsOut(look: AppIcon.Look, isDark: Bool) {
        let tints: [NSColor] = [.systemBlue, .systemPurple, .systemPink, .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemGray]
        // A clear icon lies on whatever the Dock shows, from mid grey to the end of the scale.
        let backs = look == .clear ? (isDark ? [0, 0.25, 0.5] : [0.5, 0.75, 1]) : [0.5]
        for tint in tints {
            for back in backs.map({ NSColor(srgbRed: $0, green: $0, blue: $0, alpha: 1) }) {
                let (plate, letter) = AppIcon.colors(look, tint: tint, isDark: isDark)
                let both = [brightness(plate, on: back), brightness(letter, on: back)].sorted()
                #expect((both[1] + 0.05) / (both[0] + 0.05) >= 4.5, "\(look) \(tint)")
            }
        }
    }
}
