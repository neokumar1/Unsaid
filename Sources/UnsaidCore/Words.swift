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
    /// Without capitals and accents, and every plain word once. Kept, because many names are looked for on many pages.
    private var folded = "", said: Set<String> = []

    public init() {}

    /// Adds a line. Each word brings its own box.
    public mutating func add(line words: [(text: String, box: CGRect)]) {
        let words = words.filter { !$0.text.isEmpty }
        guard !words.isEmpty else { return }
        if !string.isEmpty { string += "\n"; folded += "\n"; length += 1 }
        for (index, word) in words.enumerated() {
            if index > 0 { string += " "; folded += " "; length += 1 }
            let size = word.text.utf16.count
            all.append(Word(range: NSRange(location: length, length: size), box: word.box, line: lines))
            string += word.text
            folded += Self.folded(word.text)
            said.formUnion(Self.runs(word.text))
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

    /// Whether all of these words are on the page, wherever they are. Most names aren't on most pages, and this says so quickly.
    /// Chinese and Japanese have neither spaces nor capitals, so there it can't tell.
    func hasWords(of text: String) -> Bool { Self.runs(text).allSatisfy { said.contains($0) || !$0.first!.isCased && !$0.first!.isNumber } }
    /// Letters and digits by themselves: "Okafor2024" says Okafor too.
    private static func runs(_ text: String) -> [String] { plain(text).split(separator: " ").flatMap { $0.split(whereSeparator: \.isNumber) + $0.split { !$0.isNumber } }.map(String.init) }

    /// Every place that says this, whatever the capitals, accents and line breaks. Part of a word finds the word around it,
    /// unless only whole words count: "Ian" isn't in "Canadian". A digit may stand next to a letter, as in "SSN521-44-7093".
    public func ranges(of text: String, whole: Bool = false) -> [NSRange] {
        if whole, !hasWords(of: text) { return [] }
        // Folding can change the length of rare letters, and then every place after them would be off.
        let folds = folded.utf16.count == length, page = folds ? folded : string
        let parts = text.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: folds ? Self.folded(String($0)) : String($0)) }
        let isWord = { (letter: Character?) in letter.map { $0.isLetter || $0.isNumber } == true }, first = parts.first?.first, last = parts.last?.last
        let before = isWord(first) && !whole ? #"[\p{L}\p{M}\p{N}]*"# : "", after = !isWord(last) ? "" : !whole ? #"[\p{L}\p{M}\p{N}]*"# : last!.isNumber ? #"(?!\p{N})"# : last!.isCased ? #"(?![\p{L}\p{M}])"# : ""
        // Between two words there's a space. Next to a bracket or an @, the text reader doesn't always see one.
        let words = parts.dropFirst().reduce(parts.first ?? "") { $0 + (isWord($0.last) && isWord($1.first) ? "\\s+" : "\\s*") + $1 }
        guard !parts.isEmpty, let search = try? NSRegularExpression(pattern: before + words + after, options: folds ? [] : .caseInsensitive) else { return [] }
        return search.matches(in: page, range: NSRange(location: 0, length: length)).map(\.range).filter { range in
            guard whole else { return true }
            if let first, range.location > 0, let letter = self.text(in: NSRange(location: range.location - 1, length: 1)).first, first.isCased && letter.isLetter || first.isNumber && letter.isNumber { return false }
            // The name An isn't the word "an".
            return text.count > 2 || text.first?.isUppercase != true || self.text(in: range).first?.isUppercase == true
        }
    }

    private static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Only lowercase letters and digits with single spaces, to compare what two readings say.
    public static func plain(_ text: String) -> String {
        let spaced = folded(text).unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(spaced).split(separator: " ").joined(separator: " ")
    }
}
