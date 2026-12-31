import CoreGraphics
import CoreText
import Vision

/// Reads a picture the way a person would: only what can be seen.
public enum Eyes {
    /// Vision makes tall pictures smaller before it reads them, so a long screenshot is read in pieces.
    static let tallest = 3600, overlap = 240

    /// macOS prepares its text reader once for every new app, which can take a minute or two. This starts it early.
    public static func prepare() async {
        guard let context = CGContext(data: nil, width: 600, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
        // An empty picture isn't enough: without words, only half of the reader gets prepared.
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 120))
        context.textPosition = CGPoint(x: 30, y: 45)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "What nobody needs to see", attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 40, nil)])), context)
        if let image = context.makeImage() { _ = try? await readOnce(image) }
    }

    public static func read(_ image: CGImage) async throws -> Words {
        var lines: [[Word]] = []
        let height = Double(image.height), step = Double(tallest - overlap)
        let pieces = image.height <= tallest ? 1 : Int((Double(image.height - overlap) / step).rounded(.up))
        for piece in 0..<pieces {
            let top = Double(piece) * step
            let area = CGRect(x: 0, y: top, width: Double(image.width), height: min(Double(tallest), height - top))
            guard let part = pieces == 1 ? image : image.cropping(to: area) else { continue }
            // Each line counts in the piece where it's further from the edge.
            let from = piece == 0 ? 0 : top + Double(overlap) / 2, to = piece == pieces - 1 ? height : top + step + Double(overlap) / 2
            for line in try await readPiece(part) {
                let line = line.map { word in
                    (text: word.text, box: CGRect(x: word.box.minX, y: (top + word.box.minY * area.height) / height, width: word.box.width, height: word.box.height * area.height / height))
                }
                let middle = line.reduce(CGRect.null) { $0.union($1.box) }.midY * height
                if middle >= from, middle < to { lines.append(line) }
            }
        }
        var words = Words()
        lines.forEach { words.add(line: $0) }
        return words
    }

    /// Vision sometimes leaves out lines, often all the long ones on a page, and says nothing about it.
    /// So what has been read is painted over, and every strip that still has something in it is read by itself.
    private static func readPiece(_ image: CGImage) async throws -> [[Word]] {
        var lines = try await readOnce(image)
        guard let (rest, strips) = without(lines.map(frame), image) else { return lines }
        let size = CGSize(width: image.width, height: image.height)
        for strip in strips {
            guard let part = rest.cropping(to: CGRect(x: 0, y: strip.lowerBound, width: image.width, height: strip.count)) else { continue }
            for line in try await readStrip(part) {
                let line = line.map { word in
                    (text: word.text, box: CGRect(x: word.box.minX, y: (Double(strip.lowerBound) + word.box.minY * Double(strip.count)) / size.height, width: word.box.width, height: word.box.height * Double(strip.count) / size.height))
                }
                // Crumbs along the edge of a line that's been read already say nothing new.
                if !lines.contains(where: { overlap(frame(of: $0), frame(of: line)) > 0.5 }) { lines.append(line) }
            }
        }
        return lines.sorted { frame(of: $0).minY < frame(of: $1).minY }
    }

    /// Even alone, a very long line sometimes gives nothing. Then it's cut between two words.
    private static func readStrip(_ strip: CGImage) async throws -> [[Word]] {
        let whole = try await readOnce(strip)
        guard whole.isEmpty, let cut = gap(in: strip) else { return whole }
        var words: [Word] = []
        for (from, to) in [(0, cut), (cut, strip.width)] {
            guard let part = strip.cropping(to: CGRect(x: from, y: 0, width: to - from, height: strip.height)) else { continue }
            let share = Double(to - from) / Double(strip.width)
            for word in try await readOnce(part).joined() {
                words.append((word.text, CGRect(x: Double(from) / Double(strip.width) + word.box.minX * share, y: word.box.minY, width: word.box.width * share, height: word.box.height)))
            }
        }
        return words.isEmpty ? [] : [words]
    }

    /// The middle of the widest empty stretch near the middle of what's written.
    private static func gap(in strip: CGImage) -> Int? {
        let width = strip.width, height = strip.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let data = context.data else { return nil }
        context.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let isWritten = (0..<width).map { column in
            var darkest: UInt8 = 255, lightest: UInt8 = 0
            for row in 0..<height { (darkest, lightest) = (min(darkest, bytes[row * width + column]), max(lightest, bytes[row * width + column])) }
            return lightest - darkest > 40
        }
        guard let first = isWritten.firstIndex(of: true), let last = isWritten.lastIndex(of: true), last - first > height * 4 else { return nil }
        var best = 0..<0, start = first
        for column in first + (last - first) / 3..<last - (last - first) / 3 {
            if isWritten[column] { start = column + 1 } else if column + 1 - start > best.count { best = start..<column + 1 }
        }
        return best.isEmpty ? nil : best.lowerBound + best.count / 2
    }

    private static func readOnce(_ image: CGImage) async throws -> [[Word]] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        // Without this, everything lower than 1/32 of the page is left out, which is most of a letter.
        request.minimumTextHeightFraction = 0
        return try await request.perform(on: image).compactMap { line in
            guard let best = line.topCandidates(1).first else { return nil }
            let text = best.string
            return text.split(whereSeparator: \.isWhitespace).map { word in
                (String(word), topLeft((best.boundingBox(for: word.startIndex..<word.endIndex)?.boundingBox ?? line.boundingBox).cgRect))
            }
        }
    }

    typealias Word = (text: String, box: CGRect)

    private static func frame(of line: [Word]) -> CGRect { line.reduce(.null) { $0.union($1.box) } }

    /// How much of the smaller box is in the other one.
    private static func overlap(_ one: CGRect, _ other: CGRect) -> Double {
        let both = one.intersection(other), smaller = min(one.width * one.height, other.width * other.height)
        return both.isNull || smaller <= 0 ? 0 : both.width * both.height / smaller
    }

    /// The picture with these boxes in the colour next to them, and the strips from edge to edge that still have something in them.
    private static func without(_ boxes: [CGRect], _ image: CGImage) -> (CGImage, [Range<Int>])? {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        for box in boxes {
            let left = max(0, Int(box.minX * Double(width)) - 4), right = min(width, Int(box.maxX * Double(width)) + 4)
            let top = max(0, Int(box.minY * Double(height)) - 3), bottom = min(height, Int(box.maxY * Double(height)) + 3)
            guard left < right else { continue }
            // Row by row, so a page with a shadow over it gets no hard edges.
            for row in top..<max(top, bottom) { memset(bytes + row * width + left, Int32(bytes[row * width + left]), right - left) }
        }
        var strips: [Range<Int>] = [], start: Int?
        for row in 0...height {
            // Letters change from dark to light within a few points. Paper and shadows don't.
            var edges = 0
            if row < height { for column in stride(from: 3, to: width, by: 3) where abs(Int(bytes[row * width + column]) - Int(bytes[row * width + column - 3])) > 40 { edges += 1 } }
            if edges > 3 { start = start ?? row } else if let first = start { strips.append(first..<row); start = nil }
        }
        // The dots over letters belong to the letters, and a picture is cut into parts that overlap.
        var joined: [Range<Int>] = []
        for strip in strips { if let last = joined.last, strip.lowerBound - last.upperBound < 5 { joined[joined.count - 1] = last.lowerBound..<strip.upperBound } else { joined.append(strip) } }
        let most = 400
        let parts = joined.filter { $0.count > 6 }.flatMap { strip -> [Range<Int>] in
            strip.count <= most ? [strip] : stride(from: strip.lowerBound, to: strip.upperBound - most / 4, by: most * 3 / 4).map { $0..<min($0 + most, strip.upperBound) }
        }
        return context.makeImage().map { ($0, parts.map { max(0, $0.lowerBound - max(12, $0.count / 2))..<min(height, $0.upperBound + max(12, $0.count / 2)) }) }
    }

    /// With some room around them, because Vision's box ends at the eyebrows.
    public static func faces(_ image: CGImage) async throws -> [CGRect] {
        try await DetectFaceRectanglesRequest().perform(on: image).map { face in
            let box = topLeft(face.boundingBox.cgRect)
            return CGRect(x: box.minX - box.width * 0.12, y: box.minY - box.height * 0.3, width: box.width * 1.24, height: box.height * 1.45)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    /// Vision counts from the bottom.
    private static func topLeft(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
}
