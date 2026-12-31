import CoreGraphics
import Foundation

public enum Style: String, CaseIterable, Sendable {
    case ink, label, pixels, dots, blur

    public var title: String {
        switch self {
        case .ink: "Ink"
        case .label: "Label"
        case .pixels: "Pixels"
        case .dots: "Dots"
        case .blur: "Blur"
        }
    }

    public var hasStrength: Bool { self == .pixels || self == .dots || self == .blur }
}

/// A style and how strong it is, from 0 to 1.
public struct Look: Hashable, Sendable {
    public var style: Style, strength: Double

    public init(_ style: Style = .ink, strength: Double = 0.5) { (self.style, self.strength) = (style, strength) }
}

/// One private detail on one page. It's yellow until someone hides it.
public struct Mark: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var kind: Kind
    /// The words underneath, or nothing for a face.
    public var text: String
    public var page: Int
    /// One for each line it runs over. The page is 1 wide and 1 high and starts at the top left.
    public var boxes: [CGRect]
    public var isHidden: Bool
    /// Nothing means the look of the whole document.
    public var look: Look?

    public init(id: UUID = UUID(), _ kind: Kind, _ text: String = "", page: Int = 0, boxes: [CGRect], isHidden: Bool = false, look: Look? = nil) {
        (self.id, self.kind, self.text, self.page, self.boxes, self.isHidden, self.look) = (id, kind, text, page, boxes, isHidden, look)
    }

    public var frame: CGRect { boxes.reduce(.null) { $0.union($1) } }
    public func contains(_ point: CGPoint) -> Bool { boxes.contains { $0.contains(point) } }
}

/// Everything someone decided about a document. Undo keeps earlier copies of it.
public struct Markup: Equatable, Sendable {
    public var marks: [Mark] = []
    public var look = Look()

    public init(marks: [Mark] = [], look: Look = Look()) { (self.marks, self.look) = (marks, look) }

    /// The marks as they'll be in the copy: whatever lies under a hidden bar is hidden with it, and yellow again once the bar is gone.
    public var outcome: [Mark] {
        let bars = Dictionary(grouping: marks.filter { $0.isHidden && $0.kind.isByHand }, by: \.page)
        guard !bars.isEmpty else { return marks }
        return marks.map { mark in
            var mark = mark
            if !mark.isHidden { mark.isHidden = bars[mark.page]?.contains { $0.covers(mark) } == true }
            return mark
        }
    }
    /// Adds a detail that reading found, unless it's there already. A face or a bar lies over a detail and doesn't replace it.
    /// One page can have all of a name when macOS saw only a part of it on another, and then the part grows.
    public mutating func add(_ new: Mark) {
        guard !marks.contains(where: { !$0.kind.isByHand && $0.kind != .face && $0.covers(new, entirely: true) }) else { return }
        let parts = marks.filter { $0.kind == new.kind && new.covers($0, entirely: true) }
        marks.removeAll { mark in parts.contains { $0.id == mark.id } }
        marks.append(Mark(id: parts.first?.id ?? new.id, new.kind, new.text, page: new.page, boxes: new.boxes, isHidden: parts.contains(where: \.isHidden), look: parts.first?.look))
    }

    public var hidden: [Mark] { outcome.filter(\.isHidden) }
    public var waiting: [Mark] { outcome.filter { !$0.isHidden } }
    public func look(of mark: Mark) -> Look { mark.look ?? look }

    public subscript(id: Mark.ID) -> Mark? {
        get { marks.first { $0.id == id } }
        set {
            guard let index = marks.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { marks[index] = newValue } else { marks.remove(at: index) }
        }
    }

    public mutating func setHidden(_ isHidden: Bool, where matches: (Mark) -> Bool = { _ in true }) {
        for index in marks.indices where matches(marks[index]) { marks[index].isHidden = isHidden }
    }

    /// In the order people read them.
    public mutating func sort() {
        marks.sort { a, b in
            if a.page != b.page { return a.page < b.page }
            let (one, two) = (a.boxes.first ?? .zero, b.boxes.first ?? .zero)
            return abs(one.midY - two.midY) > min(one.height, two.height) / 2 ? one.midY < two.midY : one.minX < two.minX
        }
    }

    /// "Person 1" for every hidden mark. The same person keeps the same number on every page,
    /// also where only the first or the last name is written.
    public var labels: [Mark.ID: String] {
        var labels: [Mark.ID: String] = [:]
        let hidden = hidden
        for kind in Kind.allCases {
            let marks = hidden.filter { $0.kind == kind }
            var numbers: [String: Int] = [:], count = 0
            // Whole names first, so "Marta" finds "Marta Lindqvist" even when it comes earlier.
            let people = kind == .name ? Set(marks.map { Words.plain($0.text) }).filter { $0.contains(" ") } : []
            for mark in marks {
                var key = Words.plain(mark.text)
                if kind == .name, !key.contains(" ") {
                    let owners = people.filter { $0.split(separator: " ").contains(Substring(key)) }
                    if owners.count == 1 { key = owners.first! }
                }
                if key.isEmpty { key = mark.id.uuidString }
                if numbers[key] == nil { count += 1; numbers[key] = count }
                labels[mark.id] = "\(kind.label) \(numbers[key]!)"
            }
        }
        return labels
    }
}
