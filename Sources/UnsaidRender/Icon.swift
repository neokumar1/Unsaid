import AppKit

/// The app icon: the first letter of the name, and ink over the rest of it, on highlighter yellow.
enum Icon {
    /// An icon set for iconutil.
    static func write(to folder: URL) throws {
        CTFontManagerRegisterFontsForURL(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Unsaid/Resources/Archivo.ttf").standardized as CFURL, .process, nil)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let image = draw(size * scale)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }

    static func draw(_ size: Int) -> CGImage {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Drawn on Apple's 1024 grid, where the plate takes 824.
        let unit = Double(size) / 1024
        context.scaleBy(x: unit, y: unit)
        let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 24 * unit, color: CGColor(gray: 0, alpha: 0.3))
        context.addPath(plate)
        context.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1))
        context.fillPath()
        context.restoreGState()
        context.addPath(plate)
        context.clip()

        let ink = CGColor(gray: 0.05, alpha: 1)
        let descriptor = NSFontDescriptor(fontAttributes: [.family: "Archivo", .variation: [0x77676874: 800, 0x77647468: 100]])
        let letter = CTLineCreateWithAttributedString(NSAttributedString(string: "U", attributes: [.font: NSFont(descriptor: descriptor, size: 560)!, .init(kCTForegroundColorAttributeName as String): ink]))
        let bounds = CTLineGetBoundsWithOptions(letter, .useGlyphPathBounds)
        let left = 188.0, bottom = 512 - bounds.height / 2
        context.textPosition = CGPoint(x: left - bounds.minX, y: bottom - bounds.minY)
        CTLineDraw(letter, context)
        // The bar is as high as the letter and runs off the edge, because the word goes on.
        context.setFillColor(ink)
        context.fill(CGRect(x: left + bounds.width + 44, y: bottom, width: 900, height: bounds.height))
        return context.makeImage()!
    }
}
