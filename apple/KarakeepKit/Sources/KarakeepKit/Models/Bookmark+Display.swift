import Foundation

extension Bookmark {
    /// A non-empty line to show for this bookmark, whatever it carries.
    public var displayTitle: String {
        if let title = Self.clean(title) { return title }
        switch content {
        case .link(let link):
            if let crawled = Self.clean(link.title) { return crawled }
            return link.url.absoluteString
        case .text(let text):
            let line = text.text.split(whereSeparator: \.isNewline)
                .compactMap { Self.clean(String($0)) }.first
            if let line { return String(line.prefix(120)) }
        case .asset(let asset):
            if let name = Self.clean(asset.fileName) { return name }
        case .unknown:
            break
        }
        return "Untitled"
    }

    /// Host of a link bookmark: lowercased, without `www.` or a port.
    public var domain: String? {
        guard case .link(let link) = content, var host = link.url.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.isEmpty ? nil : host
    }

    private static func clean(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
