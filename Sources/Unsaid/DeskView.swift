import SwiftUI
import UniformTypeIdentifiers

/// One window.
struct DeskView: View {
    @State private var desk = Desk()
    @State private var isTargeted = false
    @State private var password = ""
    @State private var asksAbout: Way?
    @State private var window: NSWindow?
    /// SwiftUI may keep the view of a window that's gone, and a file must not open there.
    @State private var isClosed = false
    @Environment(\.undoManager) private var undo
    @Environment(\.openWindow) private var openWindow

    /// The two ways out of the window.
    private enum Way { case save, copy }

    var body: some View {
        opening
            .sheet(isPresented: .constant(desk.job != nil)) { if let job = desk.job { JobView(desk: desk, job: job) } }
            .sheet(item: Bindable(desk).report) { ReportView(desk: desk, report: $0) }
            .alert(desk.problem ?? "", isPresented: Binding { desk.problem != nil && desk.locked == nil } set: { if !$0 { desk.problem = nil } }) {}
            .alert("“\(desk.locked?.name ?? "")” is locked", isPresented: Binding { desk.locked != nil } set: { if !$0 { desk.locked = nil } }) {
                SecureField("Password", text: $password)
                Button("Open") { unlock() }
                Button("Cancel", role: .cancel) { password = ""; desk.locked = nil; desk.problem = nil }
            } message: { Text(desk.problem ?? "Type its password. The copy you save will have none.") }
            .confirmationDialog("\(desk.markup.waiting.count) \(desk.markup.waiting.count == 1 ? "detail is" : "details are") still yellow", isPresented: Binding { asksAbout != nil } set: { if !$0 { asksAbout = nil } }, presenting: asksAbout) { way in
                Button("Hide All") { desk.setHidden(true); go(way) }
                Button("Leave Them Readable") { go(way) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("Yellow marks aren't hidden. Everyone can read them in the copy.") }
            .dismissalConfirmationDialog("Close without saving a clean copy?", shouldPresent: desk.isEdited) { Button("Close", role: .destructive) {} } message: { Text("Unsaid doesn't keep your marks. The original stays as it is.") }
    }

    /// The window and the ways into it.
    private var opening: some View {
        content
            .frame(minWidth: 780, minHeight: 540)
            .background { WindowFinder { window = $0 }.onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification), perform: closed) }
            .navigationTitle(desk.isEmpty ? "Unsaid" : desk.name)
            .navigationSubtitle(desk.pageCount > 1 ? "Page \(desk.page + 1) of \(desk.pageCount)" : "")
            .toolbar { if !desk.isEmpty { tools } }
            .onDrop(of: [.fileURL, .pdf, .image], isTargeted: $isTargeted) { drop($0) }
            .focusedSceneValue(\.desk, desk)
            .focusedSceneValue(\.actions, actions)
            // A file from Finder goes to an empty window, and gets a new one only if there's none.
            .handlesExternalEvents(preferring: desk.isEmpty ? ["*"] : [], allowing: desk.isEmpty ? ["*"] : [])
            .onAppear { (desk.undo, isClosed) = (undo, false); claim() }
            .onChange(of: undo) { desk.undo = undo }
            .onChange(of: Inbox.shared.waiting.count) { claim() }
    }

    private var actions: Actions { Actions(choose: choose, paste: paste, save: { leave(.save) }, copy: { leave(.copy) }) }

    @ViewBuilder private var content: some View {
        if desk.isEmpty { Poster(isTargeted: isTargeted, choose: choose, paste: paste) } else {
            HStack(spacing: 0) {
                if desk.pageCount > 1 { PageList(desk: desk); Divider() }
                PageView(desk: desk)
                    .overlay(alignment: .bottom) { if let note = desk.note { Note(text: note) } }
                    .animation(.smooth(duration: 0.2), value: desk.note)
                    .overlay { if isTargeted { Rectangle().strokeBorder(Theme.highlighter, lineWidth: 6) } }
                Divider()
                Panel(desk: desk, save: { leave(.save) }, copy: { leave(.copy) }).frame(width: 300).background(Theme.paper)
            }
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItemGroup {
            Button("Previous Mark", systemImage: "chevron.up") { desk.step(-1) }.help("Previous mark (⇧Tab)")
            Button("Next Mark", systemImage: "chevron.down") { desk.step(1) }.help("Next mark (Tab)")
        }
    }

    // MARK: In

    /// Files from Finder and the Dock wait here for an empty window.
    private func claim() {
        guard !isClosed, desk.isEmpty, let item = Inbox.shared.take() else { return }
        item(desk)
    }

    private func open(_ item: @escaping Inbox.Item) { Inbox.shared.open(in: desk, otherwise: { openWindow(id: "desk") }, item) }
    private func paste() { desk.paste { openWindow(id: "desk") } }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Desk.types
        panel.allowsMultipleSelection = true
        guard let window else { return }
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK { panel.urls.forEach { url in open { $0.open(url) } } }
        }
    }

    private func drop(_ items: [NSItemProvider]) -> Bool {
        for item in items {
            if item.canLoadObject(ofClass: URL.self), item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = item.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in open { $0.open(url) } } } }
            } else if let type = [UTType.pdf, .png, .jpeg, .tiff, .image].first(where: { item.hasItemConformingToTypeIdentifier($0.identifier) }) {
                let name = item.suggestedName ?? (type == .pdf ? "Dropped.pdf" : "Dropped.png")
                _ = item.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in if let data { Task { @MainActor in open { $0.open(data, named: name) } } } }
            }
        }
        return true
    }

    private func unlock() {
        guard let locked = desk.locked else { return }
        let typed = password
        (password, desk.locked, desk.problem) = ("", nil, nil)
        // The alert has to be gone before it can come back.
        Task { open { $0.open(locked.data, named: locked.name, password: typed) } }
    }

    // MARK: Out

    /// Nobody waits for the rest of a long document in a window that's gone.
    private func closed(_ note: Notification) { if let window, note.object as? NSWindow === window { isClosed = true; desk.close() } }

    private func leave(_ way: Way) {
        guard desk.canSave else { return }
        let waiting = way == .save ? desk.markup.waiting : desk.markup.waiting.filter { $0.page == desk.page }
        if waiting.isEmpty { go(way) } else { asksAbout = way }
    }

    private func go(_ way: Way) {
        guard way == .save else { desk.copy(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = desk.savedTypes
        panel.showsContentTypes = desk.savedTypes.count > 1
        panel.nameFieldStringValue = desk.suggestedName
        panel.message = "The original stays as it is."
        // On the window it belongs to, where it waits until the question before it is gone.
        guard let window else { return }
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK, let url = panel.url { desk.save(to: url) }
        }
    }
}

/// Tells which window a view is in, for the panels that belong on it.
private struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    func makeNSView(context: Context) -> Finder { Finder(found) }
    func updateNSView(_ view: Finder, context: Context) {}

    final class Finder: NSView {
        private let found: (NSWindow?) -> Void
        init(_ found: @escaping (NSWindow?) -> Void) { self.found = found; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI is still busy with this view.
            Task { found(window) }
        }
    }
}

/// Every page by its number, with its bars: yellow for what waits, ink for what's hidden.
private struct PageList: View {
    let desk: Desk

    var body: some View {
        let marks = desk.markup.outcome
        ScrollViewReader { list in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(0..<desk.pageCount, id: \.self) { page in
                        Button { desk.page = page } label: { Row(page: page, size: desk.source?.sizes[page] ?? .zero, marks: marks.filter { $0.page == page }, isChosen: desk.page == page) }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 16)
            }
            .onChange(of: desk.page) { withAnimation(.smooth(duration: 0.2)) { list.scrollTo(desk.page) } }
        }
        .frame(width: 92)
        .background(Theme.paper)
    }

    private struct Row: View {
        let page: Int, size: CGSize, marks: [UnsaidMark], isChosen: Bool

        var body: some View {
            VStack(spacing: 5) {
                Canvas { context, area in
                    context.fill(Path(CGRect(origin: .zero, size: area)), with: .color(.white))
                    for mark in marks {
                        for box in mark.boxes {
                            let place = CGRect(x: box.minX * area.width, y: box.minY * area.height, width: max(3, box.width * area.width), height: max(2, box.height * area.height))
                            context.fill(Path(place), with: .color(mark.isHidden ? .black : Theme.highlighter))
                        }
                    }
                }
                .frame(width: 56, height: 56 * min(2, max(0.4, size.height / max(1, size.width))))
                .overlay { Rectangle().strokeBorder(isChosen ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(.tertiary), lineWidth: isChosen ? 2 : 1) }
                Text("\(page + 1)").font(.callout).fontWeight(isChosen ? .bold : .regular).monospacedDigit().foregroundStyle(isChosen ? Theme.ink : .secondary)
            }
            .contentShape(.rect)
            .accessibilityElement()
            .accessibilityLabel("Page \(page + 1)")
            .accessibilityValue("\(marks.count(where: \.isHidden)) of \(marks.count) hidden")
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }
}

private struct Note: View {
    let text: String

    var body: some View {
        Text(text).fontWeight(.semibold).foregroundStyle(Theme.paper).padding(.horizontal, 16).padding(.vertical, 9).background(Theme.ink).padding(24).transition(.opacity)
    }
}
