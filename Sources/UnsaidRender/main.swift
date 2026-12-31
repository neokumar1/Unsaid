import Foundation
import UnsaidCore
import UnsaidPress

// Developer tool.
//
//   UnsaidRender samples <folder>        writes made-up documents to try
//   UnsaidRender clean <file> <folder>   hides everything it finds, once in each style
//   UnsaidRender read <file> <folder>    prints what it reads, five times, to see whether it's always the same
//   UnsaidRender recall <folder>         counts the words the text reader misses
//   UnsaidRender icon <folder>           draws the icon in every size
setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments.dropFirst()
guard let command = arguments.first, let last = arguments.last, arguments.count > 1 else {
    print("Usage: UnsaidRender samples <folder> | clean <file> <folder>")
    exit(2)
}
let folder = URL(fileURLWithPath: last)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
switch command {
case "icon": try Icon.write(to: folder)
case "read":
    let source = try Source(data: Data(contentsOf: URL(fileURLWithPath: arguments.dropFirst().first!)))
    for page in source.sizes.indices.prefix(2) {
        let image = try await source.image(page: page)
        var seen: [String: [Int]] = [:], order: [String] = []
        for round in 1...5 {
            let start = ContinuousClock.now, words = try await Eyes.read(image)
            print("Page \(page + 1), \(image.width) × \(image.height), round \(round): \(words.all.count) words, \(ContinuousClock.now - start)")
            for line in words.string.split(separator: "\n").map(String.init) { if seen[line] == nil { order.append(line) }; seen[line, default: []].append(round) }
        }
        for line in order where seen[line]!.count < 5 { print("  only in rounds \(seen[line]!): \(line)") }
    }
case "recall": try await recall()
case "samples": try Samples.write(to: folder)
case "clean":
    let file = URL(fileURLWithPath: arguments.dropFirst().first!), source = try Source(data: Data(contentsOf: file))
    var markup = Markup(), names: [String] = [], readings: [Source.Reading] = []
    let start = ContinuousClock.now
    for page in source.sizes.indices { readings.append(try await source.read(page: page)); markup.marks += readings.last!.marks }
    names = markup.marks.filter { $0.kind == .name }.map(\.text)
    for reading in readings { markup.marks += Source.marks(naming: names, in: reading).filter { new in !markup.marks.contains { $0.covers(new) || new.covers($0) } } }
    markup.sort()
    print("Read \(source.sizes.count) pages in \(ContinuousClock.now - start). Besides the pages: \(source.extras)")
    for mark in markup.marks { print("  \(mark.page + 1) \(mark.kind.title): \(mark.text) \(mark.boxes.count > 1 ? "(\(mark.boxes.count) lines)" : "")") }
    markup.setHidden(true)
    for style in Style.allCases {
        markup.look = Look(style)
        let name = file.deletingPathExtension().lastPathComponent + "-\(style.rawValue)"
        let data = try await Export.copy(of: source, markup, as: source.isPDF ? .pdf : .png)
        try data.write(to: folder.appending(path: name + (source.isPDF ? ".pdf" : ".png")))
        if source.isPDF { try Export.encoded(try await Export.page(0, of: source, markup), as: .png).write(to: folder.appending(path: name + ".png")) }
        let check = try await Check.copy(data, against: markup)
        print("\(style.title): \(check.hidden) hidden, \(check.leaks.count) readable \(check.leaks.map { "\($0.text) p\($0.page + 1) under:\($0.isUnderMark)" }), left over: \(check.leftovers), \(data.count / 1024) KB")
    }
default: print("Unknown command: \(command)")
}
