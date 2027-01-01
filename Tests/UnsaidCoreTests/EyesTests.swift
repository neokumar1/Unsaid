import CoreGraphics
import Foundation
import TestPaper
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

    /// A 5K display, straight and as a photo held a little askew. Vision by itself misses every fourth of these numbers.
    /// Many of them lie where the pieces meet, and a digit that's lost there would make the number unknown to Unsaid.
    @Test(arguments: [0.0, 1]) func readsLargeScreenshots(_ tilt: Double) async throws {
        var numbers: [String] = [], lines: [String] = []
        for row in 0..<48 {
            // In one line, this is too much for Swift 6.3.
            let own = (row * 7..<row * 7 + 7).map { (index: Int) -> String in
                let first = 1000 + index * 37 % 9000, second = 1000 + index * 7919 % 9000
                return String(format: "%04d %04d", first, second)
            }
            lines.append(own.map { "Paid for the kitchen and the pipe with " + $0 }.joined(separator: " "))
            numbers += own
        }
        let words = try await Eyes.read(Paper.picture(lines.joined(separator: "\n"), width: 5120, height: 2880, size: 26, tilt: tilt))
        // macOS 26 sometimes leaves out the space in the middle. What counts is that no digit is lost.
        let digits = words.string.replacing(" ", with: ""), missed = numbers.filter { !digits.contains($0.replacing(" ", with: "")) }
        #expect(missed.count < 3, "\(missed)")
        #expect(abs(words.all.count - 48 * 7 * 10) < 40, "\(words.all.count)")
    }

    /// An address can be wider than the overlap of two pieces, and half of one isn't an address anymore.
    @Test func readsLongAddressesWhereThePiecesMeet() async throws {
        let people = ["daniel", "marta", "aiko", "priya", "tomasz"].flatMap { first in ["okafor", "lindqvist", "tanaka", "raman", "zielinski"].map { "\(first).\($0)@granitebay-partners-group.example" } }
        let lines = people.enumerated().map { String(repeating: "The kitchen is fine, ", count: 4) + String(repeating: "i", count: $0.offset * 2) + " " + $0.element + " and the pipe" }
        let words = try await Eyes.read(Paper.picture(lines.joined(separator: "\n"), width: 2880, height: 1800, size: 28))
        // Every macOS puts a space into some of them, and the mark covers the address all the same.
        let found = Detector.find(in: words.string).filter { $0.kind == .email }.map { words.text(in: $0.range).replacing(" ", with: "") }
        #expect(found.sorted() == people.sorted(), "\(words.string)")
    }

    /// Letters too large for the pieces, as in a photo of a sign, are read from the whole picture.
    @Test func readsLargeLettersInLargePictures() async throws {
        let words = try await Eyes.read(Paper.picture("daniel.okafor@example.com\n(312) 555-0148", width: 6000, height: 1600, size: 300))
        #expect(words.ranges(of: "daniel.okafor@example.com").count == 1 && words.ranges(of: "555-0148").count == 1, "\(words.string)")
    }
}
