import AppKit

/// The app icon: the U of Unsaid with one line taken out. What's left smiles.
///
/// macOS draws the real one from Support/AppIcon.icon. These are for a look somebody picks in the app, which macOS can't do for one app.
public enum AppIcon {
    public enum Look: String, CaseIterable, Sendable { case light, dark, clear, tinted }

    static let yellow = NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1), ink = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1)

    /// The plate behind the letter, and the letter.
    static func colors(_ look: Look, tint: NSColor, isDark: Bool) -> (plate: NSColor, letter: NSColor) {
        switch look {
        case .light: (yellow, ink)
        case .dark: (ink, yellow)
        // See-through, so the letter has to stand out from whatever the Dock lies on.
        case .clear: isDark ? (NSColor(white: 0.1, alpha: 0.45), .white) : (NSColor(white: 1, alpha: 0.6), ink)
        // Some accent colours are too dark for a dark plate as they are.
        case .tinted: (ink, tint.usingColorSpace(.sRGB)?.blended(withFraction: 0.3, of: .white) ?? .white)
        }
    }

    public static func image(_ look: Look, letter: NSImage, tint: NSColor = .controlAccentColor, isDark: Bool = false) -> NSImage {
        let colors = colors(look, tint: tint, isDark: isDark)
        // Apple's grid is 1024 wide, and the plate takes 824 of it.
        return NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
            let frame = NSRect(x: 100, y: 100, width: 824, height: 824), plate = NSBezierPath(roundedRect: frame, xRadius: 186, yRadius: 186)
            NSGraphicsContext.saveGraphicsState()
            if look != .clear, let context = NSGraphicsContext.current?.cgContext {
                // Shadows are measured in pixels, whatever size the icon is drawn at.
                let unit = abs(context.userSpaceToDeviceSpaceTransform.d)
                context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit, color: CGColor(gray: 0, alpha: 0.3))
            }
            colors.plate.setFill()
            plate.fill()
            NSGraphicsContext.restoreGraphicsState()
            if look != .light {
                NSColor(white: 1, alpha: 0.22).setStroke()
                let edge = NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 3), xRadius: 183, yRadius: 183)
                edge.lineWidth = 6
                edge.stroke()
            }
            NSImage(size: frame.size, flipped: false) { all in
                letter.draw(in: all)
                colors.letter.set()
                all.fill(using: .sourceIn)
                return true
            }.draw(in: frame)
            return true
        }
    }
}
