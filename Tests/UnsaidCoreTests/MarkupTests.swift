import CoreGraphics
import Foundation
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

    /// Whoever covers a line doesn't want to be asked about the details in it, but they come back with the line.
    @Test func whatLiesUnderABarIsHiddenWithIt() {
        let name = Mark(.name, "Marta", boxes: [box]), far = Mark(.name, "Daniel", boxes: [box.offsetBy(dx: 0, dy: 0.5)]), next = Mark(.name, "Priya", page: 1, boxes: [box])
        var bar = Mark(.drawn, boxes: [box.insetBy(dx: -0.01, dy: -0.01)], isHidden: true)
        #expect(Markup(marks: [name, far, next, bar]).hidden.map(\.id) == [name.id, bar.id])
        #expect(Markup(marks: [name, far, next, bar]).waiting.map(\.id) == [far.id, next.id])
        bar.isHidden = false
        #expect(Markup(marks: [name, far, next, bar]).hidden.isEmpty)
    }

    /// What reading finds may add to a mark, but never take anything away from it.
    @Test func aNewDetailNeverUncoversAnother() {
        func at(_ x: Double, _ width: Double) -> [CGRect] { [CGRect(x: x, y: 0.1, width: width, height: 0.02)] }
        let first = Mark(.name, "Ana Lindqvist", boxes: at(0.1, 0.2), isHidden: true)
        var markup = Markup(marks: [first])
        markup.add(Mark(.name, "Lindqvist Baker", boxes: at(0.15, 0.25)))
        #expect(markup.marks.map(\.text) == ["Ana Lindqvist", "Lindqvist Baker"])
        // All of it, and still hidden.
        markup.add(Mark(.name, "Ana Lindqvist Baker", boxes: at(0.1, 0.3)))
        #expect(markup.marks.map(\.text) == ["Ana Lindqvist Baker"] && markup.marks[0].id == first.id && markup.marks[0].isHidden)
        markup.add(Mark(.name, "Baker", boxes: at(0.3, 0.1)))
        #expect(markup.marks.count == 1)
        // A name on a face, whichever comes first.
        let face = Mark(.face, boxes: [CGRect(x: 0, y: 0, width: 0.9, height: 0.9)]), name = Mark(.name, "Marta", boxes: at(0.1, 0.1))
        for both in [[face, name], [name, face]] {
            var markup = Markup()
            both.forEach { markup.add($0) }
            #expect(markup.marks.count == 2)
        }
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

    /// The text reader doesn't see every space, and what's still readable must not slip through the check because of one.
    @Test func aSpaceNextToABracketMayBeMissing() {
        var words = Words()
        words.add(line: [("(312)555-0148", box), ("floral", box)])
        #expect(words.ranges(of: "(312) 555-0148", whole: true).count == 1 && words.ranges(of: "or a").isEmpty)
    }

    /// What stands behind a name in a signature or a form isn't a name on every other page, unless it could be a surname.
    @Test func titlesAreNotNames() {
        var words = Words()
        words.add(line: "The Project Manager told King on Monday that Properties and Lindqvist agreed".split(separator: " ").map { (String($0), box) })
        let found = Detector.mentions(of: ["M. Lindqvist Project Manager", "Rose Marie King", "Priya Raman Monday", "Wei Li Properties LLC"], in: words).map { words.text(in: $0) }
        #expect(found == ["King", "Lindqvist"])
    }

    /// Hiding Ian must not black out Canadian, and the name An isn't every "an".
    @Test func namesAreWholeWords() {
        var words = Words()
        words.add(line: "Ian and Li asked a Canadian for an apple. An said: IAN'S (Ian) likes Lists".split(separator: " ").map { (String($0), box) })
        func found(_ name: String) -> [String] { words.ranges(of: name, whole: true).map { words.text(in: $0) } }
        #expect(found("Ian") == ["Ian", "IAN", "Ian"] && found("Li") == ["Li"] && found("An") == ["An"])
        #expect(Detector.mentions(of: ["Ian", "Li", "Ian"], in: words).count == 4)
        // Between a letter and a digit, one ends and the other begins.
        words.add(line: [("Okafor2024.pdf", box), ("SSN521-44-7093A", box), ("7521-44-7093", box)])
        #expect(found("Okafor") == ["Okafor"] && found("521-44-7093") == ["521-44-7093"] && Detector.mentions(of: ["Daniel Okafor"], in: words).count == 1)
        // Some languages have no spaces.
        words.add(line: [("我叫王小明。", box)])
        #expect(found("王小明") == ["王小明"])
        // Someone who types a part gets the words around it.
        #expect(words.ranges(of: "ian").map { words.text(in: $0) } == ["Ian", "Canadian", "IAN", "Ian"])
    }
}
