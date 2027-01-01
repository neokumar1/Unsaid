import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UnsaidCore

/// Opens a finished copy like a stranger would, and tries to read what was hidden.
public struct Check: Sendable {
    /// Something that can still be read.
    public struct Leak: Sendable, Equatable {
        public var text: String, kind: Kind, page: Int
        /// Whether it's under a mark. Then covering it failed. Otherwise it's written in another place too.
        public var isUnderMark: Bool
        public var boxes: [CGRect]
    }

    public var hidden = 0
    public var leaks: [Leak] = []
    /// What a copy should never carry, such as comments or a location.
    public var leftovers: [String] = []

    public var failed: Bool { !leftovers.isEmpty || leaks.contains(where: \.isUnderMark) }
    /// Hidden once, but written somewhere else too.
    public var elsewhere: [Leak] { leaks.filter { !$0.isUnderMark } }

    public static func copy(_ data: Data, against markup: Markup, progress: Export.Progress = { _ in }) async throws -> Check {
        let source = try Source(data: data)
        var check = Check(hidden: markup.hidden.count, leftovers: source.extras)
        for page in source.sizes.indices {
            try Task.checkCancellation()
            // Read like a new file: what can be seen, and what the file says it says.
            let reading = try await source.words(page: page)
            check.look(at: reading, markup)
            progress(page + 1)
        }
        return check
    }

    /// Checks a single covered page that never becomes a file, for the clipboard.
    public static func page(_ image: CGImage, _ page: Int, against markup: Markup) async throws -> Check {
        var check = Check(hidden: markup.hidden.filter { $0.page == page }.count)
        check.look(at: Source.Reading(page: page, image: image, seen: try await Eyes.read(image)), markup)
        return check
    }

    private mutating func look(at reading: Source.Reading, _ markup: Markup) {
        var done: Set<String> = []
        let hidden = markup.hidden
        for mark in hidden where mark.kind != .face {
            // In front of an address there can be the end of a sentence. Elsewhere the address stands without it.
            let text = mark.kind == .email ? mark.text.replacing(/^[^\s@]+ (?=[^\s@(])/, with: "") : mark.text
            // Two letters say too little to look for them everywhere, unless they're somebody's name.
            let plain = Words.plain(text)
            guard mark.kind == .name || plain.filter({ $0 != " " }).count > 2, done.insert(plain).inserted else { continue }
            for found in Source.marks(saying: text, kind: mark.kind, in: reading, invisibleToo: true) {
                let below = hidden.contains { $0.page == reading.page && $0.covers(found) }
                leaks.append(Leak(text: text, kind: mark.kind, page: reading.page, isUnderMark: below, boxes: found.boxes))
            }
        }
    }
}
