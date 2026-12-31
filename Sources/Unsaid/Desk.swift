import AppKit
import Accessibility
import Observation
import UniformTypeIdentifiers
import UnsaidCore
import UnsaidPress

/// One window: the file in it, what was found, and what someone decided.
@Observable
final class Desk {
    enum Job: Equatable { case writing(Int), checking(Int) }

    /// What happened to a copy.
    struct Report: Identifiable {
        let id = UUID()
        var hidden: Int, elsewhere: [Check.Leak], leftBehind: [String], file: URL? = nil, finish: (() throws -> Void)? = nil
    }

    private(set) var source: Source?
    private(set) var name = ""
    private(set) var markup = Markup()
    private(set) var readings: [Int: Source.Reading] = [:]
    /// The page on screen, as a picture.
    private(set) var image: CGImage?
    private(set) var isReading = false
    private(set) var job: Job?
    /// Whether someone hid something and hasn't saved it.
    private(set) var isEdited = false
    var page = 0 { didSet { if page != oldValue { selection = nil; showPage() } } }
    var selection: Mark.ID?
    var report: Report?
    var problem: String?
    /// A locked PDF that waits for its password.
    var locked: (data: Data, name: String)?
    /// A short note that goes away by itself.
    private(set) var note: String?
    /// Changes when the page should scroll to the selected mark.
    private(set) var jumps = 0
    /// Changes when the search field should take the keyboard.
    var searches = 0
    /// Whether macOS is still preparing its text reader, which it does once for every new app.
    private(set) var isGettingReady = false

    @ObservationIgnored weak var undo: UndoManager?
    @ObservationIgnored private var lastStyle: ContinuousClock.Instant?
    @ObservationIgnored private var original: UTType?
    /// Marks that reading brought, in that order. Undo must not take away the ones that came later.
    @ObservationIgnored private var arrived: [Mark] = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var working: Task<Void, Never>?
    /// Counts the copies, because a cancelled one can still be ending when the next one begins.
    @ObservationIgnored private var copies = 0
    @ObservationIgnored private var showing: Task<Void, Never>?

    var isEmpty: Bool { source == nil }
    var pageCount: Int { source?.sizes.count ?? 0 }
    var isBusy: Bool { job != nil }
    var canSave: Bool { source != nil && !isReading && !isBusy }

    // MARK: Opening

    static let types: [UTType] = [.pdf, .image]

    func open(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { problem = "Unsaid couldn't open “\(url.lastPathComponent)”."; return }
        open(data, named: url.lastPathComponent)
    }

    func open(_ data: Data, named name: String, password: String? = nil) {
        do {
            let source = try Source(data: data, password: password)
            close()
            self.source = source
            self.name = name
            original = source.isPDF ? .pdf : UTType(filenameExtension: (name as NSString).pathExtension)
            showPage()
            read(source)
        } catch Source.Problem.locked {
            locked = (data, name)
        } catch Source.Problem.wrongPassword {
            locked = (data, name)
            problem = "That isn't the password for “\(name)”."
        } catch {
            problem = "“\(name)” isn't a picture or PDF that Unsaid can read. It may be damaged."
        }
    }

    /// Opens a picture, a PDF or a file from the clipboard, in this window or another one.
    func paste(from board: NSPasteboard = .general, otherwise newWindow: () -> Void) {
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first { Inbox.shared.open(in: self, otherwise: newWindow) { $0.open(url) }; return }
        for (type, name) in [(NSPasteboard.PasteboardType.pdf, "Pasted.pdf"), (.png, "Pasted.png"), (.tiff, "Pasted.png")] {
            if var data = board.data(forType: type) {
                // A TIFF on the clipboard can hold one picture in several sizes. Those aren't pages.
                let sizes = type == .tiff ? NSBitmapImageRep.imageReps(with: data) : []
                if sizes.count > 1, let largest = sizes.max(by: { $0.pixelsWide < $1.pixelsWide }) as? NSBitmapImageRep { data = largest.tiffRepresentation ?? data }
                Inbox.shared.open(in: self, otherwise: newWindow) { [data] in $0.open(data, named: name) }
                return
            }
        }
        problem = "There's no picture or PDF on the clipboard."
    }

    func close() {
        [reading, working, showing].forEach { $0?.cancel() }
        undo?.removeAllActions(withTarget: self)
        (source, image, markup, readings, arrived) = (nil, nil, Markup(look: markup.look), [:], [])
        (selection, report, job, isReading, isEdited, page) = (nil, nil, nil, false, false, 0)
    }

    private func showPage() {
        guard let source else { return }
        let page = page
        showing?.cancel()
        showing = Task {
            let image = try? await source.image(page: page)
            guard !Task.isCancelled else { return }
            self.image = image
            if image == nil { problem = "Page \(page + 1) can't be shown." }
        }
    }

    /// Reads every page, a few at a time.
    private func read(_ source: Source) {
        isReading = true
        isGettingReady = false
        Task {
            try? await Task.sleep(for: .seconds(5))
            if self.source === source, readings.isEmpty { isGettingReady = true }
        }
        reading = Task {
            var failed: [Int] = []
            await withTaskGroup(of: (Int, Source.Reading?).self) { group in
                var next = 0
                func add() {
                    guard next < source.sizes.count else { return }
                    let page = next
                    next += 1
                    group.addTask { (page, try? await source.read(page: page)) }
                }
                (0..<3).forEach { _ in add() }
                for await (page, reading) in group {
                    guard !Task.isCancelled else { group.cancelAll(); return }
                    if let reading { readings[page] = reading; isGettingReady = false; arrive(reading.marks) } else { failed.append(page + 1) }
                    add()
                }
            }
            guard !Task.isCancelled else { return }
            let names = markup.marks.filter { $0.kind == .name }.map(\.text), pages = readings
            // Many names on many pages take a while, and the window shouldn't wait for them.
            let named = await Task.detached { pages.keys.sorted().flatMap { Source.marks(naming: names, in: pages[$0]!) } }.value
            guard !Task.isCancelled else { return }
            arrive(named)
            // Without a reading there's no telling what's on the page, so nothing can be saved.
            guard failed.isEmpty else { close(); problem = "Unsaid couldn't read page \(failed.sorted().map(String.init).joined(separator: ", ")), so it can't say what's private there."; return }
            isReading = false
        }
    }

    private func arrive(_ marks: [Mark]) {
        arrived += marks
        marks.forEach { markup.add($0) }
        markup.sort()
    }

    // MARK: Changing

    /// Every change goes through here, so every change can be undone.
    func change(_ title: String, _ edit: (inout Markup) -> Void) {
        let before = (markup, arrived.count)
        edit(&markup)
        guard markup != before.0 else { return }
        isEdited = true
        // Pulling the strength slider is one change, not a hundred.
        let isSame = title == "Change Style" && lastStyle.map { $0.duration(to: .now) < .seconds(1) } == true && undo?.isUndoing == false && undo?.isRedoing == false
        lastStyle = title == "Change Style" ? .now : nil
        guard !isSame else { return }
        undo?.registerUndo(withTarget: self) { desk in MainActor.assumeIsolated { desk.restore(before, title) } }
        undo?.setActionName(title)
    }

    private func restore(_ state: (Markup, Int), _ title: String) {
        change(title) { markup in
            markup = state.0
            arrived[state.1...].forEach { markup.add($0) }
            markup.sort()
        }
        if let selection, markup[selection] == nil { self.selection = nil }
    }

    func toggle(_ id: Mark.ID) {
        guard let mark = markup.outcome.first(where: { $0.id == id }) else { return }
        // To show a detail, what lies over it has to go too.
        change(mark.isHidden ? "Show" : "Hide") { $0.setHidden(!mark.isHidden) { $0.id == id || mark.isHidden && $0.covers(mark) } }
    }

    func setHidden(_ isHidden: Bool, _ kind: Kind? = nil) {
        // To show a kind, the bars over it have to go too.
        let below = isHidden || kind == nil ? [] : markup.hidden.filter { $0.kind == kind }
        change(isHidden ? "Hide" : "Show") { $0.setHidden(isHidden) { mark in kind == nil || mark.kind == kind || mark.kind.isByHand && below.contains { mark.covers($0) } } }
    }

    func remove(_ id: Mark.ID) {
        change("Remove Mark") { $0[id] = nil }
        if selection == id { selection = nil }
    }

    /// Hides words wherever they are, and tells how many places that was.
    @discardableResult
    func hide(_ text: String, kind: Kind = .search) -> Int {
        let found = readings.keys.sorted().flatMap { Source.marks(saying: text, kind: kind, in: readings[$0]!) }
        change("Hide “\(text)”") { markup in
            for mark in found {
                if let known = markup.marks.firstIndex(where: { $0.covers(mark, entirely: true) }) { markup.marks[known].isHidden = true } else {
                    var mark = mark
                    mark.isHidden = true
                    markup.marks.append(mark)
                }
            }
            markup.sort()
        }
        return found.count
    }

    /// A bar drawn by hand is hidden right away: nobody draws one to look at it.
    func draw(_ box: CGRect) {
        let words = readings[page].map { reading in reading.seen.all.filter { box.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }.map { reading.seen.text(of: $0) }.joined(separator: " ") } ?? ""
        let mark = Mark(.drawn, words, page: page, boxes: [box], isHidden: true)
        change("Draw Bar") { $0.marks.append(mark); $0.sort() }
        selection = mark.id
    }

    func hideWord(at point: CGPoint) {
        guard let reading = readings[page], let word = reading.seen.all.first(where: { $0.box.contains(point) }) else { return }
        let mark = Mark(.drawn, reading.seen.text(of: word), page: page, boxes: [word.box], isHidden: true)
        change("Hide Word") { $0.marks.append(mark); $0.sort() }
        selection = mark.id
    }

    func move(_ id: Mark.ID, to boxes: [CGRect]) {
        change("Move Bar") { $0[id]?.boxes = boxes }
    }

    /// The look of the selected mark, or of everything when none is selected.
    var look: Look {
        get { selection.flatMap { markup[$0] }.map { markup.look(of: $0) } ?? markup.look }
        set {
            change("Change Style") { markup in
                if let selection { markup[selection]?.look = newValue } else {
                    markup.look = newValue
                    for index in markup.marks.indices { markup.marks[index].look = nil }
                }
            }
        }
    }

    func show(_ id: Mark.ID) {
        guard let mark = markup[id] else { return }
        page = mark.page
        selection = id
        jumps += 1
    }

    /// Goes to the next mark, and to the first one after the last.
    func step(_ by: Int) {
        guard !markup.marks.isEmpty else { return }
        let here = selection.flatMap { id in markup.marks.firstIndex { $0.id == id } }
        let start = here ?? markup.marks.firstIndex { $0.page >= page } ?? 0
        show(markup.marks[here == nil ? start : (start + by + markup.marks.count) % markup.marks.count].id)
    }

    // MARK: Saving

    /// A test replaces this with one that hides nothing.
    @ObservationIgnored var press: (Source, Markup, Export.Format, @escaping Export.Progress) async throws -> Data = { try await Export.copy(of: $0, $1, as: $2, progress: $3) }

    /// The name of the file could tell what the pages no longer say.
    var suggestedName: String {
        let title = (name as NSString).deletingPathExtension, plain = Words.plain(title), words = plain.split(separator: " ")
        let tells = markup.hidden.contains { Words.plain($0.text).split(separator: " ").contains { words.contains($0) || $0.count > 2 && plain.contains($0) } }
        return tells ? "Clean copy" : title + " clean"
    }
    /// A photo stays a photo, everything else keeps its sharp edges. Only a PDF has room for several pages.
    var savedTypes: [UTType] { source?.isPDF == true || pageCount > 1 ? [.pdf] : original == .jpeg || original == .heic ? [.jpeg, .png] : [.png, .jpeg] }

    func save(to url: URL) {
        let format: Export.Format = savedTypes == [.pdf] ? .pdf : UTType(filenameExtension: url.pathExtension) == .jpeg ? .jpeg : .png
        work { source, markup, tell in
            let data = try await self.press(source, markup, format) { page in tell(.writing(page)) }
            let check = try await Check.copy(data, against: markup) { page in tell(.checking(page)) }
            return (check, {
                try data.write(to: url, options: .atomic)
                // What counts is what's on the disk now.
                guard try Data(contentsOf: url) == data else { throw Export.Problem.failed }
            }, url)
        }
    }

    /// Puts the page on screen on the clipboard, as a picture.
    func copy(to board: NSPasteboard = .general) {
        let page = page
        work { source, markup, tell in
            tell(.writing(1))
            let image = try await Export.page(page, of: source, markup)
            tell(.checking(1))
            let check = try await Check.page(image, page, against: markup), data = try Export.encoded(image, as: .png)
            return (check, {
                board.clearContents()
                guard board.setData(data, forType: .png) else { throw Export.Problem.failed }
            }, nil)
        }
    }

    private typealias Work = @MainActor (Source, Markup, @escaping @Sendable (Job) -> Void) async throws -> (Check, () throws -> Void, URL?)

    /// Nothing leaves this window before it has been checked.
    private func work(_ body: @escaping Work) {
        guard canSave, let source else { return }
        job = .writing(0)
        copies += 1
        let copy = copies
        working = Task {
            defer { if copy == copies { job = nil } }
            do {
                let (check, finish, url) = try await body(source, markup) { job in Task { @MainActor in if self.job != nil, copy == self.copies { self.job = job } } }
                guard !Task.isCancelled else { return }
                if check.failed {
                    problem = check.leftovers.isEmpty
                        ? "Unsaid could still read \(check.leaks.filter(\.isUnderMark).count) of the hidden details in the copy, so it didn't save it. Try Ink, or make the bars a little bigger."
                        : "The copy still carried \(check.leftovers.formatted()), so Unsaid didn't save it."
                    return
                }
                var report = Report(hidden: check.hidden, elsewhere: check.elsewhere, leftBehind: source.extras, file: url)
                if check.elsewhere.isEmpty {
                    try finish()
                    left(as: url)
                } else {
                    report.finish = finish
                }
                if url == nil, check.elsewhere.isEmpty { tell("Copied. \(check.hidden) hidden, 0 readable.") } else { self.report = report }
            } catch {
                guard !Task.isCancelled else { return }
                problem = "The copy couldn't be saved. \(error is Export.Problem ? "Please try again." : error.localizedDescription)"
            }
        }
    }

    /// Saves although some words can still be read in other places.
    func finish(_ waiting: Report) {
        do {
            try waiting.finish?()
            left(as: waiting.file)
            report = nil
            if waiting.file == nil { tell("Copied.") } else { report = Report(hidden: waiting.hidden, elsewhere: waiting.elsewhere, leftBehind: waiting.leftBehind, file: waiting.file) }
        } catch { problem = "The copy couldn't be saved. \(error.localizedDescription)" }
    }

    /// One page on the clipboard isn't the whole document.
    private func left(as file: URL?) { if file != nil || pageCount == 1 { isEdited = false } }

    func cancel() { working?.cancel(); job = nil }

    func tell(_ text: String) {
        note = text
        AccessibilityNotification.Announcement(text).post()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if note == text { note = nil }
        }
    }
}
