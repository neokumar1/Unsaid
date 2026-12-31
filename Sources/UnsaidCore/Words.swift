import CoreGraphics
import Foundation

/// The words on a page and where each one is.
public struct Words: Sendable {
    public struct Word: Sendable {
        /// Where it is in `string`, counted the way NSString does.
        public var range: NSRange, box: CGRect, line: Int
        /// A PDF can hold words nobody sees, such as white ones on white paper.
        public var isVisible = true
    }

    /// Lines are separated by a line break.
    public private(set) var string = ""
    public private(set) var all: [Word] = []
    private var lines = 0, length = 0

    public init() {}

    /// Adds a line. Each word brings its own box.
    public mutating func add(line words: [(text: String, box: CGRect)]) {
        let words = words.filter { !$0.text.isEmpty }
        guard !words.isEmpty else { return }
        if !string.isEmpty { string += "\n"; length += 1 }
        for (index, word) in words.enumerated() {
            if index > 0 { string += " "; length += 1 }
            let size = word.text.utf16.count
            all.append(Word(range: NSRange(location: length, length: size), box: word.box, line: lines))
            string += word.text
            length += size
        }
        lines += 1
    }

    /// Moves every box to where the letters really are on this page.
    func fitted(to paper: Paper) -> Words {
        var words = self
        for index in all.indices {
            words.all[index].isVisible = !paper.isBlank(all[index].box)
            if words.all[index].isVisible { words.all[index].box = paper.fitted(all[index].box, letters: all[index].range.length) }
        }
        return words
    }

    func isVisible(in range: NSRange) -> Bool { all.contains { $0.isVisible && NSIntersectionRange($0.range, range).length > 0 } }

    public func text(in range: NSRange) -> String { (string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: " ") }
    public func text(of word: Word) -> String { text(in: word.range) }

    /// One box for each line. A word that's only partly in the range is covered as a whole, because too much is safer than too little.
    public func boxes(for range: NSRange) -> [CGRect] {
        var boxes: [(line: Int, box: CGRect)] = []
        for word in all where NSIntersectionRange(word.range, range).length > 0 {
            if boxes.last?.line == word.line { boxes[boxes.count - 1].box = boxes[boxes.count - 1].box.union(word.box) } else { boxes.append((word.line, word.box)) }
        }
        return boxes.map(\.box)
    }

    /// Every place that says this, whatever the capitals, accents and line breaks.
    public func ranges(of text: String) -> [NSRange] {
        let parts = text.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: Self.folded(String($0))) }
        guard !parts.isEmpty, let search = try? NSRegularExpression(pattern: parts.joined(separator: "\\s+")) else { return [] }
        let page = Self.folded(string) as NSString
        // Folding can change the length of rare letters, and then every place after them would be off.
        guard page.length == (string as NSString).length else {
            guard let search = try? NSRegularExpression(pattern: text.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+"), options: .caseInsensitive) else { return [] }
            return search.matches(in: string, range: NSRange(location: 0, length: (string as NSString).length)).map(\.range)
        }
        return search.matches(in: page as String, range: NSRange(location: 0, length: page.length)).map(\.range)
    }

    private static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Only lowercase letters and digits with single spaces, to compare what two readings say.
    public static func plain(_ text: String) -> String {
        let spaced = folded(text).unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(spaced).split(separator: " ").joined(separator: " ")
    }
}
