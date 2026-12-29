import KarakeepKit
import SwiftUI

/// The tile, and beside it a name over a line of facts.
struct SourceHeading: View {
    let icon: CGImage?
    let symbol: String
    let name: String?
    let facts: String
    var tileColor: Color = .kk.paper
    @ScaledMetric(relativeTo: .headline) private var side = 36
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: Metrics.space3) {
            SiteTile(icon: icon, symbol: symbol, side: side, tileColor: tileColor)
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    Text(name)
                        .font(.kk.headline)
                        .foregroundStyle(Color.kk.ink)
                        .help(name)
                }
                Text(facts)
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A site's icon on a small tile. The symbol keeps the icon's place, so nothing moves when one arrives.
private struct SiteTile: View {
    let icon: CGImage?
    let symbol: String
    let side: CGFloat
    let tileColor: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        ZStack {
            // White in the dark theme too: many icons are black on nothing.
            shape.fill(icon == nil ? tileColor : .white)
            if let icon {
                // The smallest icons are 16 px, and only blur when stretched.
                let size = min(side * 2 / 3, CGFloat(max(icon.width, 16)))
                Image(decorative: icon, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: symbol)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
