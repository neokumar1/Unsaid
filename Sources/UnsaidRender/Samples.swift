import AppKit
import CoreText
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Made-up documents. The people don't exist, the phone numbers are reserved for fiction, and the card numbers are the ones banks use for tests.
enum Samples {
    static func write(to folder: URL) throws {
        try letter().write(to: folder.appending(path: "Letter.pdf"))
        try chat(dark: false).write(to: folder.appending(path: "Chat.png"))
        try chat(dark: true).write(to: folder.appending(path: "Chat dark.png"))
        try long(pages: 40).write(to: folder.appending(path: "Forty pages.pdf"))
        print("Wrote made-up documents to \(folder.path)")
    }

    static let first = """
    Kettle & Finch Insurance
    400 Harbor Street, Suite 12, Portland, OR 97204

    December 3, 2026

    Marta Lindqvist
    2270 Larkspur Road
    Chicago, IL 60614

    Your claim from November 19

    Dear Marta,

    Thank you for talking to our colleague Daniel Okafor about the water damage in your kitchen.
    We have now everything we need. The repair will be paid to the card ending in 4242.

    Please check that these details are right:

    Policy holder: Marta Lindqvist
    Social Security number: 521-44-7093
    Card: 4242 4242 4242 4242
    Phone: (312) 555-0148
    Email: marta.lindqvist@example.com

    If something is wrong, call Daniel at (503) 555-0172 or write to claims@example.org
    before December 18. Otherwise the money arrives within five working days.

    With kind regards,

    Priya Raman
    Head of Claims
    """

    static let second = """
    Notes from the visit, scanned

    Visited by: Daniel Okafor, December 1, 2026

    Ms. Lindqvist showed me the kitchen. The pipe under the sink broke on a Thursday night,
    while she was at her sister's. Her neighbor, Tomasz Zielinski, noticed the water and
    turned it off at about 11 pm. He can be reached at (312) 555-0191.

    The router in the cupboard still works. Its address is 192.168.4.27.

    Marta asked us to send the plumber's bill to tomasz.z@example.net, not to her.
    """

    /// The first page has real text, the second is a scan. The file also carries what people forget: a title, a comment, an attachment and white text.
    static func letter() throws -> Data {
        let data = NSMutableData()
        var paper = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &paper, [kCGPDFContextTitle: "Lindqvist claim", kCGPDFContextAuthor: "Daniel Okafor"] as CFDictionary)!
        context.beginPDFPage(nil)
        draw(first, in: paper.insetBy(dx: 72, dy: 60), context)
        draw("internal note: customer Marta Lindqvist, password swordfish", in: CGRect(x: 72, y: 20, width: 400, height: 20), context, color: .white)
        context.endPDFPage()
        context.beginPDFPage(nil)
        let scan = CGContext(data: nil, width: 1700, height: 2200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        scan.setFillColor(CGColor(srgbRed: 0.965, green: 0.955, blue: 0.93, alpha: 1))
        scan.fill(CGRect(x: 0, y: 0, width: 1700, height: 2200))
        scan.translateBy(x: 14, y: -10)
        scan.rotate(by: 0.006)
        scan.scaleBy(x: 1700 / 612, y: 2200 / 792)
        draw(second, in: paper.insetBy(dx: 72, dy: 72), scan, font: "AmericanTypewriter", color: CGColor(srgbRed: 0.16, green: 0.15, blue: 0.2, alpha: 1))
        context.draw(scan.makeImage()!, in: paper)
        context.endPDFPage()
        context.closePDF()

        let pdf = PDFDocument(data: data as Data)!, page = pdf.page(at: 0)!
        let comment = PDFAnnotation(bounds: CGRect(x: 560, y: 740, width: 20, height: 20), forType: .text, withProperties: nil)
        comment.contents = "Ask Tomasz Zielinski about the key"
        page.addAnnotation(comment)
        let link = PDFAnnotation(bounds: CGRect(x: 72, y: 300, width: 200, height: 14), forType: .link, withProperties: nil)
        link.url = URL(string: "mailto:marta.lindqvist@example.com")
        page.addAnnotation(link)
        return pdf.dataRepresentation()!
    }

    static func long(pages: Int) throws -> Data {
        let data = NSMutableData()
        var paper = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &paper, nil)!
        for page in 1...pages {
            context.beginPDFPage(nil)
            draw("Page \(page)\n\n" + (page % 2 == 0 ? second : first), in: paper.insetBy(dx: 72, dy: 50), context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// A screenshot of a chat, with a place and a camera in the file's details.
    static func chat(dark: Bool) throws -> Data {
        let size = CGSize(width: 1600, height: 1100)
        let context = CGContext(data: nil, width: 1600, height: 1100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let paper = dark ? CGColor(gray: 0.11, alpha: 1) : CGColor(gray: 1, alpha: 1), ink = dark ? CGColor(gray: 0.95, alpha: 1) : CGColor(gray: 0.1, alpha: 1)
        context.setFillColor(paper)
        context.fill(CGRect(origin: .zero, size: size))
        let messages = [("Priya Raman", "Can you send me Tomasz Zielinski's number again?"), ("Daniel Okafor", "Sure, it's (312) 555-0191. Or tomasz.z@example.net"),
                        ("Priya Raman", "Thanks! And the server is still 203.0.113.42?"), ("Daniel Okafor", "Yes. The parcel goes to 2270 Larkspur Road, Chicago, IL 60614")]
        for (index, message) in messages.enumerated() {
            let y = 1100 - 150 - Double(index) * 230
            context.setFillColor(CGColor(srgbRed: index % 2 == 0 ? 0.87 : 0.36, green: 0.5, blue: index % 2 == 0 ? 0.36 : 0.87, alpha: 1))
            context.fillEllipse(in: CGRect(x: 90, y: y - 20, width: 96, height: 96))
            draw(message.0, in: CGRect(x: 230, y: y + 20, width: 1300, height: 60), context, font: "HelveticaNeue-Bold", size: 38, color: ink)
            draw(message.1, in: CGRect(x: 230, y: y - 50, width: 1300, height: 60), context, font: "HelveticaNeue", size: 38, color: ink)
        }
        let data = NSMutableData(), file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, context.makeImage()!, [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 41.92, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 87.65, kCGImagePropertyGPSLongitudeRef: "W"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Made-up Camera"],
        ] as CFDictionary)
        CGImageDestinationFinalize(file)
        return data as Data
    }

    private static func draw(_ text: String, in box: CGRect, _ context: CGContext, font: String = "Helvetica", size: Double = 11.5, color: CGColor = CGColor(gray: 0, alpha: 1)) {
        var spacing = size * 0.42
        let style = withUnsafeBytes(of: &spacing) { CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .lineSpacingAdjustment, valueSize: 8, value: $0.baseAddress!)], 1) }
        let words = NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil), .init(kCTForegroundColorAttributeName as String): color,
                                                                  .init(kCTParagraphStyleAttributeName as String): style])
        CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words), CFRange(), CGPath(rect: box, transform: nil), nil), context)
    }
}
