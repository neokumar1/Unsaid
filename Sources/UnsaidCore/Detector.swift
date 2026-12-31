import Foundation
import NaturalLanguage

/// Finds private details in plain text.
public enum Detector {
    public struct Finding: Hashable, Sendable {
        public var kind: Kind, range: NSRange
    }

    public static func find(in string: String) -> [Finding] {
        let text = string as NSString, whole = NSRange(location: 0, length: text.length)
        var found: [Finding] = []
        func add(_ kind: Kind, _ range: NSRange) { found.append(Finding(kind: kind, range: range)) }

        for match in email.matches(in: string, range: whole) { add(.email, match.range) }
        for match in card.matches(in: string, range: whole) where isCard(text.substring(with: match.range)) { add(.card, match.range) }
        for match in ssn.matches(in: string, range: whole) { add(.ssn, match.range) }
        for match in ipv4.matches(in: string, range: whole) { add(.ip, match.range) }
        for match in ipv6.matches(in: string, range: whole) where isIPv6(text.substring(with: match.range)) { add(.ip, match.range) }
        for match in places.matches(in: string, range: whole) {
            if match.resultType == .address {
                add(.address, match.range)
            } else if match.resultType == .phoneNumber, (7...15).contains(text.substring(with: match.range).filter(\.isNumber).count) {
                add(.phone, match.range)
            }
        }
        for range in names(in: string) { add(.name, range) }

        var kept: [Finding] = []
        for kind in Kind.byCertainty {
            for finding in found where finding.kind == kind && !kept.contains(where: { NSIntersectionRange($0.range, finding.range).length > 0 }) { kept.append(finding) }
        }
        return kept.sorted { $0.range.location < $1.range.location }
    }

    // MARK: Numbers

    private static func pattern(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    private static let email = pattern(#"(?i)[a-z0-9._%+'\-]+@[a-z0-9\-]+(?:\.[a-z0-9\-]+)*\.[a-z]{2,}"#)
    private static let card = pattern(#"(?<![\d\-])[2-6](?:[ \-]?\d){11,18}(?![\d\-])"#)
    /// Without the numbers that are never given out.
    private static let ssn = pattern(#"(?<![\d\-])(?!000|666|9\d\d)\d{3}([ \-])(?!00)\d\d\1(?!0000)\d{4}(?![\d\-])"#)
    private static let ipv4 = pattern(#"(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?!\.?\d)"#)
    private static let ipv6 = pattern(#"(?i)(?<![\w:])[0-9a-f:]*:[0-9a-f:]*:[0-9a-f:.]*(?![\w:])"#)
    private static let places = try! NSDataDetector(types: NSTextCheckingResult.CheckingType([.address, .phoneNumber]).rawValue)

    /// Card numbers end in a digit that has to fit the others.
    static func isCard(_ text: String) -> Bool {
        let digits = text.compactMap(\.wholeNumberValue)
        guard (12...19).contains(digits.count) else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, next in
            let (index, digit) = next
            return sum + (index % 2 == 0 ? digit : digit * 2 > 9 ? digit * 2 - 9 : digit * 2)
        }
        return sum % 10 == 0
    }

    /// Times such as 12:30:45 have colons too.
    static func isIPv6(_ text: String) -> Bool {
        var address = in6_addr()
        return text.count > 5 && inet_pton(AF_INET6, text, &address) == 1
    }

    // MARK: Names

    /// What people write in front of a name.
    private static let introduced = pattern(#"(?:\b(?:Name|Patient|Client|Customer|Tenant|Employee|Claimant|Insured|Attn|Dear|Signed|From|To|Mr|Mrs|Ms|Mx|Dr|Prof)\b\.?:?,?[ \t]+)(?:(?:Mr|Mrs|Ms|Mx|Dr|Prof)\.?[ \t]+)?(\p{Lu}[\p{L}'’\-]+(?:[ \t]+(?:\p{Lu}\.|\p{Lu}[\p{L}'’\-]+)){0,3})"#)

    /// Two or three words with capitals.
    private static let capitals = pattern(#"(?<![\p{L}'’\-&])\p{Lu}[\p{L}'’\-]+(?:[ \t]+(?:\p{Lu}\.|\p{Lu}[\p{L}'’\-]+)){1,2}(?![\p{L}'’\-])"#)

    /// Doe, Jane
    private static let turned = pattern(#"(?m)(?:^|:)[ \t]*(\p{Lu}[\p{L}'’\-]+),[ \t]+(\p{Lu}[\p{L}'’\-]+(?:[ \t]+\p{Lu}\.)?)[ \t]*$"#)

    private static func isPerson(_ name: String) -> Bool {
        let tagger = NLTagger(tagSchemes: [.nameType])
        let string = "Yesterday I talked to " + name
        tagger.string = string
        return tagger.tags(in: string.startIndex..<string.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]).contains { $0.0 == .personalName }
    }

    /// Words that start a sentence and that macOS takes for a part of the name after them.
    private static let starters: Set<String> = ["ask", "call", "cc", "contact", "dear", "email", "from", "hello", "hey", "hi", "mail", "meet", "message", "name", "pay", "phone", "please", "regards", "see", "send", "sincerely", "tell", "text", "thank", "thanks", "to", "visit", "with", "write"]

    static func names(in string: String) -> [NSRange] {
        var ranges: [NSRange] = []
        func add(_ range: NSRange) {
            if let known = ranges.firstIndex(where: { NSIntersectionRange($0, range).length > 0 }) { ranges[known] = NSUnionRange(ranges[known], range) } else { ranges.append(range) }
        }
        let whole = string, text = string as NSString
        func tag(_ text: String, from start: Int, in setting: String = "") {
            let tagger = NLTagger(tagSchemes: [.nameType])
            tagger.string = setting + text
            let string = tagger.string!
            tagger.enumerateTags(in: string.index(string.startIndex, offsetBy: setting.count)..<string.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
                // One name never runs over two lines of a form: those are two fields.
                if tag == .personalName, !string[range].contains("\n"), string[range].contains(where: \.isLetter) {
                    var range = NSRange(range, in: string)
                    range.location += start - setting.utf16.count
                    add(withoutStarter(range, in: whole))
                }
                return true
            }
        }
        tag(string, from: 0)
        // Alone on a line or next to a line break, macOS often misses a name. In a sentence of its own it doesn't.
        for match in capitals.matches(in: string, range: NSRange(location: 0, length: string.utf16.count)) {
            let range = withoutStarter(match.range, in: string)
            tag(text.substring(with: range), from: range.location, in: "Yesterday I talked to ")
            // Jane Q. Doe: macOS stops at the initial.
            if text.substring(with: range).contains("."), ranges.contains(where: { NSIntersectionRange($0, range).length > 0 }) { add(range) }
        }
        for match in turned.matches(in: string, range: NSRange(location: 0, length: text.length)) {
            let name = text.substring(with: match.range(at: 2)) + " " + text.substring(with: match.range(at: 1))
            if isPerson(name) { add(NSUnionRange(match.range(at: 1), match.range(at: 2))) }
        }
        for match in introduced.matches(in: string, range: NSRange(location: 0, length: string.utf16.count)) {
            add(match.range(at: 1))
        }
        return ranges
    }

    /// "Call Daniel Okafor" without the "Call".
    private static func withoutStarter(_ range: NSRange, in string: String) -> NSRange {
        let words = (string as NSString).substring(with: range)
        guard let first = words.split(whereSeparator: \.isWhitespace).first, first.count < words.count, starters.contains(first.lowercased()) else { return range }
        let skipped = words.distance(from: words.startIndex, to: words[first.endIndex...].firstIndex { !$0.isWhitespace } ?? first.endIndex)
        let length = String(words.prefix(skipped)).utf16.count
        return NSRange(location: range.location + length, length: range.length - length)
    }

    /// Someone called Marta Lindqvist on page 1 may be only "Marta" on page 3, where nothing says that it's a name.
    public static func mentions(of names: [String], in words: Words) -> [NSRange] {
        var ranges: [NSRange] = []
        func add(_ range: NSRange) { if !ranges.contains(where: { NSIntersectionRange($0, range).length > 0 }) { ranges.append(range) } }
        for name in names { words.ranges(of: name).forEach(add) }
        let parts = Set(names.flatMap { $0.split(whereSeparator: { !$0.isLetter && $0 != "-" && $0 != "'" && $0 != "’" }).map(String.init) }.filter { $0.count > 2 && $0.first!.isUppercase })
        for part in parts {
            guard let search = try? NSRegularExpression(pattern: #"(?<![\p{L}\-])"# + NSRegularExpression.escapedPattern(for: part) + #"(?![\p{L}\-])"#) else { continue }
            search.matches(in: words.string, range: NSRange(location: 0, length: words.string.utf16.count)).forEach { add($0.range) }
        }
        return ranges.sorted { $0.location < $1.location }
    }
}
