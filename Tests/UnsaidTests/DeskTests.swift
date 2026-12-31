import AppKit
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
        desk.paste(from: board)
        #expect(desk.problem != nil && desk.isEmpty)
        board.clearContents()
        board.setData(Paper.file(Paper.picture(secret)), forType: .png)
        desk.problem = nil
        desk.paste(from: board)
        try await wait(for: desk) { !$0.isReading }
        #expect(desk.markup.marks.count == 3 && desk.savedTypes == [.png, .jpeg])
    }
}
