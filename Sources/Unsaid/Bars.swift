import SwiftUI
import UnsaidCore

/// The name with ink over its second half. Bring a file and the ink slides off, and the highlighter shows.
struct Wordmark: View {
    let size: Double
    /// How far the ink goes on after the last letter.
    var overhang = 0.0
    var isCovered = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The width of the whole word for each point of its size.
    static let width = 3.24

    var body: some View {
        HStack(spacing: 0) {
            Text("Un").foregroundStyle(Theme.ink)
            Text("said")
                .foregroundStyle(.black)
                .background { bar(Theme.highlighter, inset: 1) }
                .overlay(alignment: .leading) {
                    GeometryReader { word in
                        let width = word.size.width + size * 0.05 + overhang
                        bar(Theme.ink, inset: 0).frame(width: width).offset(x: isCovered ? 0 : width + size * 0.05)
                    }
                }
                .padding(.leading, size * 0.035)
        }
        .font(Theme.archivo(size, weight: 750, width: 100))
        .tracking(-size * 0.045)
        .fixedSize()
        .animation(reduceMotion ? nil : .timingCurve(0.3, 0, 0.1, 1, duration: 0.42), value: isCovered)
        .accessibilityElement()
        .accessibilityLabel("Unsaid")
    }

    private func bar(_ color: Color, inset: Double) -> some View { color.padding(.vertical, size * 0.13 + inset).padding(.horizontal, inset).padding(.leading, -size * 0.025) }
}

/// One small bar for each detail, as long as its words. Together they look like a page that's been worked on.
struct Bars: View {
    let marks: [Mark], selection: Mark.ID?
    let show: (Mark.ID) -> Void
    private static let most = 60

    var body: some View {
        Flow(spacing: 4) {
            ForEach(marks.prefix(Self.most)) { mark in
                Button { show(mark.id) } label: { Bar(isHidden: mark.isHidden, isSelected: mark.id == selection).frame(width: Self.width(of: mark), height: 11) }
                    .buttonStyle(.plain)
                    .help(mark.text.isEmpty ? "Page \(mark.page + 1)" : mark.text)
                    .accessibilityLabel(mark.text.isEmpty ? mark.kind.title : mark.text)
                    .accessibilityValue(mark.isHidden ? "Hidden" : "Not hidden yet")
                    .accessibilityHint("Goes to it on page \(mark.page + 1)")
            }
            if marks.count > Self.most { Text("+\(marks.count - Self.most)").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }
    }

    private static func width(of mark: Mark) -> Double { min(112, max(16, Double(mark.text.count) * 4.2)) }

    private struct Bar: View {
        let isHidden: Bool, isSelected: Bool

        var body: some View {
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.highlighter).overlay { Rectangle().strokeBorder(Color(nsColor: Theme.edge), lineWidth: 1) }
                GeometryReader { box in Theme.ink.frame(width: isHidden ? box.size.width : 0) }
            }
            .overlay { if isSelected { Rectangle().inset(by: -2.5).stroke(Color.accentColor, lineWidth: 1.5) } }
            .contentShape(.rect.inset(by: -3))
            .animation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.22), value: isHidden)
        }
    }
}

/// Puts views next to each other and starts a new line when there's no more room.
struct Flow: Layout {
    var spacing = 4.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity, places = arrange(subviews, width)
        return CGSize(width: proposal.width ?? places.width, height: places.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(subviews, bounds.width).points) { view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified) }
    }

    private func arrange(_ subviews: Subviews, _ width: Double) -> (points: [CGPoint], width: Double, height: Double) {
        var points: [CGPoint] = [], x = 0.0, y = 0.0, line = 0.0, widest = 0.0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + line)
    }
}
