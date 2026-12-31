import CoreGraphics
import Testing
import UnsaidCore

@Suite(.serialized) struct EyesTests {
    /// Vision by itself leaves out most of these: small lines, and all the long ones at once.
    @Test(arguments: [(22.0, false), (32, false), (32, true)]) func readsEveryLine(_ size: Double, _ isDark: Bool) async throws {
        let lines = ["Notes from the visit, scanned", "Visited by: Daniel Okafor, December 1, 2026", "Name: Marta Lindqvist", "Ms. Lindqvist showed me the kitchen, and the pipe under the sink.",
                     "The router in the cupboard still works. Its address is 192.168.4.27.", "Priya Raman", "Write to tomasz.z@example.net, not to her.", "Aiko Tanaka, 14 Birch Lane, Salem, OR 97301",
                     "She can be reached at (312) 555-0191.", "turned it off at about 11 pm", "Total 1,204.50"]
        let page = Paper.picture(lines.joined(separator: "\n\n"), width: 1700, height: 2200, size: size, paper: isDark ? CGColor(gray: 0.1, alpha: 1) : Paper.white, ink: isDark ? Paper.white : Paper.black)
        let words = try await Eyes.read(page)
        // It may misread a letter here and there, but it has to see every line.
        for line in lines {
            let parts = line.split(separator: " ").map(String.init)
            #expect(parts.count { words.ranges(of: $0).isEmpty } <= 1, "\(line) in \(words.string)")
        }
    }

    /// A long screenshot is read in pieces. Nothing may get lost or come twice where they meet.
    @Test func readsLongScreenshots() async throws {
        let lines = (1...90).map { "Message \($0 + 100) from Daniel" }
        let words = try await Eyes.read(Paper.picture(lines.joined(separator: "\n"), width: 1200, height: 90 * 64 + 160, size: 40))
        for line in lines { #expect(words.ranges(of: line).count == 1, "\(line) in \(words.string.suffix(700))") }
    }
}
