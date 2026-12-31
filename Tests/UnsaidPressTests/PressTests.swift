import CoreGraphics
import Foundation
import TestPaper
import Testing
import UnsaidCore
import UnsaidPress

func pixels(_ image: CGImage) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return bytes
}

@Suite struct PressTests {
    private let bar = CGRect(x: 0.04, y: 0.12, width: 0.6, height: 0.16)

    /// The proof that the blocks carry nothing: other words, same picture.
    @Test(arguments: [Style.pixels, .dots, .blur, .ink, .label], [0.0, 0.5, 1.0])
    func differentWordsLookTheSame(_ style: Style, _ strength: Double) throws {
        let id = UUID(), look = Look(style, strength: strength)
        let covered = try ["Marta Lindqvist", "Peter Johansson", "4242 4242 4242", "iiiiillllliiiii"].map { text in
            let mark = Mark(id: id, .name, text, boxes: [bar], isHidden: true)
            return pixels(try #require(Press.patch(of: Paper.picture(text), box: 0, of: mark, look: look, label: "Person 1")))
        }
        #expect(covered.dropFirst().allSatisfy { $0 == covered[0] })
    }

    /// Two bars on the same words don't share a pattern, so they can't be matched to each other.
    @Test func everyBarHasItsOwnBlocks() throws {
        let page = Paper.picture("Marta Lindqvist"), look = Look(.pixels)
        let both = try (0..<2).map { _ in pixels(try #require(Press.patch(of: page, box: 0, of: Mark(.name, "Marta", boxes: [bar], isHidden: true), look: look, label: nil))) }
        #expect(both[0] != both[1])
    }

    @Test func aFaceNeverHasMoreThanSevenBlocksAcross() throws {
        // A checkerboard, so every block that's left would show.
        let side = 700, context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for row in 0..<70 { for column in 0..<70 {
            context.setFillColor(CGColor(srgbRed: Double(row) / 70, green: Double(column) / 70, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: column * 10, y: row * 10, width: 10, height: 10))
        } }
        let face = Mark(.face, boxes: [CGRect(x: 0, y: 0, width: 1, height: 1)], isHidden: true)
        for strength in [-3, 0, 1, 9] as [Double] {
            let bytes = pixels(try #require(Press.patch(of: context.makeImage()!, box: 0, of: face, look: Look(.pixels, strength: min(1, max(0, strength))), label: nil)))
            let row = (0..<side).map { bytes[(350 * side + $0) * 4 + 1] }
            #expect(zip(row, row.dropFirst()).count { $0 != $1 } < 7)
        }
    }

    @Test func leavesTheRestOfThePageAlone() throws {
        let page = Paper.picture("Marta Lindqvist\nstays as it is"), mark = Mark(.name, "Marta", boxes: [bar], isHidden: true)
        let before = pixels(page), after = pixels(try #require(Press.cover(page, with: [mark], in: Markup(marks: [mark]))))
        let below = Int(0.28 * Double(page.height) + 1) * page.width * 4
        #expect(before[below...] == after[below...])
        #expect(before[..<below] != after[..<below])
    }

    /// Large bars go on top, so a label or a pattern below doesn't show through.
    @Test(arguments: Style.allCases) func aBarCoversWhatLiesUnderIt(_ style: Style) throws {
        let page = Paper.picture("Marta Lindqvist"), name = Mark(.name, "Marta", boxes: [CGRect(x: 0.05, y: 0.13, width: 0.2, height: 0.12)]), line = Mark(.drawn, "Marta Lindqvist", boxes: [bar], isHidden: true)
        let markup = Markup(marks: [line, name], look: Look(style)), whole = try #require(Press.cover(page, with: markup.hidden, in: markup))
        let patch = try #require(Press.patch(of: page, box: 0, of: line, look: markup.look, label: markup.labels[line.id]))
        #expect(pixels(patch) == pixels(whole.cropping(to: CGRect(x: 48, y: 48, width: patch.width, height: patch.height))!))
    }

    /// The preview is what gets saved.
    @Test(arguments: Style.allCases) func previewMatchesTheCopy(_ style: Style) throws {
        let page = Paper.picture("Marta Lindqvist"), mark = Mark(.name, "Marta Lindqvist", boxes: [bar], isHidden: true), markup = Markup(marks: [mark], look: Look(style))
        let patch = try #require(Press.patch(of: page, box: 0, of: mark, look: markup.look, label: markup.labels[mark.id]))
        let whole = try #require(Press.cover(page, with: [mark], in: markup))
        let place = CGRect(x: (bar.minX * 1200).rounded(.down), y: (bar.minY * 400).rounded(.down), width: Double(patch.width), height: Double(patch.height))
        #expect(pixels(patch) == pixels(whole.cropping(to: place)!))
    }
}
