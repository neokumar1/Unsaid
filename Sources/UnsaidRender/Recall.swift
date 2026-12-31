import AppKit
import UnsaidCore

/// Counts how many words the text reader misses on made-up pages, where every word is known.
@MainActor func recall() async throws {
    let lines = ["Notes from the visit, scanned", "Visited by: Daniel Okafor, December 1, 2026", "She can be reached at (312) 555-0191.", "Name: Marta Lindqvist", "Card 4242 4242 4242 4242", "Priya Raman", "The router in the cupboard still works. Its address is 192.168.4.27.", "Ms. Lindqvist showed me the kitchen, and the pipe under the sink.", "Write to tomasz.z@example.net, not to her.", "Aiko Tanaka, 14 Birch Lane, Salem, OR 97301", "turned it off at about 11 pm", "SSN 521-44-7093", "Total 1,204.50", "Luis"]
    let fonts = ["Helvetica", "Times New Roman", "Courier New", "AmericanTypewriter", "Georgia", "Menlo", "Bradley Hand", "Helvetica-Bold"]
    struct Page { var name: String, image: CGImage, words: [String] }
    var pages: [Page] = []
    for (i, font) in fonts.enumerated() {
        for (j, size) in [22.0, 32, 52].enumerated() {
            let dark = (i + j) % 3 == 2, shot = j == 2, w = shot ? 1600 : 1700, h = shot ? 1100 : 2200
            let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.setFillColor(dark ? CGColor(gray: 0.1, alpha: 1) : CGColor(srgbRed: 0.97, green: 0.96, blue: 0.93, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            if i % 2 == 1 { c.rotate(by: 0.006) }
            var y = Double(h) - 160, words: [String] = []
            for k in 0..<lines.count {
                let line = lines[(k * 5 + i * 3 + j) % lines.count], gap = k % 3 == 2 ? 3.2 : 1.6
                guard y > 80 else { break }
                if NSAttributedString(string: line, attributes: [.font: NSFont(name: font, size: size) ?? .systemFont(ofSize: size)]).size().width > Double(w) - 200 { continue }
                c.textPosition = CGPoint(x: 150, y: y)
                CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: NSFont(name: font, size: size) ?? .systemFont(ofSize: size), .init(kCTForegroundColorAttributeName as String): CGColor(gray: dark ? 0.92 : 0.1, alpha: 1)])), c)
                words += line.split(separator: " ").map(String.init); y -= size * gap
            }
            pages.append(Page(name: "\(font) \(Int(size))\(dark ? " dark" : "")", image: c.makeImage()!, words: words))
        }
    }
    func plain(_ s: some StringProtocol) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    func missed(_ page: Page, _ read: [String]) -> [String] { var left = read.map(plain); return page.words.filter { w in if let i = left.firstIndex(of: plain(w)) { left.remove(at: i); return false }; return true } }

    var lost = 0, all = 0
    let start = ContinuousClock.now
    for page in pages {
        let read = try await Eyes.read(page.image), words = read.all.map { read.text(of: $0) }, gone = missed(page, words)
        (lost, all) = (lost + gone.count, all + page.words.count)
        if !gone.isEmpty { print("  \(page.name): \(gone.joined(separator: " "))") }
    }
    print("\(lost) of \(all) words wrong or missed on \(pages.count) pages, \((ContinuousClock.now - start) / pages.count) a page")
}
