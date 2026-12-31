/// What a mark covers.
public enum Kind: String, CaseIterable, Sendable {
    case name, address, email, phone, card, ssn, ip, face
    /// Words someone searched for, and bars they drew.
    case search, drawn

    public var title: String {
        switch self {
        case .name: "Names"
        case .address: "Addresses"
        case .email: "Emails"
        case .phone: "Phone numbers"
        case .card: "Card numbers"
        case .ssn: "Social Security"
        case .ip: "IP addresses"
        case .face: "Faces"
        case .search: "Your words"
        case .drawn: "Your bars"
        }
    }

    /// The word in front of the number, as in "Person 1".
    public var label: String {
        switch self {
        case .name: "Person"
        case .address: "Address"
        case .email: "Email"
        case .phone: "Phone"
        case .card: "Card"
        case .ssn: "ID"
        case .ip: "IP"
        case .face: "Face"
        case .search, .drawn: "Hidden"
        }
    }

    public var isByHand: Bool { self == .search || self == .drawn }

    /// When two kinds claim the same words, the one that's harder to match by accident wins.
    static let byCertainty: [Kind] = [.email, .card, .ssn, .ip, .address, .phone, .name]
}
