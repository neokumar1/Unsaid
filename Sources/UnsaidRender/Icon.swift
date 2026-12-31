import AppKit
import UnsaidPress

/// The icon for places that can't show Apple's newer kind. It's the dark look, because macOS darkens the plate of an
/// old icon by itself but leaves the letter as it is, and black on black can't be read.
enum Icon {
    /// An icon set for iconutil.
    static func write(to folder: URL) throws {
        let letter = NSImage(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Support/AppIcon.icon/Assets/letter.svg").standardized)!
        let icon = AppIcon.image(.dark, letter: letter)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = size * scale
                let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
                icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
                try picture.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
