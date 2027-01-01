import Foundation
import Testing
import UnsaidCore

private func found(_ kind: Kind, _ text: String) -> [String] {
    Detector.find(in: text).filter { $0.kind == kind }.map { (text as NSString).substring(with: $0.range) }
}

@Suite struct DetectorTests {
    @Test(arguments: [
        (Kind.email, "Write to marta.lindqvist+home@mail.example.co.uk today", "marta.lindqvist+home@mail.example.co.uk"),
        // The text reader adds a space here and there.
        (.email, "Write to marta.keller @example.net today", "marta.keller @example.net"), (.email, "Write to tomasz.z@ example.net today", "tomasz.z@ example.net"),
        (.email, "Write to aiko.tanaka. 12@example.com today", "aiko.tanaka. 12@example.com"),
        (.email, "Write to marta. lindqvist@example.com today", "marta. lindqvist@example.com"),
        (.email, "Write to daniel.okafor(@example.com", "daniel.okafor(@example.com"),
        // What stands in front and is a detail itself keeps its own mark.
        (.email, "Contact Priya. priya@example.com", "priya@example.com"), (.name, "Contact Priya. priya@example.com", "Priya"),
        (.email, "SSN 521.44.7093. bob@example.com", "bob@example.com"), (.ssn, "SSN 521.44.7093. bob@example.com", "521.44.7093"), (.phone, "Call 312.555.0148. bob@example.com", "312.555.0148"),
        (.phone, "Call (312) 555-0148 after five", "(312) 555-0148"),
        (.phone, "Call +49 30 901820 after five", "+49 30 901820"),
        (.card, "Card: 4242 4242 4242 4242", "4242 4242 4242 4242"),
        (.card, "Card 378282246310005 was charged", "378282246310005"),
        (.card, "Card 5555-5555-5555-4444", "5555-5555-5555-4444"),
        // What follows a card isn't part of it, and a line can end in the middle.
        (.card, "4242 4242 4242 4242 12/28", "4242 4242 4242 4242"), (.card, "4242 4242 4242 4242 123", "4242 4242 4242 4242"), (.card, "4242424242424242 12/28", "4242424242424242"),
        (.card, "3782 822463 10005 11/27", "3782 822463 10005"), (.card, "378282246310005 1234", "378282246310005"), (.card, "Room 5100 4242 4242 4242 4242", "4242 4242 4242 4242"),
        (.card, "4242-4242-4242-4242-", "4242-4242-4242-4242"), (.card, "my card is 4242 4242\n4242 4242 thanks", "4242 4242\n4242 4242"), (.card, "4242-4242-\n4242-4242", "4242-4242-\n4242-4242"),
        (.ssn, "Social Security number: 521-44-7093", "521-44-7093"),
        (.ssn, "It's 521.44.7093.", "521.44.7093"), (.ssn, "It's 521–44–7093", "521–44–7093"), (.ssn, "It's 521-44-\n7093", "521-44-\n7093"), (.ssn, "Tax number 912-70-1234", "912-70-1234"),
        (.ssn, "SSN: 521 44\n7093", "521 44\n7093"), (.ssn, "521\n44 7093", "521\n44 7093"), (.ssn, "Number 521-44-7093A", "521-44-7093"),
        // Its first 16 digits would be a card too.
        (.card, "Card 6228 2600 0000 0300 935", "6228 2600 0000 0300 935"),
        (.ssn, "SSN: 521447093", "521447093"), (.ssn, "Social Security Number\n521447093", "521447093"), (.ssn, "Taxpayer ID 912701234", "912701234"),
        (.ip, "The server is 203.0.113.42?", "203.0.113.42"),
        (.ip, "Ping 2001:db8::ff00:42:8329 now", "2001:db8::ff00:42:8329"),
    ])
    func finds(_ kind: Kind, in text: String, _ expected: String) { #expect(found(kind, text) == [expected]) }

    @Test(arguments: [
        // One digit off, so the check digit is wrong.
        (Kind.card, "Order 4242 4242 4242 4243"),
        (.card, "Tracking 1234567890123456"), (.card, "4242\n4242\n4242\n4242"), (.card, "Years 2019 2020 2021 2022 2023 2024 2025 2026"),
        // Numbers that were never given out.
        (.ssn, "Part 000-12-3456"), (.ssn, "Part 666-12-3456"), (.ssn, "Part 912-12-3456"), (.ssn, "Part 521-00-7093"), (.ssn, "Order 521447093"), (.ssn, "Version 1.521.44.7093"), (.ssn, "Call 521-44-70931"),
        (.ip, "Version 300.1.2.3"), (.ip, "At 12:30:45 sharp"), (.email, "Meet me @home at 5"), (.email, "Thanks @john.smith"), (.email, "Daniel Okafor @daniel.bsky.social"), (.ssn, "521\n44\n7093"),
    ])
    func leavesAlone(_ kind: Kind, in text: String) { #expect(found(kind, text).isEmpty) }

    @Test func findsAddresses() {
        #expect(found(.address, "The parcel goes to 2270 Larkspur Road, Chicago, IL 60614.").first?.hasPrefix("2270 Larkspur Road") == true)
    }

    @Test func findsNames() {
        #expect(found(.name, "Thank you for talking to our colleague Daniel Okafor about the kitchen.") == ["Daniel Okafor"])
        // Alone on their line, as in a chat or an address.
        let chat = "Priya Raman\nCan you send me the number again?\nDaniel Okafor\nSure, one moment."
        #expect(found(.name, chat) == ["Priya Raman", "Daniel Okafor"])
    }

    @Test(arguments: [
        ("Call Daniel Okafor at noon\nor tomorrow", ["Daniel Okafor"]), ("Hi Priya,\nthanks for the photos", ["Priya"]), ("Jane Q. Doe", ["Jane Q. Doe"]), ("Patient: O'Brien, Patrick", ["O'Brien, Patrick"]),
        // macOS takes only a part of these.
        ("Wei Li", ["Wei Li"]), ("Aarav Krishnamurthy", ["Aarav Krishnamurthy"]), ("Signed: M. Lindqvist", ["M. Lindqvist"]), ("From: J. R. Okafor", ["J. R. Okafor"]),
        // An ordinary word in front isn't a part of the name, and would be marked on every page.
        ("Yesterday Wei Li came by", ["Wei Li"]), ("Tenant Marta Lindqvist", ["Marta Lindqvist"]), ("Details Aarav Krishnamurthy", ["Aarav Krishnamurthy"]), ("Yesterday Juan Carlos Garcia Lopez came by.", ["Juan Carlos Garcia Lopez"]),
        ("We met Priya Raman Monday at noon", ["Priya Raman"]), ("Invoice Daniel Okafor Total", ["Daniel Okafor"]),
        ("JOHN SMITH\nJosé García López\nDr. Emily Chen", ["JOHN SMITH", "José García López", "Emily Chen"]), ("Bill To: Sarah Connor\nAccount Holder: Wei Zhang", ["Sarah Connor", "Wei Zhang"]),
        // Names in a row, and what follows a name.
        ("Daniel Okafor @daniel.bsky.social", ["Daniel Okafor"]), ("Daniel Okafor @daniel.okafor", ["Daniel Okafor"]),
        // A surname can be an ordinary word too.
        ("Name: Ana Lindqvist Baker", ["Ana Lindqvist Baker"]), ("The Tenant Rose Marie King agrees to pay.", ["Rose Marie King"]), ("From: Rose Stone Baker <a.b@example.com>", ["Rose Stone Baker"]), ("Name: Mary Ann Stone Baker", ["Mary Ann Stone Baker"]),
        // Capitals alone don't make a name.
        ("Total Amount Due\nInvoice Number 4411\nPrivacy Policy\nNew York City\nPortland, Oregon\nGoogle Chrome\nHarbor Street\nMonday, December", []),
    ])
    func findsNamesInForms(_ text: String, _ expected: [String]) { #expect(found(.name, text) == expected) }

    /// As in a row of a table. Where one name ends and the next begins doesn't matter, as long as no word is left over.
    @Test(arguments: ["Daniel Okafor Marta Lindqvist Omar Haddad", "Daniel Okafor Marta Lindqvist"]) func namesInARow(_ text: String) {
        #expect(found(.name, text).joined(separator: " ").split(separator: " ").count == text.split(separator: " ").count, "\(found(.name, text))")
    }

    @Test func givesEachDetailOneKind() {
        let text = "Card: 4242 4242 4242 4242, phone (312) 555-0148, SSN 521-44-7093, server 203.0.113.42"
        let ranges = Detector.find(in: text).map(\.range)
        for (index, range) in ranges.enumerated() {
            for other in ranges.dropFirst(index + 1) { #expect(NSIntersectionRange(range, other).length == 0) }
        }
        #expect(ranges.count == 4)
    }
}
