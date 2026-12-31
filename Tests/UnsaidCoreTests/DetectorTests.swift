import Foundation
import Testing
import UnsaidCore

private func found(_ kind: Kind, _ text: String) -> [String] {
    Detector.find(in: text).filter { $0.kind == kind }.map { (text as NSString).substring(with: $0.range) }
}

@Suite struct DetectorTests {
    @Test(arguments: [
        (Kind.email, "Write to marta.lindqvist+home@mail.example.co.uk today", "marta.lindqvist+home@mail.example.co.uk"),
        (.phone, "Call (312) 555-0148 after five", "(312) 555-0148"),
        (.phone, "Call +49 30 901820 after five", "+49 30 901820"),
        (.card, "Card: 4242 4242 4242 4242", "4242 4242 4242 4242"),
        (.card, "Card 378282246310005 was charged", "378282246310005"),
        (.card, "Card 5555-5555-5555-4444", "5555-5555-5555-4444"),
        (.ssn, "Social Security number: 521-44-7093", "521-44-7093"),
        (.ip, "The server is 203.0.113.42?", "203.0.113.42"),
        (.ip, "Ping 2001:db8::ff00:42:8329 now", "2001:db8::ff00:42:8329"),
    ])
    func finds(_ kind: Kind, in text: String, _ expected: String) { #expect(found(kind, text) == [expected]) }

    @Test(arguments: [
        // One digit off, so the check digit is wrong.
        (Kind.card, "Order 4242 4242 4242 4243"),
        (.card, "Tracking 1234567890123456"),
        // Numbers that were never given out.
        (.ssn, "Part 000-12-3456"), (.ssn, "Part 666-12-3456"), (.ssn, "Part 912-12-3456"), (.ssn, "Part 521-00-7093"),
        (.ip, "Version 300.1.2.3"), (.ip, "At 12:30:45 sharp"), (.email, "Meet me @home at 5"),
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
        ("JOHN SMITH\nJosé García López\nDr. Emily Chen", ["JOHN SMITH", "José García López", "Emily Chen"]), ("Bill To: Sarah Connor\nAccount Holder: Wei Zhang", ["Sarah Connor", "Wei Zhang"]),
        // Capitals alone don't make a name.
        ("Total Amount Due\nInvoice Number 4411\nPrivacy Policy\nNew York City\nPortland, Oregon\nGoogle Chrome\nHarbor Street\nMonday, December", []),
    ])
    func findsNamesInForms(_ text: String, _ expected: [String]) { #expect(found(.name, text) == expected) }

    @Test func givesEachDetailOneKind() {
        let text = "Card: 4242 4242 4242 4242, phone (312) 555-0148, SSN 521-44-7093, server 203.0.113.42"
        let ranges = Detector.find(in: text).map(\.range)
        for (index, range) in ranges.enumerated() {
            for other in ranges.dropFirst(index + 1) { #expect(NSIntersectionRange(range, other).length == 0) }
        }
        #expect(ranges.count == 4)
    }
}
