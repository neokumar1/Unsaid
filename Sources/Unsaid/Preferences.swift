import AppKit
import SwiftUI
import UnsaidPress

/// Light, dark or like the Mac, and which icon.
@Observable
final class Preferences {
    static let shared = Preferences()

    enum Appearance: String, CaseIterable { case system, light, dark }

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance"); apply() } }
    var icon: AppIcon.Design { didSet { defaults.set(icon.rawValue, forKey: "icon"); apply() } }
    /// Counts up whenever the Mac's own look changes, so the pictures in Settings are drawn again.
    private(set) var changes = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watching: [Any] = []

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        icon = defaults.string(forKey: "icon").flatMap(AppIcon.Design.init) ?? .smile
    }

    func start() {
        apply()
        watching = [
            NSApp.observe(\.effectiveAppearance) { _, _ in Task { @MainActor in self.refresh() } },
            NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { _ in Task { @MainActor in self.refresh() } },
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in Task { @MainActor in self.refresh() } },
        ]
    }

    private func refresh() {
        apply()
        changes += 1
    }

    private func apply() {
        guard let app = NSApp, self === Self.shared else { return }
        let name: NSAppearance.Name? = switch appearance { case .system: nil; case .light: .aqua; case .dark: .darkAqua }
        if app.appearance?.name != name { app.appearance = name.flatMap(NSAppearance.init) }
        app.applicationIconImage = isPlain ? nil : picture(of: icon)
    }

    /// macOS draws this one better, with real glass, and also when Unsaid is closed.
    private var isPlain: Bool { icon == .smile && appearance == .system }

    /// An icon the way the Dock would show it now.
    func picture(of design: AppIcon.Design) -> NSImage {
        if design == .smile, appearance == .system { return NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath) }
        let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme")
        let isDark = theme?.hasSuffix("Dark") == true || theme?.hasSuffix("Light") != true && NSApp?.effectiveAppearance.isDark == true
        let look: AppIcon.Look = switch appearance { case .system: .init(theme: theme, isDark: isDark); case .light: .light; case .dark: .dark }
        return AppIcon.image(design, look, isDark: isDark)
    }
}

struct SettingsView: View {
    @Bindable private var preferences = Preferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Appearance").font(.headline)
                Picker("Appearance", selection: $preferences.appearance) {
                    ForEach(Preferences.Appearance.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue.capitalized)) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").font(.headline)
                HStack(spacing: 10) { ForEach(AppIcon.Design.allCases, id: \.self, content: tile) }
                Text("The Dock shows your choice while Unsaid is open.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .fixedSize()
    }

    private func tile(_ design: AppIcon.Design) -> some View {
        let isChosen = preferences.icon == design
        _ = preferences.changes
        return Button { preferences.icon = design } label: {
            VStack(spacing: 4) {
                Image(nsImage: preferences.picture(of: design)).resizable().frame(width: 88, height: 88)
                Text(LocalizedStringKey(design.rawValue.capitalized)).fontWeight(isChosen ? .semibold : .regular)
            }
            .padding(.vertical, 10)
            .frame(width: 112)
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isChosen ? Theme.ink : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
