import Foundation
import Testing
@testable import Unsaid
import UnsaidPress

@Suite struct PreferencesTests {
    @Test func followsTheMacUntilSomebodyChooses() throws {
        let name = "Unsaid tests \(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Preferences(defaults).appearance == .system && Preferences(defaults).icon == .smile)
        Preferences(defaults).appearance = .dark
        Preferences(defaults).icon = .message
        #expect(Preferences(defaults).appearance == .dark && Preferences(defaults).icon == .message)
        defaults.set("gone", forKey: "icon")
        #expect(Preferences(defaults).icon == .smile)
    }
}
