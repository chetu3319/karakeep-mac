import SwiftUI

/// Type styles mapped to system text styles so Dynamic Type works (design README, "Type and sections").
public struct KKFonts: Sendable {
    fileprivate init() {}

    public var display: Font { .largeTitle.bold() }
    public var title: Font { .title2.weight(.semibold) }
    public var headline: Font { .headline }
    public var body: Font { .body }
    public var callout: Font { .callout }
    public var caption: Font { .caption }
    /// Use with `.textCase(.uppercase)` and `.tracking(0.88)`.
    public var kicker: Font { .system(.caption, design: .monospaced).weight(.medium) }
    public var numeral: Font { .system(.caption, design: .monospaced) }
    public var readingTitle: Font { .system(.title, design: .serif).weight(.semibold) }
    public var reading: Font { .system(.body, design: .serif) }
}

extension Font {
    public static var kk: KKFonts { KKFonts() }
}
