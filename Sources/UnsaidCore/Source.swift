import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// The file someone opened. Unsaid only ever reads it.
public actor Source {
    public enum Problem: Error, Equatable { case locked, wrongPassword, damaged }

    public nonisolated let isPDF: Bool
    /// In points, the way each page is shown.
    public nonisolated let sizes: [CGSize]
    /// What the original carries besides its pages, in words such as "location".
    public nonisolated let extras: [String]

    private let pdf: PDFDocument?
    private let picture: CGImageSource?

    /// Enough for small print, and what a saved page has too.
    public static let dotsPerInch = 200.0
    static let longest = 5000.0

    public init(data: Data, password: String? = nil) throws {
        if data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            guard let pdf = PDFDocument(data: data) else { throw Problem.damaged }
            if pdf.isLocked {
                guard let password else { throw Problem.locked }
                guard pdf.unlock(withPassword: password) else { throw Problem.wrongPassword }
            }
            let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }
            guard !pages.isEmpty, pages.count == pdf.pageCount else { throw Problem.damaged }
            sizes = pages.map(Self.size)
            guard sizes.allSatisfy({ $0.width >= 1 && $0.height >= 1 }) else { throw Problem.damaged }
            extras = Self.extras(of: pdf, pages: pages)
            (self.pdf, picture, isPDF) = (pdf, nil, true)
        } else {
            guard let picture = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetStatus(picture) == .statusComplete, CGImageSourceGetCount(picture) > 0
            else { throw Problem.damaged }
            // Only TIFF uses several pictures as pages. In other files they're frames or thumbnails.
            let count = CGImageSourceGetType(picture) as String? == UTType.tiff.identifier ? CGImageSourceGetCount(picture) : 1
            var sizes: [CGSize] = []
            for page in 0..<count {
                guard let values = CGImageSourceCopyPropertiesAtIndex(picture, page, nil) as? [CFString: Any],
                      let width = values[kCGImagePropertyPixelWidth] as? Double, let height = values[kCGImagePropertyPixelHeight] as? Double, width >= 1, height >= 1
                else { throw Problem.damaged }
                let isTurned = (5...8).contains(values[kCGImagePropertyOrientation] as? Int ?? 1)
                sizes.append(isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
            }
            self.sizes = sizes
            extras = Self.extras(of: picture)
            (pdf, self.picture, isPDF) = (nil, picture, false)
        }
    }

    // MARK: Pages

    /// The page as a new picture, with nothing in it but what can be seen.
    public func image(page: Int) throws -> CGImage {
        let size = sizes[page]
        let scale = min(isPDF ? Self.dotsPerInch / 72 : 1, Self.limit(isPDF) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Problem.damaged }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let pdf {
            guard let page = pdf.page(at: page) else { throw Problem.damaged }
            context.scaleBy(x: Double(width) / size.width, y: Double(height) / size.height)
            page.draw(with: .cropBox, to: context)
        } else {
            // This one turns the picture the way the camera was held.
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceThumbnailMaxPixelSize: max(width, height)] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(picture!, page, options) else { throw Problem.damaged }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let image = context.makeImage() else { throw Problem.damaged }
        return image
    }

    /// Photos and long screenshots keep more of their detail.
    private static func limit(_ isPDF: Bool) -> Double { isPDF ? longest : 16000 }

    private static func size(_ page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox).size
        return page.rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }

    /// The words a PDF says it has, which may differ from what can be seen.
    private func written(page index: Int) -> Words {
        var words = Words()
        guard let page = pdf?.page(at: index), let string = page.string as NSString?, string.length > 0 else { return words }
        let turn = page.transform(for: .cropBox), size = sizes[index]
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            var found: [(text: String, box: CGRect)] = []
            Self.word.enumerateMatches(in: string as String, range: line) { match, _, _ in
                guard let range = match?.range, let bounds = page.selection(for: range)?.bounds(for: page), !bounds.isEmpty else { return }
                let box = bounds.applying(turn)
                found.append((string.substring(with: range), CGRect(x: box.minX / size.width, y: 1 - box.maxY / size.height, width: box.width / size.width, height: box.height / size.height)))
            }
            words.add(line: found)
        }
        return words
    }

    private static let word = try! NSRegularExpression(pattern: #"\S+"#)

    // MARK: Reading

    /// What one page says and shows, and the private details on it.
    public struct Reading: Sendable {
        public var page: Int
        /// Read from the picture, so scans work like everything else.
        public var seen: Words
        /// Read from the PDF itself.
        public var written: Words
        public var marks: [Mark] = []

        public init(page: Int, image: CGImage, seen: Words, written: Words = Words()) {
            let paper = Paper(image)
            (self.page, self.seen, self.written) = (page, seen.fitted(to: paper), written.fitted(to: paper))
        }
    }

    /// Only the words, for the check.
    public func words(page: Int) async throws -> Reading { try await words(on: image(page: page), page: page) }

    private func words(on image: CGImage, page: Int) async throws -> Reading {
        Reading(page: page, image: image, seen: try await Eyes.read(image), written: written(page: page))
    }

    public func read(page: Int) async throws -> Reading {
        let image = try image(page: page)
        async let faces = Eyes.faces(image)
        var reading = try await words(on: image, page: page)
        reading.marks = Self.marks(for: { Detector.find(in: $0.string).map { ($0.kind, $0.range) } }, in: reading)
        reading.marks += try await faces.map { Mark(.face, page: page, boxes: [$0]) }
        return reading
    }

    /// Looks in both readings. Words in a PDF that nobody can see need no mark, since they never get into a copy. The check looks for them all the same.
    static func marks(for find: (Words) -> [(Kind, NSRange)], in reading: Reading, invisibleToo: Bool = false) -> [Mark] {
        func all(_ words: Words) -> [Mark] {
            find(words).filter { invisibleToo || words.isVisible(in: $0.1) }
                .map { kind, range in Mark(kind, words.text(in: range), page: reading.page, boxes: words.boxes(for: range)) }.filter { !$0.boxes.isEmpty }
        }
        var marks = all(reading.written)
        for mark in all(reading.seen) {
            if let same = marks.firstIndex(where: { $0.covers(mark) || mark.covers($0) }) {
                // The PDF knows the exact letters, the picture knows where they really are.
                for box in mark.boxes {
                    if let near = marks[same].boxes.firstIndex(where: { $0.share(with: box) > 0.5 }) { marks[same].boxes[near] = marks[same].boxes[near].union(box) } else { marks[same].boxes.append(box) }
                }
            } else { marks.append(mark) }
        }
        return marks
    }

    /// Marks for every place on this page that says `text`. Someone who types a part of a word means the word, everything else is looked for as it is.
    public static func marks(saying text: String, kind: Kind, in reading: Reading, invisibleToo: Bool = false) -> [Mark] {
        marks(for: { words in words.ranges(of: text, whole: kind != .search).map { (kind, $0) } }, in: reading, invisibleToo: invisibleToo)
    }

    /// Marks for people who were found somewhere in the document and are named on this page too.
    public static func marks(naming names: [String], in reading: Reading) -> [Mark] {
        marks(for: { words in Detector.mentions(of: names, in: words).map { (.name, $0) } }, in: reading)
    }

    // MARK: What comes with a file

    private static func extras(of pdf: PDFDocument, pages: [PDFPage]) -> [String] {
        var extras: [String] = []
        let about = pdf.documentAttributes ?? [:]
        if [PDFDocumentAttribute.titleAttribute, .authorAttribute, .subjectAttribute, .keywordsAttribute].contains(where: { !("\(about[$0] ?? "")".isEmpty) }) { extras.append("title and author") }
        let notes = pages.flatMap(\.annotations)
        if notes.contains(where: { $0.type == "Link" }) { extras.append("links") }
        if notes.contains(where: { $0.type != "Link" && $0.type != "Widget" && !($0.contents ?? "").isEmpty }) { extras.append("comments") }
        if hasFiles(pdf) || notes.contains(where: { $0.type == "FileAttachment" }) { extras.append("attachments") }
        if pdf.outlineRoot != nil { extras.append("contents list") }
        return extras
    }

    /// Files that belong to the whole document. PDFKit doesn't know about those.
    private static func hasFiles(_ pdf: PDFDocument) -> Bool {
        var names: CGPDFDictionaryRef?, files: CGPDFDictionaryRef?
        guard let catalog = pdf.documentRef?.catalog, CGPDFDictionaryGetDictionary(catalog, "Names", &names), let names else { return false }
        return CGPDFDictionaryGetDictionary(names, "EmbeddedFiles", &files) && files != nil
    }

    private static func extras(of picture: CGImageSource) -> [String] {
        let values = CGImageSourceCopyPropertiesAtIndex(picture, 0, nil) as? [CFString: Any] ?? [:]
        var extras: [String] = []
        if values[kCGImagePropertyGPSDictionary] != nil { extras.append("location") }
        let camera = values[kCGImagePropertyTIFFDictionary] as? [CFString: Any], taken = values[kCGImagePropertyExifDictionary] as? [CFString: Any]
        if camera?[kCGImagePropertyTIFFModel] != nil || taken?[kCGImagePropertyExifLensModel] != nil { extras.append("camera") }
        if taken?[kCGImagePropertyExifDateTimeOriginal] != nil { extras.append("date taken") }
        return extras
    }
}

extension Mark {
    public var area: Double { boxes.reduce(0) { $0 + $1.area } }

    /// Whether most of the other mark lies under this one, or as good as all of it.
    public func covers(_ other: Mark, entirely: Bool = false) -> Bool {
        page == other.page && other.boxes.allSatisfy { box in boxes.contains { $0.intersection(box).area > box.area * (entirely ? 0.9 : 0.5) } }
    }
}

extension CGRect {
    var area: Double { isNull ? 0 : width * height }
    /// How much of the smaller one lies in both.
    func share(with other: CGRect) -> Double { intersection(other).area / max(min(area, other.area), .leastNonzeroMagnitude) }
}
