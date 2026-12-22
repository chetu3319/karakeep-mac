import SwiftUI

/// Dotted rule, then "01 · KICKER", then an optional display title.
public struct SectionHeader: View {
    private let number: Int
    private let kicker: String
    private let title: String?
    private let color: Color

    public init(number: Int, kicker: String, title: String? = nil, color: Color = .kk.inkMuted) {
        self.number = number
        self.kicker = kicker
        self.title = title
        self.color = color
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            DottedRule(.section, color: .kk.ink)
                .padding(.bottom, 2) // rule to kicker is 14 pt in total
            Text(String(format: "%02d · ", number) + kicker)
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(color)
            if let title {
                Text(title)
                    .font(.kk.display)
                    .foregroundStyle(Color.kk.ink)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

#Preview("SectionHeader and rules, light") { SectionHeaderPreview() }
#Preview("SectionHeader and rules, dark") { SectionHeaderPreview().preferredColorScheme(.dark) }

private struct SectionHeaderPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SectionHeader(number: 1, kicker: "Sign in", title: "Connect.")
            SectionHeader(number: 2, kicker: "Server")
            ForEach(Dots.allCases, id: \.self) { dots in
                DottedRule(dots, color: dots == .ai ? .kk.violet : dots == .drop ? .kk.signal : .kk.inkMuted)
            }
        }
        .padding(Metrics.space6)
        .frame(width: 360)
        .background(Color.kk.paper)
    }
}
