import Foundation
import Testing
@testable import Unsaid
import UnsaidPress

@Suite struct IconChoiceTests {
    @Test func followsTheMacUntilSomebodyPicks() throws {
        let name = "Unsaid tests \(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(IconChoice(defaults).look == nil)
        for look in AppIcon.Look.allCases {
            IconChoice(defaults).look = look
            #expect(IconChoice(defaults).look == look)
        }
        IconChoice(defaults).look = nil
        #expect(IconChoice(defaults).look == nil && defaults.object(forKey: "icon") == nil)
    }
}
