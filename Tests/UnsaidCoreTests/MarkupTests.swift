import CoreGraphics
import Testing
import UnsaidCore

private let box = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.02)

@Suite struct MarkupTests {
    @Test func samePersonKeepsTheNumber() {
        let marks = [Mark(.name, "Marta Lindqvist", boxes: [box]), Mark(.name, "Daniel Okafor", boxes: [box.offsetBy(dx: 0, dy: 0.1)]),
                     Mark(.name, "Marta", page: 1, boxes: [box]), Mark(.name, "MARTA LINDQVIST", page: 2, boxes: [box]), Mark(.email, "a@b.example", page: 2, boxes: [box.offsetBy(dx: 0, dy: 0.1)])]
        var markup = Markup(marks: marks)
        markup.setHidden(true)
        let labels = markup.labels
        #expect(marks.map { labels[$0.id] } == ["Person 1", "Person 2", "Person 1", "Person 1", "Email 1"])
    }

    @Test func hidesByKind() {
        var markup = Markup(marks: [Mark(.name, "Marta", boxes: [box]), Mark(.phone, "555-0148", boxes: [box])])
        markup.setHidden(true) { $0.kind == .phone }
        #expect(markup.hidden.map(\.kind) == [.phone] && markup.waiting.map(\.kind) == [.name])
        markup.setHidden(true)
        #expect(markup.waiting.isEmpty)
    }

    @Test func aMarkCanHaveItsOwnLook() {
        let own = Mark(.name, "Marta", boxes: [box], look: Look(.blur, strength: 1)), other = Mark(.name, "Daniel", boxes: [box])
        let markup = Markup(marks: [own, other], look: Look(.label))
        #expect(markup.look(of: own).style == .blur && markup.look(of: other).style == .label)
    }
}

@Suite struct WordsTests {
    private var words: Words {
        var words = Words()
        words.add(line: [("Dear", CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.02)), ("José", CGRect(x: 0.21, y: 0.1, width: 0.1, height: 0.02))])
        words.add(line: [("Lindqvist,", CGRect(x: 0.1, y: 0.13, width: 0.2, height: 0.02)), ("hello", CGRect(x: 0.31, y: 0.13, width: 0.1, height: 0.02))])
        return words
    }

    @Test func findsWordsWhateverTheirCaseAccentsAndLines() {
        #expect(words.ranges(of: "jose").count == 1)
        let both = words.ranges(of: "JOSÉ lindqvist")
        #expect(both.count == 1)
        // One bar for each line.
        #expect(words.boxes(for: both[0]).count == 2)
        #expect(words.ranges(of: "Peter").isEmpty)
    }
}
