import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UnsaidCore

/// Writes a clean copy: new pictures of the pages, and nothing else from the original.
public enum Export {
    public enum Problem: Error { case failed }

    public enum Format: Sendable { case pdf, png, jpeg }

    /// Tells how many pages are done.
    public typealias Progress = @Sendable (Int) -> Void

    public static func copy(of source: Source, _ markup: Markup, as format: Format, progress: Progress = { _ in }) async throws -> Data {
        guard format == .pdf else {
            // A picture has room for one page. Leaving out the others without a word is the one thing this must never do.
            guard source.sizes.count == 1 else { throw Problem.failed }
            let image = try await page(0, of: source, markup)
            progress(1)
            return try encoded(image, as: format)
        }
        let data = NSMutableData()
        var first = CGRect(origin: .zero, size: source.sizes[0])
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &first, nil) else { throw Problem.failed }
        for (index, size) in source.sizes.enumerated() {
            try Task.checkCancellation()
            let image = try await page(index, of: source, markup)
            // Read from the covered page, so it can only say what's still there.
            let words = try await Eyes.read(image)
            let packed = try encoded(image, as: .jpeg)
            guard let provider = CGDataProvider(data: packed as CFData), let picture = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw Problem.failed }
            // Points for a PDF. A scanned picture counts in pixels, and gets as many of them to the inch as reading gives it back.
            let scale = source.isPDF ? 1 : 72 / Source.dotsPerInch, paper = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
            context.beginPDFPage([kCGPDFContextMediaBox: withUnsafeBytes(of: paper) { Data($0) }] as CFDictionary)
            context.draw(picture, in: paper)
            let covered = markup.hidden.filter { $0.page == index && markup.look(of: $0).style != .label }.flatMap(\.boxes)
            write(words, on: paper, without: covered, in: context)
            context.endPDFPage()
            progress(index + 1)
        }
        context.closePDF()
        return data as Data
    }

    /// One covered page.
    public static func page(_ index: Int, of source: Source, _ markup: Markup) async throws -> CGImage {
        guard let image = Press.cover(try await source.image(page: index), with: markup.hidden.filter { $0.page == index }, in: markup) else { throw Problem.failed }
        return image
    }

    public static func encoded(_ image: CGImage, as format: Format) throws -> Data {
        let data = NSMutableData(), type: UTType = format == .jpeg ? .jpeg : .png
        guard let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw Problem.failed }
        CGImageDestinationAddImage(file, image, format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary : nil)
        guard CGImageDestinationFinalize(file) else { throw Problem.failed }
        return data as Data
    }

    /// Invisible words over the picture, so they can be searched and copied.
    private static func write(_ words: Words, on paper: CGRect, without covered: [CGRect], in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setTextDrawingMode(.invisible)
        for (index, word) in words.all.enumerated() {
            // Random blocks can look like letters.
            guard !covered.contains(where: { $0.contains(CGPoint(x: word.box.midX, y: word.box.midY)) }) else { continue }
            let isLast = index + 1 == words.all.count || words.all[index + 1].line != word.line
            let box = CGRect(x: word.box.minX * paper.width, y: (1 - word.box.maxY) * paper.height, width: word.box.width * paper.width, height: word.box.height * paper.height)
            let font = CTFontCreateWithName("Helvetica" as CFString, max(1, box.height * 0.8), nil)
            func line(_ text: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font])) }
            let text = words.text(of: word), width = CTLineGetTypographicBounds(line(text), nil, nil, nil)
            guard width > 0, box.width > 0 else { continue }
            context.textMatrix = CGAffineTransform(scaleX: box.width / width, y: 1)
            context.textPosition = CGPoint(x: box.minX, y: box.minY + box.height * 0.2)
            CTLineDraw(line(isLast ? text : text + " "), context)
        }
    }
}
