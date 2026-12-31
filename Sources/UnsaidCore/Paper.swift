import CoreGraphics
import Foundation

/// A page in greys, to see where letters end.
struct Paper: Sendable {
    let width: Int, height: Int
    private let greys: [UInt8]

    init(_ image: CGImage) {
        let (width, height) = (image.width, image.height)
        (self.width, self.height) = (width, height)
        var greys = [UInt8](repeating: 255, count: width * height)
        greys.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.greys = greys
    }

    private func pixels(_ box: CGRect) -> (x: Range<Int>, y: Range<Int>) {
        let left = min(max(0, Int(box.minX * Double(width))), width - 1), top = min(max(0, Int(box.minY * Double(height))), height - 1)
        return (left..<max(left + 1, min(width, Int((box.maxX * Double(width)).rounded(.up)))), top..<max(top + 1, min(height, Int((box.maxY * Double(height)).rounded(.up)))))
    }

    private func spread(x: Range<Int>, y: Range<Int>) -> Int {
        var low = 255, high = 0
        for row in y { for column in x { let grey = Int(greys[row * width + column]); low = min(low, grey); high = max(high, grey) } }
        return high - low
    }

    /// Whether nothing is there, as with white text on white paper. The faintest grey is something: it gets into the copy, and more contrast brings it back.
    func isBlank(_ box: CGRect) -> Bool {
        let (x, y) = pixels(box)
        return spread(x: x, y: y) == 0
    }

    /// The box, moved so that its edges run through the gaps around the words instead of through a letter.
    /// Without a gap nearby it gets some room instead, because a cut letter is better than a visible one.
    func fitted(_ box: CGRect, letters: Int) -> CGRect {
        let (x, y) = pixels(box)
        // Words that run up or down the page, or lean, only get some room.
        if letters > 2, y.count * 5 > x.count * 4 {
            let room = Double(max(1, min(x.count, y.count) / 8))
            return CGRect(x: (Double(x.lowerBound) - room) / Double(width), y: (Double(y.lowerBound) - room) / Double(height), width: (Double(x.count) + room * 2) / Double(width), height: (Double(y.count) + room * 2) / Double(height))
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let size = y.count, contrast = max(1, spread(x: x, y: y) / 4)
        let room = max(1, size / 10), top = max(0, y.lowerBound - room), bottom = min(height, y.upperBound + room), rows = top..<bottom

        func isGap(_ column: Int) -> Bool { spread(x: column..<column + 1, y: rows) < contrast }
        /// The nearest gap at least as wide as the one between two words, then its middle.
        func edge(at start: Int, outward: Int) -> Int {
            let wide = max(2, size / 9)
            for distance in 0...max(1, size * 2 / 5) {
                for column in distance == 0 ? [start] : [start + outward * distance, start - outward * distance] where (0..<width).contains(column) && isGap(column) {
                    var (left, right) = (column, column)
                    while left > 0, right - left < size, isGap(left - 1) { left -= 1 }
                    while right < width - 1, right - left < size, isGap(right + 1) { right += 1 }
                    // Inside the box, a gap could be the one between two of its own words.
                    let isInside = outward < 0 ? left > start + size / 5 : right < start - size / 5
                    if right - left + 1 >= wide || left == 0 || right == width - 1, !isInside {
                        // In the middle of the gap, but not far from the letters when the gap is a whole margin.
                        let middle = (left + right + 1) / 2, near = max(2, size / 5)
                        return outward < 0 ? max(middle, right + 1 - near) : min(middle, left + near)
                    }
                }
            }
            return start + outward * room
        }
        let left = min(max(0, edge(at: x.lowerBound, outward: -1)), x.upperBound - 1), right = max(left + 1, min(width, edge(at: min(width - 1, x.upperBound), outward: 1)))
        return CGRect(x: Double(left) / Double(width), y: Double(top) / Double(height), width: Double(right - left) / Double(width), height: Double(bottom - top) / Double(height))
    }
}
