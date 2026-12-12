import Foundation

/// URL actions the Home Screen widget sends to the main app.
///
/// `cleanermac://scan` starts a (read-only) scan; `cleanermac://open` just brings the app forward.
public enum WidgetDeepLink: String, Sendable, Equatable, CaseIterable {
    case scan
    case open

    public static let scheme = "cleanermac"

    public var url: URL {
        URL(string: "\(Self.scheme)://\(rawValue)") ?? URL(fileURLWithPath: "/")
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let host = url.host?.lowercased(),
              let link = WidgetDeepLink(rawValue: host) else {
            return nil
        }
        self = link
    }
}
