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

        for match in cards.flatMap({ $0.matches(in: string, range: whole) }) where isCard(text.substring(with: match.range(at: 1))) { add(.card, match.range(at: 1)) }
        for match in ssn.matches(in: string, range: whole) { add(.ssn, match.range) }
        for match in ssnAfterItsName.matches(in: string, range: whole) { add(.ssn, match.range(at: 1)) }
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
        for match in email.matches(in: string, range: whole) {
            // "Ask Priya. priya@example.com": as a name, the word in front keeps its own mark, so that it's looked for on other pages too.
            let front = match.range(at: 1), isMarked = front.length > 0 && found.contains { NSUnionRange($0.range, front) == $0.range }
            add(.email, isMarked ? match.range(at: 2) : match.range)
        }

        var kept: [Finding] = []
        for kind in Kind.byCertainty {
            // The longest first. Whatever sticks out of a stronger one is kept: it would be readable, and nobody would say so.
            for finding in found.filter({ $0.kind == kind }).sorted(by: { $0.range.length > $1.range.length }) where !kept.contains(where: { NSUnionRange($0.range, finding.range) == $0.range }) { kept.append(finding) }
        }
        return kept.sorted { $0.range.location < $1.range.location }
    }

    // MARK: Numbers

    private static func pattern(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    /// The text reader sometimes sees a space after a dot, or a space or half a bracket next to the @. In front of it, only after something like marta.keller: "Thanks @john" is no email.
    /// Whether "again. bob@example.com" is one address or the end of a sentence, nobody can tell, so the word in front counts. A number doesn't: it may be a detail of its own.
    private static let email = pattern(#"(?i)(?:(?<![a-z0-9._%+\-])((?=[0-9._%+\-]*[a-z])[a-z0-9._%+\-]*[a-z0-9])[._%+\-]*[._\-] )?((?:[a-z0-9._%+'\-]+|[a-z0-9]+[._%+\-][a-z0-9._%+'\-]*[ (])@\s?[a-z0-9\-]+(?:\.[a-z0-9\-]+)*\.[a-z]{2,})"#)
    /// The ways cards print them, then any other spacing. What follows, such as the date, isn't part of the number.
    /// Each is only looked at, so a number in front that could be the start of a card doesn't use up the real one.
    private static let cards = [#"\d{4}S?\d{4}S?\d{4}S?\d{4}"#, #"\d{4}S?\d{6}S?\d{4,5}"#, #"\d{12,19}"#, #"\d(?:[ \-]?\d){11,18}"#].map { layout in
        pattern(#"(?<!\d)(?<!\d-)(?=(?:4|5|2[2-7]|3[04-9]|6))(?=("# + layout.replacingOccurrences(of: "S", with: #"(?:[ \-]|-?\n)"#) + #")(?!\d))"#)
    }
    /// Without the numbers that are never given out. Those that start with 9 are tax numbers, and have at least 50 in the middle.
    private static let ssn = pattern(#"(?<!\d)(?<!\d[\-.])(?!000|666|9\d\d\D{1,3}[0-4])\d{3}(?:\s?[\-\u2010-\u2015]\s?(?!00)\d\d\s?[\-\u2010-\u2015]\s?|[ \n](?!00)\d\d |[ ](?!00)\d\d\n|\.(?!00)\d\d\.)(?!0000)\d{4}(?![\-.]?\d)"#)
    /// Nine digits in a row could be anything, unless it says what they are.
    private static let ssnAfterItsName = pattern(#"(?i)\b(?:SSN|ITIN|Social Security|Tax(?:payer)? ID)\b\D{0,30}(\d{9})(?!\d)"#)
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
        // Over more than two lines it's a column of numbers.
        return sum % 10 == 0 && text.count { $0 == "\n" } < 2
    }

    /// Times such as 12:30:45 have colons too.
    static func isIPv6(_ text: String) -> Bool {
        var address = in6_addr()
        return text.count > 5 && inet_pton(AF_INET6, text, &address) == 1
    }

    // MARK: Names

    /// What people write in front of a name.
    private static let introduced = pattern(#"(?:\b(?:Name|Patient|Client|Customer|Tenant|Employee|Claimant|Insured|Attn|Dear|Signed|From|To|Mr|Mrs|Ms|Mx|Dr|Prof)\b\.?:?,?[ \t]+)(?:(?:Mr|Mrs|Ms|Mx|Dr|Prof)\.?[ \t]+)?((?:\p{Lu}\.[ \t]*){0,2}\p{Lu}[\p{L}'’\-]+(?:[ \t]+(?:\p{Lu}\.|\p{Lu}[\p{L}'’\-]+)){0,3})"#)

    /// Two or more words with capitals.
    private static let capitals = pattern(#"(?<![\p{L}'’\-&])\p{Lu}[\p{L}'’\-]+(?:[ \t]+(?:\p{Lu}\.|\p{Lu}[\p{L}'’\-]+))+(?![\p{L}'’\-])"#)

    /// Doe, Jane
    private static let turned = pattern(#"(?m)(?:^|:)[ \t]*(\p{Lu}[\p{L}'’\-]+),[ \t]+(\p{Lu}[\p{L}'’\-]+(?:[ \t]+\p{Lu}\.)?)[ \t]*$"#)

    private static let word = pattern(#"\S+"#)
    /// Days, months and kinds of companies have no basic form either.
    private static let neverNames: Set<String> = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return Set((calendar.weekdaySymbols + calendar.monthSymbols).map { $0.lowercased() } + ["llc", "inc", "ltd", "corp", "co", "llp", "plc", "gmbh"])
    }()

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
            // Of Jane Q. Doe and Wei Li, macOS takes only a part.
            for part in ranges where NSIntersectionRange(part, range).length > 0 { add(completed(part, in: range, of: string, besides: ranges)) }
        }
        for match in turned.matches(in: string, range: NSRange(location: 0, length: text.length)) {
            let name = text.substring(with: match.range(at: 2)) + " " + text.substring(with: match.range(at: 1))
            if isPerson(name) { add(NSUnionRange(match.range(at: 1), match.range(at: 2))) }
        }
        for match in introduced.matches(in: string, range: NSRange(location: 0, length: string.utf16.count)) {
            // All of it, because King and Baker are surnames too. One yellow word too many is better than one too few.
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

    /// The part of a name together with the words next to it, up to an ordinary word or another name.
    /// Without that, the "Yesterday" of "Yesterday Wei Li" would be marked on every page.
    private static func completed(_ part: NSRange, in range: NSRange, of string: String, besides names: [NSRange]) -> NSRange {
        let words = word.matches(in: string, range: range).map(\.range), text = string as NSString
        guard var first = words.firstIndex(where: { NSIntersectionRange($0, part).length > 0 }), var last = words.lastIndex(where: { NSIntersectionRange($0, part).length > 0 }) else { return part }
        func belongs(_ index: Int) -> Bool {
            guard words.indices.contains(index) else { return false }
            // After an initial there's always a name, even if it's Doe.
            if index > 0, text.substring(with: words[index - 1]).hasSuffix(".") { return true }
            return !names.contains { NSIntersectionRange($0, words[index]).length > 0 && NSIntersectionRange($0, part).length == 0 } && !isOrdinary(text.substring(with: words[index]), in: string)
        }
        while belongs(first - 1) { first -= 1 }
        while belongs(last + 1) { last += 1 }
        return NSUnionRange(part, NSUnionRange(words[first], words[last]))
    }

    /// macOS knows the basic form of ordinary words, and none for names.
    private static func isOrdinary(_ word: String, in string: String) -> Bool {
        let text = word.lowercased(), tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        // A few words alone are often taken for some other language, so English is asked too.
        return neverNames.contains(text) || [.english, NLLanguageRecognizer.dominantLanguage(for: string) ?? .english].contains { language in
            tagger.setLanguage(language, range: text.startIndex..<text.endIndex)
            return tagger.tag(at: text.startIndex, unit: .word, scheme: .lemma).0?.rawValue.first?.isLowercase == true
        }
    }

    /// Someone called Marta Lindqvist on page 1 may be only "Marta" on page 3, where nothing says that it's a name.
    public static func mentions(of names: [String], in words: Words) -> [NSRange] {
        var ranges: [NSRange] = []
        func add(_ range: NSRange) { if !ranges.contains(where: { NSIntersectionRange($0, range).length > 0 }) { ranges.append(range) } }
        // Whole names before their parts.
        for name in Set(names).sorted(by: { $0.count > $1.count }) { words.ranges(of: name, whole: true).forEach(add) }
        var parts: Set<String> = []
        for name in Set(names) {
            let all = name.split(whereSeparator: { !$0.isLetter && $0 != "-" && $0 != "'" && $0 != "’" }).map(String.init)
            for (index, part) in all.enumerated() where part.count > 2 && part.first!.isUppercase && !parts.contains(part) && words.hasWords(of: part) {
                // Behind the name there can be a title, a company or a day, and those words are everywhere. A single one may be a surname.
                if index > 1, isOrdinary(part, in: name), neverNames.contains(part.lowercased()) || all.dropFirst(2).count(where: { isOrdinary($0, in: name) }) > 1 { continue }
                parts.insert(part)
            }
        }
        for part in parts {
            guard let search = try? NSRegularExpression(pattern: #"(?<![\p{L}\-])"# + NSRegularExpression.escapedPattern(for: part) + #"(?![\p{L}\-])"#) else { continue }
            search.matches(in: words.string, range: NSRange(location: 0, length: words.string.utf16.count)).forEach { add($0.range) }
        }
        return ranges.sorted { $0.location < $1.location }
    }
}
