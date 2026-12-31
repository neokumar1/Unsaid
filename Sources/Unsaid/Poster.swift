import SwiftUI
import UniformTypeIdentifiers

/// The empty window: the name, as large as it fits, waiting for a file.
struct Poster: View {
    let isTargeted: Bool, choose: () -> Void, paste: () -> Void

    var body: some View {
        GeometryReader { window in
            let size = min((window.size.width - 88) / Wordmark.width, window.size.height / 1.55)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                Wordmark(size: size, overhang: window.size.width, isCovered: !isTargeted)
                    // The letters start at the same edge as the words below.
                    .padding(.leading, -size * 0.06)
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 24) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(isTargeted ? "Let go to open it." : "Drop a screenshot, photo or PDF.").font(Theme.archivo(21, weight: 650)).tracking(-0.4)
                        Text("Unsaid marks what looks private. You decide what goes.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Paste", action: paste).controlSize(.large).help("Open what's on the clipboard (⌘V)")
                    Button("Choose File…", action: choose).controlSize(.large).buttonStyle(InkButton())
                }
            }
            .padding(44)
        }
        .background(Theme.paper)
        .clipped()
    }
}

/// The main button, in the only colour that says "gone".
struct InkButton: ButtonStyle {
    var isWide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 16)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: isWide ? 36 : 30)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.75 : 1))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.35)
    }
}
