import CoreGraphics
import CoreText
import Vision

/// Reads a picture the way a person would: only what can be seen.
public enum Eyes {
    /// Vision makes large pictures smaller before it reads them, and cuts long lines in the middle of a number.
    /// It reads a Letter or A4 page at 200 dots to the inch best, so whatever is larger is read in pieces of that size.
    private static let piece = CGSize(width: 1700, height: 2340)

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
        let size = CGSize(width: image.width, height: image.height), isLarge = size.width > piece.width || size.height > piece.height
        var words = Words()
        try await (isLarge ? readPieces(image, size) : readPiece(image)).forEach { words.add(line: $0) }
        return words
    }

    private static func readPieces(_ image: CGImage, _ size: CGSize) async throws -> [[Word]] {
        // A cut could run through large letters, so those are read from a smaller picture of everything.
        let scale = min(1, piece.height / max(size.width, size.height)), overlap = 400.0
        guard let small = smaller(image, scale) else { throw Source.Problem.damaged }
        // The height of the words, because on a tilted picture a long line of small letters is high too.
        let large = try await readOnce(small).filter { $0.contains { $0.box.height * size.height >= max(40, 24 / scale) } }
        var lines: [[Word]] = []
        for (top, bottom, counts) in pieces(size.height, of: piece.height, overlap: 240) {
            let above = Array((lines + large).joined()), row = lines.count
            for (start, right, _) in pieces(size.width, of: piece.width, overlap: overlap) {
                // A long address can be wider than the overlap, so the next piece begins where the word that was cut does.
                let cut = start + overlap, isCut = lines[row...].compactMap(\.last?.box).filter { $0.maxX * size.width > cut - $0.height * size.height / 2 }
                let left = max(0, isCut.reduce(start) { min($0, ($1.minX * size.width - 20).rounded(.down)) })
                let area = CGRect(x: left, y: top, width: right - left, height: bottom - top)
                guard let part = image.cropping(to: area) else { continue }
                let before = lines.count
                for line in try await readPiece(part) {
                    let line = line.map { word in
                        (text: word.text, box: CGRect(x: (left + word.box.minX * area.width) / size.width, y: (top + word.box.minY * area.height) / size.height, width: word.box.width * area.width / size.width, height: word.box.height * area.height / size.height))
                    }.filter { !isCovered($0, by: above) }
                    guard !line.isEmpty, counts.contains(frame(of: line).midY * size.height) else { continue }
                    lines.append(contentsOf: join(line, to: &lines[row..<before], cut: cut / size.width, size))
                }
            }
        }
        // Each large line in front of the first smaller one below it.
        for line in large { lines.insert(line, at: lines.firstIndex { frame(of: $0).minY > frame(of: line).minY } ?? lines.count) }
        return lines
    }

    /// Continues a line that began in the piece to the left, and gives back what doesn't belong to one.
    /// The two pieces may split words in different places, so nothing is left out unless it's there already.
    private static func join(_ line: [Word], to lines: inout ArraySlice<[Word]>, cut: Double, _ size: CGSize) -> [[Word]] {
        let near = line[0].box.height * size.height / size.width
        let start = lines.indices.filter { index in
            // The word in the same place, because on a photo a line can climb.
            let last = lines[index].last!.box, same = line.min { abs($0.box.minX - last.minX) < abs($1.box.minX - last.minX) }!.box
            return isLevel(last, same) && line[0].box.minX - last.maxX < near
        }.max { lines[$0].last!.box.maxX < lines[$1].last!.box.maxX }
        let known = Array(lines.joined())
        guard let start else { return [line.filter { !isCovered($0, by: known) }].filter { !$0.isEmpty } }
        var rest: [Word] = []
        for word in line {
            let last = lines[start].last!.box
            // The cut may have run through the last word, and even with nearly all of it, a digit can be gone.
            let isWhole = last.maxX > cut - near / 2 && word.box.minX < last.minX + near / 5 && word.box.maxX > last.minX + near / 5
            if isWhole || word.box.maxX > last.maxX + near / 5 {
                while let last = lines[start].last, last.box.minX > word.box.minX - near / 5 { lines[start].removeLast() }
                lines[start].append(word)
            } else if !isCovered(word, by: known) { rest.append(word) }
        }
        return rest.isEmpty ? [] : [rest]
    }

    private static func isLevel(_ one: CGRect, _ other: CGRect) -> Bool { abs(one.midY - other.midY) < min(one.height, other.height) / 2 }

    private static func isCovered(_ word: Word, by known: some Sequence<Word>) -> Bool {
        known.reduce(0) { isLevel($1.box, word.box) ? $0 + max(0, min($1.box.maxX, word.box.maxX) - max($1.box.minX, word.box.minX)) : $0 } > word.box.width * 0.8
    }

    /// Overlapping pieces, and which part of each counts. Those parts overlap a little too, because a line never gets quite the same box twice.
    private static func pieces(_ length: Double, of longest: Double, overlap: Double) -> [(from: Double, to: Double, counts: Range<Double>)] {
        let step = longest - overlap, count = length <= longest ? 1 : Int(((length - overlap) / step).rounded(.up))
        return (0..<count).map { index in
            let from = Double(index) * step, to = min(length, from + longest)
            return (from, to, (index == 0 ? 0 : from + overlap / 2 - 10)..<(index == count - 1 ? length + 1 : to - overlap / 2 + 10))
        }
    }

    private static func smaller(_ image: CGImage, _ scale: Double) -> CGImage? {
        let width = Int(Double(image.width) * scale), height = max(1, Int(Double(image.height) * scale))
        guard width > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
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
