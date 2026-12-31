import CoreGraphics
import CoreText
import Foundation
import UnsaidCore

/// Covers marks in a picture. Whatever is underneath is overwritten.
///
/// Ordinary pixelated or blurred text can often be worked out again, because every block still depends on the letters.
/// Here the blocks over words are random. All they take from the page is its two colours, rounded.
public enum Press {
    public static func cover(_ image: CGImage, with marks: [Mark], in markup: Markup) -> CGImage? {
        guard let canvas = Canvas(image) else { return nil }
        let labels = markup.labels, size = CGSize(width: image.width, height: image.height)
        // Large ones last: a bar goes over what lies under it. Each is made from the page as it was, the way it's shown on screen.
        for mark in marks.sorted(by: { $0.area < $1.area }) {
            for (index, box) in mark.boxes.enumerated() {
                let place = Canvas.pixels(box, in: size)
                guard place.width >= 1, place.height >= 1 else { continue }
                guard let patch = patch(of: image, box: index, of: mark, look: markup.look(of: mark), label: labels[mark.id]) else { return nil }
                canvas.draw(patch, in: place)
            }
        }
        return canvas.context.makeImage()
    }

    /// What one box of a mark will look like, for showing it before it's saved.
    public static func patch(of image: CGImage, box index: Int, of mark: Mark, look: Look, label: String?) -> CGImage? {
        let place = Canvas.pixels(mark.boxes[index], in: CGSize(width: image.width, height: image.height))
        guard let part = image.cropping(to: place), let canvas = Canvas(part) else { return nil }
        canvas.cover(CGRect(x: 0, y: 0, width: place.width, height: place.height), index: index, of: mark, look: look, label: index == 0 ? label : nil)
        return canvas.context.makeImage()
    }
}

/// A picture that can be painted over. It starts at the top left.
final class Canvas {
    let context: CGContext
    private let size: CGSize

    init?(_ image: CGImage) {
        size = CGSize(width: image.width, height: image.height)
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(origin: .zero, size: size))
        context.setBlendMode(.normal)
        self.context = context
    }

    /// Whole pixels, so no edge is half covered.
    static func pixels(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width, height: box.height * size.height).integral
            .intersection(CGRect(origin: .zero, size: size))
    }

    func draw(_ patch: CGImage, in box: CGRect) {
        context.interpolationQuality = .none
        context.draw(patch, in: flipped(box))
    }

    func cover(_ box: CGRect, index: Int, of mark: Mark, look: Look, label: String?) {
        guard box.width >= 1, box.height >= 1 else { return }
        var dice = Dice(mark.id, index)
        let colors = twoColors(in: box)
        switch look.style {
        case .ink: fill(box, colors.paper.isDark ? .white : .black)
        case .label:
            fill(box, colors.paper.isDark ? .white : .black)
            if let label { write(label, in: box, colors.paper.isDark ? .black : .white) }
        case .pixels, .dots, .blur:
            let blocks = switch mark.kind {
            case .face: picture(in: box, strength: look.strength)
            case .drawn where mark.text.isEmpty: shuffled(in: box, strength: look.strength, &dice)
            default: words(in: box, colors, strength: look.strength, &dice)
            }
            draw(blocks, in: box, look.style)
        }
    }

    // MARK: Blocks

    /// A small picture made of blocks, and what goes between them when they're dots.
    struct Blocks {
        var columns: Int, rows: Int, colors: [Color], paper: Color
    }

    /// Looks like pixelated words, and says nothing about the real ones.
    private func words(in box: CGRect, _ two: (paper: Color, ink: Color), strength: Double, _ dice: inout Dice) -> Blocks {
        let rows = max(2, Int((6 - 4 * strength).rounded())), columns = max(1, Int((box.width / box.height * Double(rows)).rounded()))
        var colors: [Color] = []
        for row in 0..<rows {
            // Letters are densest in the middle of a line.
            let middle = 1 - abs((Double(row) + 0.5) / Double(rows) * 2 - 1), weight = 0.25 + 0.75 * middle
            for _ in 0..<columns { colors.append(two.paper.mixed(with: two.ink, dice.next(0...1) * weight)) }
        }
        return Blocks(columns: columns, rows: rows, colors: colors, paper: two.paper)
    }

    /// For a bar someone drew over a picture: its colours, but in random places. There could be a signature under it.
    private func shuffled(in box: CGRect, strength: Double, _ dice: inout Dice) -> Blocks {
        let palette = averages(in: box, columns: 4, rows: 4), size = max(3, min(box.width, box.height) / (9 - 6 * strength))
        let rows = max(1, Int((box.height / size).rounded())), columns = max(1, Int((box.width / size).rounded()))
        let colors = (0..<rows * columns).map { _ in palette[Int(dice.next(0...15.999))].mixed(with: palette[Int(dice.next(0...15.999))], 0.3) }
        return Blocks(columns: columns, rows: rows, colors: colors, paper: average(palette))
    }

    /// A face stays a picture, with at most seven blocks across.
    private func picture(in box: CGRect, strength: Double) -> Blocks {
        let across = Int((7 - 4 * strength).rounded()), size = min(box.width, box.height) / Double(across)
        let rows = max(1, Int((box.height / size).rounded())), columns = max(1, Int((box.width / size).rounded()))
        let colors = averages(in: box, columns: columns, rows: rows).map { $0.rounded(to: 16) }
        return Blocks(columns: columns, rows: rows, colors: colors, paper: average(colors).rounded(to: 16))
    }

    private func draw(_ blocks: Blocks, in box: CGRect, _ style: Style) {
        fill(box, blocks.paper)
        let width = box.width / Double(blocks.columns), height = box.height / Double(blocks.rows)
        if style == .blur {
            guard var small = blocks.image else { return }
            // Twice, because one step up from so few pixels still shows them.
            if let bigger = Self.resized(small, to: CGSize(width: blocks.columns * 4, height: blocks.rows * 4)) { small = bigger }
            context.saveGState()
            context.clip(to: flipped(box))
            context.interpolationQuality = .high
            context.draw(small, in: flipped(box))
            context.restoreGState()
            return
        }
        for row in 0..<blocks.rows {
            for column in 0..<blocks.columns {
                let color = blocks.colors[row * blocks.columns + column]
                let cell = CGRect(x: box.minX + Double(column) * width, y: box.minY + Double(row) * height, width: width, height: height)
                if style == .pixels { fill(cell, color); continue }
                // As in a printed photo, the further from the paper, the bigger the dot.
                let size = min(width, height) * (0.35 + 0.65 * min(1, color.distance(to: blocks.paper) * 1.6))
                context.setFillColor(color.cgColor)
                context.fillEllipse(in: flipped(CGRect(x: cell.midX - size / 2, y: cell.midY - size / 2, width: size, height: size)))
            }
        }
    }

    private static func resized(_ image: CGImage, to size: CGSize) -> CGImage? {
        let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.interpolationQuality = .high
        context?.draw(image, in: CGRect(origin: .zero, size: size))
        return context?.makeImage()
    }

    // MARK: Painting

    /// Core Graphics counts from the bottom.
    private func flipped(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: size.height - box.maxY, width: box.width, height: box.height) }

    private func fill(_ box: CGRect, _ color: Color) {
        context.setShouldAntialias(false)
        context.setFillColor(color.cgColor)
        context.fill(flipped(box))
        context.setShouldAntialias(true)
    }

    /// As large as fits. If not even "P1" can be read, the bar stays plain.
    private func write(_ label: String, in box: CGRect, _ color: Color) {
        let short = label.split(separator: " ").enumerated().map { $0.offset == 0 ? String($0.element.prefix(1)) : String($0.element) }.joined()
        for text in [label, short] {
            var size = box.height * 0.66
            func line() -> CTLine {
                let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
                return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color.cgColor]))
            }
            let room = box.width - box.height * 0.3, width = CTLineGetTypographicBounds(line(), nil, nil, nil)
            if width > room { size *= room / width }
            guard size >= box.height * 0.4 else { continue }
            let ready = line(), bounds = CTLineGetBoundsWithOptions(ready, .useGlyphPathBounds), place = flipped(box)
            context.textPosition = CGPoint(x: place.midX - bounds.midX, y: place.midY - bounds.midY)
            CTLineDraw(ready, context)
            return
        }
    }

    // MARK: Colours

    /// The paper is the colour there's most of, the ink the one that's furthest from it. Rounded, so that they don't depend on the letters.
    func twoColors(in box: CGRect) -> (paper: Color, ink: Color) {
        var counts: [Int: Int] = [:]
        forEachPixel(in: box, atMost: 40_000) { counts[$0.rounded(to: 32).key, default: 0] += 1 }
        let paper = counts.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { Color(key: $0.key) } ?? .white
        let ink = counts.keys.map(Color.init(key:)).max { ($0.distance(to: paper), $0.key) < ($1.distance(to: paper), $1.key) } ?? .black
        return (paper, ink)
    }

    private func averages(in box: CGRect, columns: Int, rows: Int) -> [Color] {
        (0..<rows * columns).map { index in
            let width = box.width / Double(columns), height = box.height / Double(rows)
            var red = 0, green = 0, blue = 0, count = 0
            forEachPixel(in: CGRect(x: box.minX + Double(index % columns) * width, y: box.minY + Double(index / columns) * height, width: width, height: height).integral.intersection(box), atMost: 4000) {
                red += Int($0.red); green += Int($0.green); blue += Int($0.blue); count += 1
            }
            guard count > 0 else { return .white }
            return Color(red: UInt8(red / count), green: UInt8(green / count), blue: UInt8(blue / count))
        }
    }

    private func average(_ colors: [Color]) -> Color {
        func mean(_ part: KeyPath<Color, UInt8>) -> UInt8 { UInt8(colors.reduce(0) { $0 + Int($1[keyPath: part]) } / max(1, colors.count)) }
        return Color(red: mean(\.red), green: mean(\.green), blue: mean(\.blue))
    }

    private func forEachPixel(in box: CGRect, atMost limit: Int, _ body: (Color) -> Void) {
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self), !box.isEmpty else { return }
        let step = max(1, Int((box.width * box.height / Double(limit)).squareRoot()))
        for y in stride(from: Int(box.minY), to: Int(box.maxY), by: step) {
            for x in stride(from: Int(box.minX), to: Int(box.maxX), by: step) {
                let place = data + y * context.bytesPerRow + x * 4
                body(Color(red: place[0], green: place[1], blue: place[2]))
            }
        }
    }
}

struct Color: Hashable {
    var red: UInt8, green: UInt8, blue: UInt8

    static let black = Color(red: 0, green: 0, blue: 0), white = Color(red: 255, green: 255, blue: 255)

    init(red: UInt8, green: UInt8, blue: UInt8) { (self.red, self.green, self.blue) = (red, green, blue) }
    init(key: Int) { self.init(red: UInt8(key >> 16 & 255), green: UInt8(key >> 8 & 255), blue: UInt8(key & 255)) }

    var key: Int { Int(red) << 16 | Int(green) << 8 | Int(blue) }
    var cgColor: CGColor { CGColor(srgbRed: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: 1) }
    var isDark: Bool { 0.2126 * Double(red) + 0.7152 * Double(green) + 0.0722 * Double(blue) < 80 }

    func rounded(to step: Int) -> Color {
        func round(_ value: UInt8) -> UInt8 { UInt8(min(255, (Int(value) + step / 2) / step * step)) }
        return Color(red: round(red), green: round(green), blue: round(blue))
    }

    func mixed(with other: Color, _ share: Double) -> Color {
        func mix(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Double(a) + (Double(b) - Double(a)) * share).rounded()) }
        return Color(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    /// 0 for the same colour, 1 for black and white.
    func distance(to other: Color) -> Double {
        let parts = [(red, other.red), (green, other.green), (blue, other.blue)].map { pow(Double($0) - Double($1), 2) }
        return (parts.reduce(0, +) / 3).squareRoot() / 255
    }
}

extension Canvas.Blocks {
    var image: CGImage? {
        let bytes = Data(colors.flatMap { [$0.red, $0.green, $0.blue, 255] })
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Random numbers that are the same each time a mark is drawn, so its pattern doesn't flicker. They come from the
/// mark's random identity, never from what's underneath.
struct Dice {
    private var state: UInt64

    init(_ id: UUID, _ index: Int) {
        state = withUnsafeBytes(of: id.uuid) { $0.loadUnaligned(as: UInt64.self) ^ $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) } &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next(_ range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return range.lowerBound + Double((z ^ (z >> 31)) >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
}
