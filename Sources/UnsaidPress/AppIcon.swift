import AppKit

/// The app icon in every design and look.
///
/// macOS draws the first design by itself from Support/AppIcon.icon. These are for when somebody picks something else.
public enum AppIcon {
    public enum Design: String, CaseIterable, Sendable {
        /// The U of Unsaid with one line taken out. What's left smiles.
        case smile
        /// Something said, with the words covered.
        case message
        /// A line on a page, halfway between found and gone.
        case line

        /// Shapes from back to front, on a grid of 1024.
        var shapes: [String] {
            switch self {
            // The same as in Support/AppIcon.icon.
            case .smile: ["M226 204H394V416H226ZM630 204H798V416H630ZM226 488H394V524A118 118 0 0 0 630 524V488H798V524A286 294 0 0 1 226 524Z"]
            case .message: ["M252 184H772A120 120 0 0 1 892 304V600A120 120 0 0 1 772 720H512L304 880V720H252A120 120 0 0 1 132 600V304A120 120 0 0 1 252 184Z", "M232 292H792V436H232Z", "M232 484H568V612H232Z"]
            case .line: ["M176 196H848V276H176ZM176 748H624V828H176Z", "M176 376H640L560 648H176Z", "M640 376H848V648H560Z"]
            }
        }
    }

    public enum Look: String, CaseIterable, Sendable {
        case light, dark, clear, tinted

        /// What macOS calls its setting for every icon, such as RegularAutomatic or ClearDark. Without one, icons are light.
        public init(theme: String?, isDark: Bool) {
            let theme = theme ?? ""
            self = if theme.hasPrefix("Clear") { .clear } else if theme.hasPrefix("Tinted") { .tinted } else if theme.hasSuffix("Dark") || theme.hasSuffix("Automatic") && isDark { .dark } else { .light }
        }
    }

    static let yellow = NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1), ink = NSColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1)

    /// The plate, and what has to stand out from it.
    static func colors(_ design: Design, _ look: Look, tint: NSColor, isDark: Bool) -> (plate: NSColor, front: NSColor) {
        switch look {
        case .light: (design == .line ? .white : yellow, ink)
        case .dark: (ink, design == .line ? .white : yellow)
        // See-through, so it has to work on whatever the Dock lies on.
        case .clear: isDark ? (NSColor(white: 0.1, alpha: 0.45), .white) : (NSColor(white: 1, alpha: 0.6), ink)
        // Some accent colours are too dark for a dark plate as they are.
        case .tinted: (ink, tint.usingColorSpace(.sRGB)?.blended(withFraction: 0.3, of: .white) ?? .white)
        }
    }

    public static func image(_ design: Design, _ look: Look, tint: NSColor = .controlAccentColor, isDark: Bool = false) -> NSImage {
        let (plate, front) = colors(design, look, tint: tint, isDark: isDark)
        let fills: [NSColor] = switch design {
        case .smile: [front]
        case .message: [front, plate.withAlphaComponent(1), plate.withAlphaComponent(0.5)]
        case .line: [front.withAlphaComponent(0.25), front, look == .light || look == .dark ? yellow : front.withAlphaComponent(0.55)]
        }
        let shapes = zip(design.shapes, fills).compactMap { path, color in
            NSImage(data: Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><path d="\#(path)"/></svg>"#.utf8)).map { ($0, color) }
        }
        // Apple's grid is 1024 wide, and the plate takes 824 of it.
        return NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
            let frame = NSRect(x: 100, y: 100, width: 824, height: 824)
            NSGraphicsContext.saveGraphicsState()
            if look != .clear, let context = NSGraphicsContext.current?.cgContext {
                // Shadows are measured in pixels, whatever size the icon is drawn at.
                let unit = abs(context.userSpaceToDeviceSpaceTransform.d)
                context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit, color: CGColor(gray: 0, alpha: 0.3))
            }
            plate.setFill()
            NSBezierPath(roundedRect: frame, xRadius: 186, yRadius: 186).fill()
            NSGraphicsContext.restoreGraphicsState()
            if look != .light {
                NSColor(white: 1, alpha: 0.22).setStroke()
                let edge = NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 3), xRadius: 183, yRadius: 183)
                edge.lineWidth = 6
                edge.stroke()
            }
            for (shape, color) in shapes {
                NSImage(size: frame.size, flipped: false) { all in
                    shape.draw(in: all)
                    color.set()
                    all.fill(using: .sourceIn)
                    return true
                }.draw(in: frame)
            }
            return true
        }
    }
}
