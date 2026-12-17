import Foundation

public struct User: Sendable, Equatable, Decodable {
    public let id: String
    public let name: String?
    public let email: String?
    public let image: String?
    public let localUser: Bool?

    public init(id: String, name: String? = nil, email: String? = nil, image: String? = nil, localUser: Bool? = nil) {
        self.id = id
        self.name = name
        self.email = email
        self.image = image
        self.localUser = localUser
    }

    public var displayName: String {
        if let name, !name.isEmpty { return name }
        if let email, !email.isEmpty { return email }
        return "Karakeep user"
    }
}
