// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Unsaid",
    platforms: [.macOS(.v26)],
    targets: [
        // Reads pages, finds private details and keeps the list of marks. No windows.
        .target(name: "UnsaidCore"),
        // Covers the marks, writes the clean copy and checks it.
        .target(name: "UnsaidPress", dependencies: ["UnsaidCore"]),
        .executableTarget(name: "Unsaid", dependencies: ["UnsaidCore", "UnsaidPress"], exclude: ["Resources"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        // Developer tool: made-up documents to try, the icon, and a check of a finished file from the command line.
        .executableTarget(name: "UnsaidRender", dependencies: ["UnsaidCore", "UnsaidPress"]),
        .target(name: "TestPaper", path: "Tests/TestPaper"),
        .testTarget(name: "UnsaidCoreTests", dependencies: ["UnsaidCore", "TestPaper"]),
        .testTarget(name: "UnsaidPressTests", dependencies: ["UnsaidCore", "UnsaidPress", "TestPaper"]),
        .testTarget(name: "UnsaidTests", dependencies: ["Unsaid", "TestPaper"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
