import AppKit
import SwiftUI

/// Two inks, each with one job. Yellow is what Unsaid found, ink is what's gone.
enum Theme {
    static let highlighter = Color(nsColor: highlighterInk)
    static let highlighterInk = NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1)
    /// The large piece on the start window. On white it's a little deeper, or it would look washed out, and on black a little calmer.
    static let cover = Color(nsColor: NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.98, green: 0.87, blue: 0.05, alpha: 1) : NSColor(srgbRed: 1, green: 0.86, blue: 0, alpha: 1) })
    /// Around a yellow mark, so it can be told apart without seeing the colour.
    static let edge = NSColor(srgbRed: 0.72, green: 0.6, blue: 0, alpha: 1)
    /// Black on light, white on dark, the same as on a dark screenshot.
    static let ink = Color(nsColor: NSColor(name: nil) { $0.isDark ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.05, alpha: 1) })
    static let paper = Color(nsColor: NSColor(name: nil) { $0.isDark ? NSColor(white: 0.085, alpha: 1) : .white })
    static let desk = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.9, alpha: 1) }

    /// Archivo, from Omnibus-Type, comes with the app. It has every weight and width in one file.
    static func archivo(_ size: Double, weight: Double = 800, width: Double = 100) -> Font { Font(nsArchivo(size, weight: weight, width: width)) }

    static func nsArchivo(_ size: Double, weight: Double = 800, width: Double = 100) -> NSFont {
        _ = registered
        let axes = [0x77676874: weight, 0x77647468: width] // wght, wdth
        let descriptor = NSFontDescriptor(fontAttributes: [.family: "Archivo", .variation: axes])
        guard let font = NSFont(descriptor: descriptor, size: size), font.familyName?.hasPrefix("Archivo") == true else { return .systemFont(ofSize: size, weight: .heavy) }
        return font
    }

    private static let registered: Bool = {
        // Tests run without the app around them.
        let file = Bundle.main.url(forResource: "Archivo", withExtension: "ttf") ?? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Resources/Archivo.ttf")
        return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    }()
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
