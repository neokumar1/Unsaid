import SwiftUI
import UnsaidPress

/// Writing and checking a copy.
struct JobView: View {
    let desk: Desk, job: Desk.Job

    var body: some View {
        let (title, page) = switch job {
        case .writing(let page): ("Covering", page)
        case .checking(let page): ("Checking the copy", page)
        }
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(Theme.archivo(28, weight: 750)).tracking(-0.8)
            ProgressView(value: Double(min(page, desk.pageCount)), total: Double(max(1, desk.pageCount))).tint(Theme.ink)
            HStack {
                Text(title == "Covering" ? "Drawing each page again, without what's hidden." : "Trying to read what you hid.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { desk.cancel() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(28)
        .frame(width: 440)
    }
}

/// What came out of the check, before or after the copy is saved.
struct ReportView: View {
    let desk: Desk, report: Desk.Report

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if report.finish != nil { stillThere } else { done }
        }
        .padding(28)
        .frame(width: 460)
    }

    @ViewBuilder private var done: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(report.hidden)").font(Theme.archivo(72, weight: 750)).tracking(-3)
                Text("hidden").font(Theme.archivo(28, weight: 650)).tracking(-0.8)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("0").font(Theme.archivo(72, weight: 750)).tracking(-3)
                Text("readable").font(Theme.archivo(28, weight: 650)).tracking(-0.8)
            }
        }
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .combine)
        VStack(alignment: .leading, spacing: 8) {
            Text("Unsaid opened the copy again and couldn't read any of the hidden words where you hid them.")
            if !report.elsewhere.isEmpty { Text("In other places you left \(report.elsewhere.count) that say the same.") }
            if !report.leftBehind.isEmpty { Text("Not in the copy either: \(report.leftBehind.formatted()).") }
            Text("Look through it once before you share it. Unsaid can't know everything that's private to you.")
        }
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        HStack {
            if let file = report.file { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
            Spacer()
            Button("Done") { desk.report = nil }.buttonStyle(InkButton()).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private var stillThere: some View {
        let words = report.elsewhere.reduce(into: [Check.Leak]()) { list, leak in if !list.contains(where: { $0.text == leak.text }) { list.append(leak) } }
        Text("Still there").font(Theme.archivo(34, weight: 750)).tracking(-1).foregroundStyle(Theme.ink)
        Text("You hid \(words.count == 1 ? "this" : "these"), but the same words are in other places too. Nothing has been saved yet.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(words, id: \.text) { leak in
                    let pages = Set(report.elsewhere.filter { $0.text == leak.text }.map { $0.page + 1 }).sorted()
                    HStack(alignment: .firstTextBaseline) {
                        Text(leak.text).lineLimit(1).padding(.horizontal, 4).background(Theme.highlighter).foregroundStyle(.black)
                        Text("page \(pages.map(String.init).formatted())").foregroundStyle(.secondary)
                        Spacer()
                        Button("Go to Page") { desk.report = nil; desk.page = leak.page }.buttonStyle(.link)
                    }
                }
            }
        }
        .frame(maxHeight: 180)
        .fixedSize(horizontal: false, vertical: true)
        HStack {
            Button("Cancel", role: .cancel) { desk.report = nil }.keyboardShortcut(.cancelAction)
            Spacer()
            Button(report.file == nil ? "Copy Anyway" : "Save Anyway") { desk.finish(report) }
            Button("Hide Them Too") { desk.report = nil; words.forEach { desk.hide($0.text, kind: $0.kind) } }.buttonStyle(InkButton()).keyboardShortcut(.defaultAction)
        }
    }
}
