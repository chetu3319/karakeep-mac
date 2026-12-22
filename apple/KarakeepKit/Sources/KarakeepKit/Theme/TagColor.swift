import SwiftUI

/// The bright colour of a tag's dot.
public enum TagColor: CaseIterable, Sendable {
    case blue, green, yellow, pink, violet

    public var color: Color {
        switch self {
        case .blue: .kk.blue
        case .green: .kk.green
        case .yellow: .kk.yellow
        case .pink: .kk.pink
        case .violet: .kk.violet
        }
    }

    /// The same colour for the same id on every launch and device: FNV-1a 64 over UTF-8.
    /// (`Hasher` is seeded anew each launch.)
    public static func forTag(id: String) -> TagColor {
        let hash = id.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return allCases[Int(hash % UInt64(allCases.count))]
    }
}
