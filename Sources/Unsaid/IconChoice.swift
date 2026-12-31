import AppKit
import SwiftUI
import UnsaidPress

/// Which look the icon has. macOS picks it, unless somebody wants another one just for Unsaid.
@Observable
final class IconChoice {
    static let shared = IconChoice()

    /// Nothing means the look the Mac uses for every app.
    var look: AppIcon.Look? {
        didSet {
            defaults.set(look?.rawValue, forKey: "icon")
            show()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watching: [Any] = []

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = defaults.string(forKey: "icon").flatMap(AppIcon.Look.init)
    }

    /// Clear and tinted depend on the Mac's own look and accent colour, so they're drawn again when those change.
    func start() {
        show()
        watching = [
            NSApp.observe(\.effectiveAppearance) { _, _ in Task { @MainActor in self.show() } },
            NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { _ in Task { @MainActor in self.show() } },
        ]
    }

    private func show() { NSApp?.applicationIconImage = look.map(Self.image) }

    static func image(_ look: AppIcon.Look) -> NSImage { AppIcon.image(look, letter: letter, isDark: NSApp?.effectiveAppearance.isDark == true) }

    /// The icon as macOS shows it.
    static var system: NSImage { NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath) }

    private static let letter: NSImage = {
        // Tests run without the app around them.
        let file = Bundle.main.url(forResource: "letter", withExtension: "svg") ?? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Support/AppIcon.icon/Assets/letter.svg").standardized
        return NSImage(contentsOf: file) ?? NSImage()
    }()
}

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    private let choice = IconChoice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("App icon").font(.headline)
            HStack(spacing: 10) {
                tile(nil, "System")
                Divider().frame(height: 84)
                ForEach(AppIcon.Look.allCases, id: \.self) { tile($0, LocalizedStringKey($0.rawValue.capitalized)) }
            }
            Text("System follows the icon style in System Settings > Appearance. The others change the Dock while Unsaid is open.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 540)
        .id(scheme) // Clear is drawn differently in light and dark.
    }

    private func tile(_ look: AppIcon.Look?, _ name: LocalizedStringKey) -> some View {
        let isChosen = choice.look == look
        return Button { choice.look = look } label: {
            VStack(spacing: 4) {
                Image(nsImage: look.map(IconChoice.image) ?? IconChoice.system).resizable().frame(width: 72, height: 72)
                Text(name).font(.callout).fontWeight(isChosen ? .semibold : .regular)
            }
            .padding(.vertical, 8)
            .frame(width: 84)
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isChosen ? Theme.ink : .clear, lineWidth: 2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
