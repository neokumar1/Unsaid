import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Made-up documents.
enum Paper {
    static let white = CGColor(gray: 1, alpha: 1), black = CGColor(gray: 0, alpha: 1)

    static func write(_ text: String, at point: CGPoint, size: Double, _ context: CGContext, _ color: CGColor = black) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            context.textPosition = CGPoint(x: point.x, y: point.y - Double(index) * size * 1.6)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: String(line), attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color])), context)
        }
    }

    static func picture(_ text: String, width: Int = 1200, height: Int = 400, size: Double = 40, paper: CGColor = white, ink: CGColor = black) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(paper)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        write(text, at: CGPoint(x: 60, y: Double(height) - 60 - size), size: size, context, ink)
        return context.makeImage()!
    }

    static func file(_ image: CGImage, _ type: UTType = .png, _ properties: [CFString: Any] = [:]) -> Data {
        let data = NSMutableData(), destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    static func pdf(_ pages: [String], also: (PDFDocument) -> Void = { _ in }) -> Data {
        let data = NSMutableData()
        var paper = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &paper, nil)!
        for page in pages {
            context.beginPDFPage(nil)
            write(page, at: CGPoint(x: 72, y: 700), size: 13, context)
            context.endPDFPage()
        }
        context.closePDF()
        let document = PDFDocument(data: data as Data)!
        also(document)
        return document.dataRepresentation()!
    }

    /// Written by hand, because PDFKit can't attach files.
    static func pdfWithAttachment(_ secret: String) -> Data {
        let text = "BT /F1 14 Tf 72 700 Td (Call Daniel Okafor at \\(312\\) 555-0148.) Tj ET"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R /Names << /EmbeddedFiles << /Names [(notes.txt) 6 0 R] >> >> >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            "<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /Filespec /F (notes.txt) /EF << /F 7 0 R >> >>",
            "<< /Type /EmbeddedFile /Length \(secret.utf8.count) >>\nstream\n\(secret)\nendstream",
        ]
        var file = "%PDF-1.7\n", places: [Int] = []
        for (index, object) in objects.enumerated() {
            places.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let start = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + places.map { String(format: "%010d 00000 n \n", $0) }.joined()
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        return Data(file.utf8)
    }
}
