import AppKit
import TestPaper
import Testing
import UniformTypeIdentifiers
@testable import Unsaid
import UnsaidCore
import UnsaidPress

private let secret = "Call Daniel Okafor at (312) 555-0148\nor write to daniel.okafor@example.com"

@MainActor @Suite(.serialized) struct DeskTests {
    private let folder = URL.temporaryDirectory.appending(path: "Unsaid tests \(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    /// Waits for reading, writing and checking. The first time takes as long as macOS needs to prepare its text reader.
    private func wait(for desk: Desk, until isDone: (Desk) -> Bool) async throws {
        let start = ContinuousClock.now
        while !isDone(desk) {
            try #require(ContinuousClock.now - start < .seconds(240), "took too long")
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func opened(_ data: Data, _ name: String = "Letter.pdf") async throws -> Desk {
        let desk = Desk()
        desk.open(data, named: name)
        try await wait(for: desk) { !$0.isReading }
        try #require(desk.problem == nil)
        return desk
    }

    @Test func everythingStartsYellowAndCanBeUndone() async throws {
        let desk = try await opened(Paper.pdf([secret, "Daniel was here. (503) 555-0172"])), undo = UndoManager()
        undo.groupsByEvent = false
        desk.undo = undo
        func step(_ change: () -> Void) { undo.beginUndoGrouping(); change(); undo.endUndoGrouping() }
        #expect(desk.markup.marks.count == 5 && desk.markup.hidden.isEmpty && !desk.isEdited)

        step { desk.setHidden(true, .phone) }
        #expect(desk.markup.hidden.count == 2 && desk.isEdited)
        step { desk.hide("write to") }
        #expect(desk.markup.marks.count == 6 && desk.markup.hidden.count == 3)
        step { desk.draw(CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.1)) }
        #expect(desk.markup.marks.last { $0.kind == .drawn }?.isHidden == true)
        let drawn = try #require(desk.selection)
        step { desk.move(drawn, to: [CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.1)]) }
        #expect(desk.markup[drawn]?.frame.minX == 0.1)
        undo.undo()
        #expect(desk.markup[drawn]?.frame.minX == 0.5)
        undo.undo()
        #expect(desk.markup[drawn] == nil && desk.selection == nil)
        undo.undo()
        undo.undo()
        #expect(desk.markup.marks.count == 5 && desk.markup.hidden.isEmpty)
        undo.redo()
        #expect(desk.markup.hidden.count == 2)
    }

    @Test func aLookForOneMarkOrForAll() async throws {
        let desk = try await opened(Paper.pdf([secret])), first = desk.markup.marks[0].id
        desk.selection = first
        desk.look.style = .blur
        #expect(desk.markup.look(of: desk.markup.marks[0]).style == .blur && desk.markup.look(of: desk.markup.marks[1]).style == .ink)
        desk.selection = nil
        desk.look.style = .label
        #expect(desk.markup.marks.allSatisfy { desk.markup.look(of: $0).style == .label })
    }

    @Test func savesACheckedCopy() async throws {
        let desk = try await opened(Paper.pdf([secret])), file = folder.appending(path: "clean.pdf")
        desk.setHidden(true)
        desk.save(to: file)
        try await wait(for: desk) { $0.job == nil }
        #expect(desk.problem == nil && desk.report?.hidden == 3 && desk.report?.elsewhere.isEmpty == true && !desk.isEdited)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    /// The promise of this app: a copy that still says what was hidden never becomes a file.
    @Test func aBrokenCopyIsNeverSaved() async throws {
        let desk = try await opened(Paper.pdf([secret])), file = folder.appending(path: "broken.pdf")
        desk.press = { source, markup, format, progress in
            var nothing = markup
            nothing.setHidden(false)
            return try await Export.copy(of: source, nothing, as: format, progress: progress)
        }
        desk.setHidden(true)
        desk.save(to: file)
        try await wait(for: desk) { $0.job == nil }
        #expect(desk.problem?.contains("didn't save") == true && desk.report == nil && desk.isEdited)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    /// An old file with the same name stays as it was, too.
    @Test func aBrokenCopyDoesNotReplaceAFile() async throws {
        let desk = try await opened(Paper.pdf([secret])), file = folder.appending(path: "old.pdf")
        try Data("old".utf8).write(to: file)
        desk.press = { _, _, _, _ in Paper.pdf([secret]) }
        desk.setHidden(true)
        desk.save(to: file)
        try await wait(for: desk) { $0.job == nil }
        #expect(desk.problem != nil && (try? Data(contentsOf: file)) == Data("old".utf8))
    }

    @Test func asksWhenTheSameWordsAreSomewhereElse() async throws {
        let desk = try await opened(Paper.pdf([secret, "(312) 555-0148 again"])), file = folder.appending(path: "elsewhere.pdf")
        let phone = try #require(desk.markup.marks.first { $0.kind == .phone && $0.page == 0 })
        desk.toggle(phone.id)
        desk.save(to: file)
        try await wait(for: desk) { $0.job == nil }
        let report = try #require(desk.report)
        #expect(report.elsewhere.map(\.page) == [1] && report.finish != nil && !FileManager.default.fileExists(atPath: file.path))
        desk.finish(report)
        #expect(FileManager.default.fileExists(atPath: file.path) && desk.report?.finish == nil)
    }

    @Test func copiesACheckedPage() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let desk = try await opened(Paper.pdf(["Nothing here", secret]))
        desk.page = 1
        desk.setHidden(true)
        desk.copy(to: board)
        try await wait(for: desk) { $0.job == nil }
        #expect(desk.problem == nil && desk.note?.contains("3 hidden, 0 readable") == true)
        let copied = try await opened(try #require(board.data(forType: .png)), "Copied.png")
        #expect(copied.markup.marks.isEmpty)
        #expect(copied.readings[0]?.seen.ranges(of: "or write to").count == 1)
    }

    @Test func explainsWhatItCannotOpen() {
        let desk = Desk()
        desk.open(Data("hello".utf8), named: "Notes.pdf")
        #expect(desk.isEmpty && desk.problem?.contains("Notes.pdf") == true)
        desk.open(folder.appending(path: "nowhere.pdf"))
        #expect(desk.isEmpty && desk.problem?.contains("nowhere.pdf") == true)
    }

    @Test func pastesPicturesAndFiles() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let desk = Desk()
        desk.paste(from: board) { Issue.record("An empty window is enough.") }
        #expect(desk.problem != nil && desk.isEmpty)
        board.clearContents()
        board.setData(Paper.file(Paper.picture(secret)), forType: .png)
        desk.problem = nil
        desk.paste(from: board) { Issue.record("An empty window is enough.") }
        try await wait(for: desk) { !$0.isReading }
        #expect(desk.markup.marks.count == 3 && desk.savedTypes == [.png, .jpeg])

        // The next one needs a window of its own, and this one keeps its marks.
        desk.setHidden(true)
        var windows = 0
        desk.paste(from: board) { windows += 1 }
        #expect(windows == 1 && desk.markup.hidden.count == 3 && desk.isEdited)
        let other = Desk()
        let item = try #require(Inbox.shared.take())
        item(other)
        #expect(!other.isEmpty && Inbox.shared.waiting.isEmpty)
        other.close()
    }

    /// Whoever draws a bar before everything has been read may take it away again, and then the details have to be there.
    @Test func aBarDrawnWhileReadingHidesNoDetailFromUnsaid() async throws {
        let desk = Desk(), undo = UndoManager()
        undo.groupsByEvent = false
        desk.undo = undo
        desk.open(Paper.pdf([secret]), named: "Letter.pdf")
        undo.beginUndoGrouping()
        desk.draw(CGRect(x: 0, y: 0, width: 1, height: 0.5))
        undo.endUndoGrouping()
        #expect(desk.isReading && desk.markup.marks.count == 1)
        try await wait(for: desk) { !$0.isReading }
        #expect(desk.markup.hidden.count == 4 && desk.markup.waiting.isEmpty)
        undo.undo()
        #expect(desk.markup.waiting.count == 3 && desk.markup.hidden.isEmpty)
    }

    @Test func detailsComeAndGoWithTheBarOverThem() async throws {
        let desk = try await opened(Paper.pdf([secret]))
        desk.draw(CGRect(x: 0, y: 0, width: 1, height: 0.5))
        let bar = try #require(desk.selection), detail = try #require(desk.markup.marks.first { $0.kind == .phone }).id
        #expect(desk.markup.waiting.isEmpty)
        // Showing a detail takes off what lies over it.
        desk.toggle(detail)
        #expect(desk.markup[bar]?.isHidden == false && desk.markup.waiting.count == 4)
        desk.toggle(bar)
        #expect(desk.markup.waiting.isEmpty)
        // So does showing its whole kind.
        desk.setHidden(false, .name)
        #expect(desk.markup[bar]?.isHidden == false && desk.markup.waiting.count == 4)
        desk.remove(bar)
        #expect(desk.markup.waiting.count == 3)
        // The same with a word someone searched for.
        desk.hide("Call Daniel Okafor at")
        #expect(desk.markup.marks.count == 4 && desk.markup.hidden.count == 2)
    }

    /// What's seen on screen has to be what's in the copy.
    @Test func aBarLiesOverTheDetailsBelowIt() async throws {
        let desk = try await opened(Paper.pdf([secret])), sheet = Sheet(desk: desk)
        sheet.image = Paper.picture("", width: 600, height: 800)
        let window = NSWindow(contentRect: sheet.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = sheet
        /// How high each mark lies, from the smallest to the largest.
        func heights() -> [Double] {
            sheet.show(desk.markup, page: 0, selection: nil)
            let bars = sheet.layer!.sublayers!.filter { $0.zPosition >= 0 && $0.zPosition < 2 }
            return bars.sorted { $0.frame.height < $1.frame.height }.map { Double($0.zPosition) }
        }
        func click(_ point: CGPoint) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: sheet.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                type == .leftMouseDown ? sheet.mouseDown(with: event) : sheet.mouseUp(with: event)
            }
        }
        let detail = try #require(desk.markup.marks.first { $0.kind == .phone })
        desk.draw(CGRect(x: 0, y: 0, width: 1, height: 0.5))
        let bar = try #require(desk.selection)
        #expect(heights().count == 4 && heights().dropLast().allSatisfy { $0 < heights().last! })
        // A yellow bar hides nothing, so the details lie on it.
        let middle = CGPoint(x: detail.frame.midX * 600, y: detail.frame.midY * 800)
        click(middle)
        #expect(desk.markup[bar]?.isHidden == false && heights().dropLast().allSatisfy { $0 > heights().last! })
        click(middle)
        #expect(desk.markup[bar]?.isHidden == false && desk.markup[detail.id]?.isHidden == true)
    }

    /// A form says where a name ends, a sentence doesn't always.
    @Test func aNameIsMarkedAsAWholeOnEveryPage() async throws {
        let desk = try await opened(Paper.pdf(["Name: Juan Carlos Garcia Lopez", "Yesterday Juan Carlos Garcia Lopez came by."]))
        #expect(desk.markup.marks.map(\.text) == ["Juan Carlos Garcia Lopez", "Juan Carlos Garcia Lopez"])
    }

    /// macOS sees "Ana Lindqvist" on page 1 and "Lindqvist Baker" on page 2. Together they are the name on page 1.
    @Test func halvesOfANameLeaveNothingReadable() async throws {
        let desk = try await opened(Paper.pdf(["Ana Lindqvist Baker", "Dear Ms. Lindqvist Baker,"]))
        desk.setHidden(true)
        let copy = try await Source(data: Export.copy(of: desk.source!, desk.markup, as: .pdf)).words(page: 0)
        #expect(!copy.written.string.contains("Ana") && !copy.seen.string.contains("Ana") && !copy.seen.string.contains("Baker"), "\(desk.markup.marks.map(\.text)), \(copy.seen.string)")
    }

    /// Undoing brings back the marks from before, but not what reading didn't know yet.
    @Test func undoKeepsWhatReadingFoundLater() async throws {
        let desk = Desk(), undo = UndoManager()
        undo.groupsByEvent = false
        desk.undo = undo
        desk.open(Paper.pdf(["Ana Lindqvist Baker\nCall (312) 555-0148."] + Array(repeating: "Nothing here", count: 6) + ["Name: Ana Lindqvist Baker"]), named: "Letter.pdf")
        try await wait(for: desk) { $0.readings[0] != nil }
        try #require(desk.isReading)
        undo.beginUndoGrouping()
        desk.setHidden(true, .phone)
        undo.endUndoGrouping()
        try await wait(for: desk) { !$0.isReading }
        let before = desk.markup.marks.map(\.text)
        undo.undo()
        #expect(desk.markup.marks.map(\.text) == before && before.first == "Ana Lindqvist Baker" && desk.markup.hidden.isEmpty, "\(before), then \(desk.markup.marks.map(\.text))")
    }

    /// One picture in two sizes, the way apps copy it. That's not two pages.
    @Test func aPastedPictureIsOnePage() async throws {
        let picture = NSImage(size: NSSize(width: 600, height: 200)), board = NSPasteboard.withUniqueName(), desk = Desk()
        defer { board.releaseGlobally() }
        for scale in [1, 2] {
            let size = NSBitmapImageRep(cgImage: Paper.picture(secret, width: 600 * scale, height: 200 * scale, size: 20 * Double(scale)))
            size.size = picture.size
            picture.addRepresentation(size)
        }
        board.clearContents()
        board.writeObjects([picture])
        desk.paste(from: board) { Issue.record("An empty window is enough.") }
        #expect(desk.source?.sizes == [CGSize(width: 1200, height: 400)] && desk.savedTypes == [.png, .jpeg])
        desk.close()
    }

    /// One page on the clipboard isn't the whole document.
    @Test func copyingOnePageOfManyLeavesWorkToSave() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for (pages, isLeft) in [([secret, "Nothing here"], true), ([secret], false)] {
            let desk = try await opened(Paper.pdf(pages))
            desk.setHidden(true)
            desk.copy(to: board)
            try await wait(for: desk) { $0.job == nil }
            #expect(desk.note?.contains("0 readable") == true && desk.isEdited == isLeft)
        }
    }

    /// The end of a cancelled copy must not unlock the window while the next one is made.
    @Test func aCancelledCopyLeavesTheNextOneAlone() async throws {
        let desk = try await opened(Paper.pdf([secret])), file = folder.appending(path: "second.pdf")
        var first: CheckedContinuation<Void, Never>?
        desk.press = { source, markup, format, progress in
            await withCheckedContinuation { first = $0 }
            progress(1)
            throw Export.Problem.failed
        }
        desk.setHidden(true)
        desk.save(to: folder.appending(path: "first.pdf"))
        try await wait(for: desk) { _ in first != nil }
        desk.cancel()
        var second: CheckedContinuation<Void, Never>?
        desk.press = { source, markup, format, progress in
            await withCheckedContinuation { second = $0 }
            return try await Export.copy(of: source, markup, as: format, progress: progress)
        }
        desk.save(to: file)
        try await wait(for: desk) { _ in second != nil }
        first?.resume()
        try await Task.sleep(for: .milliseconds(200))
        #expect(desk.job == .writing(0) && !desk.canSave && desk.problem == nil)
        second?.resume()
        try await wait(for: desk) { $0.job == nil }
        #expect(desk.report?.hidden == 3 && (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["second.pdf"])
    }

    @Test(arguments: [("Kitchen.pdf", "Kitchen clean"), ("Okafor lease.pdf", "Clean copy"), ("daniel_okafor.pdf", "Clean copy"), ("DanielOkaforLease.pdf", "Clean copy"), ("Call 312 555 0148.pdf", "Clean copy")])
    func theFileNameTellsNothingHidden(_ name: String, _ expected: String) async throws {
        let desk = try await opened(Paper.pdf([secret]), name)
        #expect(desk.suggestedName == (name as NSString).deletingPathExtension + " clean")
        desk.setHidden(true)
        #expect(desk.suggestedName == expected)
    }

    /// Every page of a scanned TIFF, so it has to be a PDF.
    @Test func aPictureWithSeveralPagesIsSavedAsAPDF() async throws {
        let data = NSMutableData(), tiff = CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 2, nil)!
        for text in [secret, "Page two"] { CGImageDestinationAddImage(tiff, Paper.picture(text), nil) }
        CGImageDestinationFinalize(tiff)
        let desk = try await opened(data as Data, "Scan.tiff"), file = folder.appending(path: "scan.pdf")
        #expect(desk.savedTypes == [.pdf])
        desk.setHidden(true)
        desk.save(to: file)
        try await wait(for: desk) { $0.job == nil }
        let saved = try Source(data: Data(contentsOf: file))
        #expect(desk.report?.hidden == 3 && saved.sizes.count == 2)
    }
}
