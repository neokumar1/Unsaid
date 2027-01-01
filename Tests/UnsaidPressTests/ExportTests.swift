import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import TestPaper
import Testing
import UniformTypeIdentifiers
import UnsaidCore
import UnsaidPress

private func hideAll(_ source: Source) async throws -> Markup {
    var markup = Markup()
    for page in source.sizes.indices { markup.marks += try await source.read(page: page).marks }
    markup.setHidden(true)
    return markup
}

private let secret = "Call Daniel Okafor at (312) 555-0148\nor write to daniel.okafor@example.com"

@Suite(.serialized) struct ExportTests {
    @Test func aPDFKeepsItsWordsAndLosesTheHiddenOnes() async throws {
        let source = try Source(data: Paper.pdf([secret + "\nThe kitchen is fine again."])), markup = try await hideAll(source)
        #expect(Set(markup.marks.map(\.kind)) == [.name, .phone, .email], "\(markup.marks.map { "\($0.kind) \($0.text)" })")
        let copy = try await Export.copy(of: source, markup, as: .pdf), check = try await Check.copy(copy, against: markup)
        #expect(!check.failed && check.leaks.isEmpty && check.hidden == 3)
        let text = try #require(PDFDocument(data: copy)?.string)
        #expect(text.contains("kitchen is fine"))
        for word in ["Okafor", "555-0148", "example.com"] { #expect(!text.contains(word)) }
    }

    /// RedactDesk exports scanned pages as they are. This is that file.
    @Test func hidesOnScannedPagesToo() async throws {
        let scan = Paper.picture(secret, width: 1700, height: 2200, size: 36)
        let data = Paper.pdf(["First page: Marta Lindqvist, (503) 555-0172"]) { $0.insert(PDFPage(image: NSImage(cgImage: scan, size: NSSize(width: 612, height: 792)))!, at: 1) }
        let source = try Source(data: data), markup = try await hideAll(source)
        #expect(Set(markup.marks.map(\.page)) == [0, 1])
        #expect(markup.marks.contains { $0.page == 1 && $0.kind == .phone } && markup.marks.contains { $0.page == 1 && $0.kind == .email })
        let check = try await Check.copy(try await Export.copy(of: source, markup, as: .pdf), against: markup)
        #expect(!check.failed && check.leaks.isEmpty)
    }

    /// Page 1 lies on its side, page 2 shows only a part of itself.
    @Test(arguments: [90, 180, 270]) func turnedAndCroppedPages(_ rotation: Int) async throws {
        let data = Paper.pdf([secret, secret]) { pdf in
            pdf.page(at: 0)!.rotation = rotation
            pdf.page(at: 1)!.setBounds(CGRect(x: 40, y: 560, width: 420, height: 200), for: .cropBox)
        }
        let source = try Source(data: data)
        #expect((source.sizes[0].width > source.sizes[0].height) == (rotation != 180) && abs(source.sizes[1].width / source.sizes[1].height - 2.1) < 0.02)
        let markup = try await hideAll(source)
        for page in 0...1 { #expect(Set(markup.marks.filter { $0.page == page }.map(\.kind)) == [.name, .phone, .email], "page \(page + 1): \(markup.marks.map { "\($0.page) \($0.kind) \($0.text)" })") }
        let copy = try await Export.copy(of: source, markup, as: .pdf), check = try await Check.copy(copy, against: markup)
        #expect(!check.failed && check.leaks.isEmpty, "\(check.leaks)")
        // As long on the turned page as on the straight one.
        for (turned, straight) in zip(markup.marks.filter { $0.page == 0 }, markup.marks.filter { $0.page == 1 }) {
            #expect(turned.text == straight.text && abs((rotation == 180 ? turned.frame.width : turned.frame.height) * 612 - straight.frame.width * 420) < 12)
        }
        #expect(try Source(data: copy).sizes.map { ($0.width / $0.height * 100).rounded() } == source.sizes.map { ($0.width / $0.height * 100).rounded() })
    }

    @Test func attachmentsCommentsLinksAndTitlesStayBehind() async throws {
        let attached = Paper.pdfWithAttachment("swordfish is the password")
        #expect(try Source(data: attached).extras.contains { $0.contains("attach") })
        let noted = Paper.pdf([secret]) { pdf in
            pdf.documentAttributes = [PDFDocumentAttribute.titleAttribute: "swordfish"]
            let comment = PDFAnnotation(bounds: CGRect(x: 500, y: 740, width: 20, height: 20), forType: .text, withProperties: nil)
            comment.contents = "swordfish"
            pdf.page(at: 0)!.addAnnotation(comment)
            let link = PDFAnnotation(bounds: CGRect(x: 72, y: 300, width: 200, height: 14), forType: .link, withProperties: nil)
            link.url = URL(string: "https://swordfish.example")
            pdf.page(at: 0)!.addAnnotation(link)
        }
        #expect(try Source(data: noted).extras.count == 3)
        for data in [attached, noted] {
            let source = try Source(data: data), markup = try await hideAll(source), copy = try await Export.copy(of: source, markup, as: .pdf)
            #expect(try Source(data: copy).extras.isEmpty)
            #expect(copy.range(of: Data("swordfish".utf8)) == nil)
            #expect(PDFDocument(data: copy)?.page(at: 0)?.annotations.isEmpty == true)
            #expect(!(try await Check.copy(copy, against: markup)).failed)
        }
    }

    @Test(arguments: [Export.Format.png, .jpeg]) func aPhotoLosesItsLocation(_ format: Export.Format) async throws {
        let data = Paper.file(Paper.picture(secret), .jpeg, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 41.9, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 87.6, kCGImagePropertyGPSLongitudeRef: "W"],
                                                             kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Pocket Camera 5", kCGImagePropertyTIFFMake: "Example"]])
        let source = try Source(data: data)
        #expect(source.extras.contains("location") && source.extras.contains("camera"))
        let markup = try await hideAll(source), copy = try await Export.copy(of: source, markup, as: format)
        #expect(try Source(data: copy).extras.isEmpty && copy.range(of: Data("Pocket".utf8)) == nil)
        let properties = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(copy as CFData, nil)!, 0, nil) as! [CFString: Any]
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(!(try await Check.copy(copy, against: markup)).failed)
    }

    /// A scanner puts several pages in one TIFF.
    @Test func savesEveryPageOfATIFF() async throws {
        let data = NSMutableData(), file = CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 2, nil)!
        for text in [secret, "Second page. The kitchen is fine again.\nMarta Lindqvist, (503) 555-0172"] { CGImageDestinationAddImage(file, Paper.picture(text, width: 1700, height: 2200, size: 36), nil) }
        CGImageDestinationFinalize(file)
        let source = try Source(data: data as Data), markup = try await hideAll(source)
        await #expect(throws: Export.Problem.self) { try await Export.copy(of: source, markup, as: .png) }
        let copy = try await Export.copy(of: source, markup, as: .pdf), check = try await Check.copy(copy, against: markup), pdf = try #require(PDFDocument(data: copy))
        #expect(!check.failed && check.leaks.isEmpty && pdf.pageCount == 2 && pdf.page(at: 1)?.string?.contains("kitchen is fine") == true)
        // A letter, not a poster.
        #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
    }

    /// Nearly white on white. Nobody sees it, but more contrast would bring it back.
    @Test(arguments: [0.6, 0.94, 0.98]) func hidesFaintWordsToo(_ grey: Double) async throws {
        let source = try Source(data: Paper.pdf([secret], ink: CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))), markup = try await hideAll(source)
        #expect(Set(markup.marks.map(\.kind)) == [.name, .phone, .email])
        let words = try await source.words(page: 0).written, page = try await Export.page(0, of: source, markup)
        // Not one point of a hidden word may be left, and what isn't hidden is still there.
        for word in words.all {
            let isHidden = markup.marks.contains { $0.boxes.contains { $0.contains(CGPoint(x: word.box.midX, y: word.box.midY)) } }
            let part = CGRect(x: word.box.minX * Double(page.width), y: word.box.minY * Double(page.height), width: word.box.width * Double(page.width), height: word.box.height * Double(page.height)).integral
            let greys = Set(pixels(page.cropping(to: part)!))
            #expect(greys.contains { $0 > 0 && $0 < 255 } != isHidden, "\(words.text(of: word))")
        }
    }

    /// Two letters are enough when they're somebody's name.
    @Test func checksShortNames() async throws {
        let source = try Source(data: Paper.pdf(["Dear Li,\nthe Canadian list is ready.", "Li will like it."]))
        var markup = Markup(marks: try await source.read(page: 0).marks)
        #expect(markup.marks.map(\.text) == ["Li"])
        markup.setHidden(true)
        let check = try await Check.copy(try await Export.copy(of: source, markup, as: .pdf), against: markup)
        #expect(!check.failed && check.elsewhere.map(\.page) == [1] && check.elsewhere.map(\.text) == ["Li"])
    }

    /// Nothing was covered here, so the check has to say so, whatever the number touches.
    @Test(arguments: ["521-44-7093A", "Phone312-555-0148", "ID4242424242424242"]) func noticesNumbersNextToLetters(_ text: String) async throws {
        let image = Paper.picture("Number \(text) here"), source = try Source(data: Paper.file(image))
        let check = try await Check.page(image, 0, against: hideAll(source))
        #expect(check.failed, "\(text)")
    }

    /// The check has to notice when covering didn't work.
    @Test func noticesABrokenCopy() async throws {
        let source = try Source(data: Paper.pdf([secret])), markup = try await hideAll(source)
        let untouched = try await Export.copy(of: source, Markup(marks: markup.marks.map { var mark = $0; mark.isHidden = false; return mark }), as: .pdf)
        let check = try await Check.copy(untouched, against: markup)
        #expect(check.failed && check.leaks.count { $0.isUnderMark } == 3)
        // The original has everything in it, so it must never pass.
        #expect(try await Check.copy(Paper.pdf([secret]), against: markup).failed)
    }

    /// A bar over the picture isn't enough when the words are still in the file.
    @Test func noticesWordsBelowABar() async throws {
        let data = Paper.pdf([secret]), source = try Source(data: data), markup = try await hideAll(source)
        let boxed = PDFDocument(data: data)!, page = boxed.page(at: 0)!
        for box in markup.marks.flatMap(\.boxes) {
            let bar = PDFAnnotation(bounds: CGRect(x: box.minX * 612 - 2, y: (1 - box.maxY) * 792 - 2, width: box.width * 612 + 4, height: box.height * 792 + 4), forType: .square, withProperties: nil)
            (bar.color, bar.interiorColor) = (.black, .black)
            page.addAnnotation(bar)
        }
        #expect(try await Check.copy(boxed.dataRepresentation()!, against: markup).failed)
    }

    /// The word in front of an address is hidden with it, and isn't there the next time.
    @Test(arguments: [(secret, "On the next page, (312) 555-0148 comes back.", Kind.phone), ("The kitchen is fine again. bob.keller@example.com", "Or write to bob.keller@example.com today.", .email)])
    func tellsWhatIsWrittenElsewhere(_ first: String, _ second: String, _ kind: Kind) async throws {
        let source = try Source(data: Paper.pdf([first, second]))
        var markup = try await hideAll(source)
        markup.marks.removeAll { $0.page == 1 }
        let check = try await Check.copy(try await Export.copy(of: source, markup, as: .pdf), against: markup)
        #expect(!check.failed && check.elsewhere.map(\.page) == [1] && check.elsewhere.first?.kind == kind)
    }
}

@Suite struct SourceTests {
    @Test func lockedFilesNeedTheirPassword() throws {
        let locked = PDFDocument(data: Paper.pdf([secret]))!.dataRepresentation(options: [PDFDocumentWriteOption.userPasswordOption: "open sesame", PDFDocumentWriteOption.ownerPasswordOption: "open sesame"])!
        #expect(throws: Source.Problem.locked) { try Source(data: locked) }
        #expect(throws: Source.Problem.wrongPassword) { try Source(data: locked, password: "nope") }
        #expect(try Source(data: locked, password: "open sesame").sizes.count == 1)
    }

    @Test func refusesWhatItCannotRead() {
        let picture = Paper.file(Paper.picture("x"))
        for data in [Data(), Data("hello".utf8), Data("%PDF-1.7\nnothing here".utf8), picture.prefix(60)] { #expect(throws: Source.Problem.damaged) { try Source(data: data) } }
    }
}
