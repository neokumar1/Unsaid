import SwiftUI
import UnsaidCore
import UnsaidPress

/// What was found, how it's hidden, and the way out.
struct Panel: View {
    @Bindable var desk: Desk
    let save: () -> Void, copy: () -> Void
    @State private var search = ""
    @State private var result: String?
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Count(desk: desk)
                    searchField
                    ForEach(kinds, id: \.self) { kind in KindRow(desk: desk, kind: kind) }
                    if kinds.isEmpty, !desk.isReading {
                        Text("Nothing here looks private to Unsaid. If something is, drag a bar over it or search for it above.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                StylePicker(desk: desk)
                HStack(spacing: 8) {
                    Button("Save Clean Copy…", action: save).buttonStyle(InkButton(isWide: true)).help("Save a new file without the hidden parts (⌘S)")
                    Button(action: copy) { Label("Copy Page", systemImage: "square.on.square").labelStyle(.iconOnly).frame(width: 20, height: 24) }
                        .controlSize(.large)
                        .help("Copy this page as a clean picture (⇧⌘C)")
                }
                .disabled(!desk.canSave)
            }
            .padding(20)
        }
    }

    private var kinds: [Kind] { Kind.allCases.filter { kind in desk.markup.marks.contains { $0.kind == kind } } }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Find and hide a word…", text: $search)
                .textFieldStyle(.roundedBorder)
                .focused($isSearching)
                .onSubmit {
                    let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    let count = desk.hide(text)
                    result = count == 0 ? "“\(text)” isn't in here." : "Hidden in \(count) \(count == 1 ? "place" : "places")."
                    if count > 0 { search = "" }
                }
                .onChange(of: search) { if !search.isEmpty { result = nil } }
            if let result { Text(result).font(.callout).foregroundStyle(.secondary) }
        }
        .onChange(of: desk.searches) { isSearching = true }
    }
}

/// "9 of 14", large, because it's what this window is about.
private struct Count: View {
    let desk: Desk

    var body: some View {
        let hidden = desk.markup.hidden.count, all = desk.markup.marks.count
        VStack(alignment: .leading, spacing: 2) {
            if desk.isReading {
                Text("\(all)").font(Theme.archivo(64, weight: 750)).tracking(-3).contentTransition(.numericText()).monospacedDigit()
                Text("found so far. Reading page \(min(desk.pageCount, desk.readings.count + 1)) of \(desk.pageCount)…").foregroundStyle(.secondary)
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.quaternary)
                        Theme.ink.frame(width: box.size.width * Double(desk.readings.count) / Double(max(1, desk.pageCount)))
                    }
                }
                .frame(height: 6)
                .padding(.top, 8)
                .accessibilityHidden(true)
                if desk.isGettingReady {
                    Text("The first time takes a minute or two, while macOS prepares its text reader for Unsaid.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(hidden)").font(Theme.archivo(64, weight: 750)).tracking(-3).contentTransition(.numericText(value: Double(hidden)))
                    Text("of \(all)").font(Theme.archivo(22, weight: 600)).tracking(-0.5).foregroundStyle(.secondary)
                }
                HStack {
                    Text(all == 0 ? "found" : "hidden").foregroundStyle(.secondary)
                    Spacer()
                    if all > 0 { Button(hidden == all ? "Show All" : "Hide All") { desk.setHidden(hidden != all) }.help(hidden == all ? "Turn everything yellow again" : "Hide everything that's yellow (⌘↩)") }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .animation(.smooth(duration: 0.25), value: desk.markup.marks.count)
        .animation(.smooth(duration: 0.25), value: hidden)
        .accessibilityElement(children: .contain)
    }
}

private struct KindRow: View {
    let desk: Desk, kind: Kind

    var body: some View {
        let marks = desk.markup.marks.filter { $0.kind == kind }, hidden = marks.count(where: \.isHidden)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(kind.title).fontWeight(.semibold)
                Text(hidden == marks.count || hidden == 0 ? "\(marks.count)" : "\(hidden) of \(marks.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button(hidden == marks.count ? "Show" : "Hide") { desk.setHidden(hidden != marks.count, kind) }
                    .buttonStyle(.accessoryBar)
                    // Its words end where the big button above ends.
                    .padding(.trailing, -8)
                    .accessibilityLabel("\(hidden == marks.count ? "Show" : "Hide") \(kind.title)")
            }
            Bars(marks: marks, selection: desk.selection, show: desk.show)
        }
    }
}

/// The five styles, each drawn on the same made-up name with the code that draws them on the page.
struct StylePicker: View {
    @Bindable var desk: Desk

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(desk.selection == nil ? "Style" : "Style of this mark").fontWeight(.semibold)
                Spacer()
                Text(desk.look.style.title).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                ForEach(Style.allCases, id: \.self) { style in
                    let isChosen = desk.look.style == style
                    Button { desk.look.style = style } label: {
                        Swatch(look: Look(style, strength: desk.look.strength))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(.white)
                            .overlay { Rectangle().strokeBorder(isChosen ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(.quaternary), lineWidth: isChosen ? 2 : 1) }
                    }
                    .buttonStyle(.plain)
                    .help(style.title)
                    .accessibilityLabel(style.title)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            // It keeps its place when a style has no strength, so the styles never move away from the pointer.
            HStack(spacing: 8) {
                Text("Fine")
                Slider(value: $desk.look.strength, in: 0...1) { Text("Strength") }.labelsHidden().controlSize(.small).tint(Theme.ink)
                Text("Coarse")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .opacity(desk.look.style.hasStrength ? 1 : 0)
            .disabled(!desk.look.style.hasStrength)
            .accessibilityHidden(!desk.look.style.hasStrength)
        }
    }
}

private struct Swatch: View {
    let look: Look
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let image = Self.image(look) { Image(decorative: image, scale: 4).resizable().aspectRatio(contentMode: .fit).padding(.horizontal, 6) }
    }

    private static let id = UUID(uuidString: "6B1D7A7E-52C5-4B0B-9A55-0B6A1F0D3C11")!
    private static let blank: CGImage? = {
        let context = CGContext(data: nil, width: 168, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.setFillColor(.white)
        context?.fill(CGRect(x: 0, y: 0, width: 168, height: 60))
        context?.setFillColor(.black)
        context?.fill(CGRect(x: 60, y: 20, width: 40, height: 20))
        return context?.makeImage()
    }()

    private static func image(_ look: Look) -> CGImage? {
        let mark = Mark(id: id, .name, "Marta", boxes: [CGRect(x: 0, y: 0, width: 1, height: 1)], isHidden: true)
        return blank.flatMap { Press.patch(of: $0, box: 0, of: mark, look: look, label: "Person 1") }
    }
}
