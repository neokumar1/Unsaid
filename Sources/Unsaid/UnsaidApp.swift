import SwiftUI
import UnsaidCore

/// SwiftUI has a mark of its own kind in charts, so views use this name.
typealias UnsaidMark = UnsaidCore.Mark

@main
struct UnsaidApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup("Unsaid", id: "desk") { DeskView() }
            .defaultSize(width: 1180, height: 800)
            .windowToolbarStyle(.unified(showsTitle: true))
            .restorationBehavior(.disabled)
            .commands { Menus() }
        Settings { SettingsView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.shared.start()
        Task.detached(priority: .utility) { await Eyes.prepare() }
    }
    func application(_ application: NSApplication, open urls: [URL]) { Inbox.shared.add(urls) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// What waits for an empty window.
@Observable
final class Inbox {
    typealias Item = (Desk) -> Void
    static let shared = Inbox()
    private(set) var waiting: [Item] = []

    func add(_ urls: [URL]) { waiting += urls.map { url in { $0.open(url) } } }
    func take() -> Item? { waiting.isEmpty ? nil : waiting.removeFirst() }

    /// A window that has something in it keeps it, with all its marks.
    func open(in desk: Desk, otherwise newWindow: () -> Void, _ item: @escaping Item) {
        if desk.isEmpty { item(desk) } else { waiting.append(item); newWindow() }
    }
}

/// What the menus can ask of the window in front.
struct Actions {
    var choose: () -> Void, paste: () -> Void, save: () -> Void, copy: () -> Void
}

// Written out, because the short form needs Xcode.
extension FocusedValues {
    private struct DeskKey: FocusedValueKey { typealias Value = Desk }
    private struct ActionsKey: FocusedValueKey { typealias Value = Actions }

    var desk: Desk? {
        get { self[DeskKey.self] }
        set { self[DeskKey.self] = newValue }
    }
    var actions: Actions? {
        get { self[ActionsKey.self] }
        set { self[ActionsKey.self] = newValue }
    }
}

private struct Menus: Commands {
    @FocusedValue(\.desk) private var desk
    @FocusedValue(\.actions) private var actions
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") { if let actions { actions.choose() } else { openWindow(id: "desk") } }.keyboardShortcut("o")
        }
        CommandGroup(after: .saveItem) {
            Button("Save Clean Copy…") { actions?.save() }.keyboardShortcut("s").disabled(desk?.canSave != true)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Open from Clipboard") { actions?.paste() }.keyboardShortcut("v", modifiers: [.command, .shift]).disabled(actions == nil)
            Button("Copy Clean Page") { actions?.copy() }.keyboardShortcut("c", modifiers: [.command, .shift]).disabled(desk?.canSave != true)
            Divider()
            Button("Find and Hide…") { desk?.searches += 1 }.keyboardShortcut("f").disabled(desk?.isEmpty != false)
        }
        CommandMenu("Marks") {
            Button("Hide All") { desk?.setHidden(true) }.keyboardShortcut(.return)
            Button("Show All") { desk?.setHidden(false) }.keyboardShortcut(.return, modifiers: [.command, .shift])
            Divider()
            Button("Next Mark") { desk?.step(1) }.keyboardShortcut("]")
            Button("Previous Mark") { desk?.step(-1) }.keyboardShortcut("[")
            Divider()
            ForEach(Array(Style.allCases.enumerated()), id: \.element) { index, style in
                Button(style.title) { desk?.look.style = style }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
        CommandGroup(replacing: .help) { Link("Unsaid on GitHub", destination: Project.page) }
    }
}
