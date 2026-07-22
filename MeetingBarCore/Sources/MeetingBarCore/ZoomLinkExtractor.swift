import Foundation

public enum ZoomLinkExtractor {
    /// Matches Zoom join (/j/), personal room (/my/), and webinar (/w/) links.
    private static let pattern = #"https://[a-z0-9.-]*zoom\.us/(?:j|my|w)/[^\s"'<>]+"#

    public static func zoomURL(for event: RawEvent) -> URL? {
        // 1. Structured conference data (first entry point whose URI is a Zoom link).
        if let entryPoints = event.conferenceData?.entryPoints {
            for point in entryPoints {
                if let uri = point.uri, let url = firstMatch(in: uri) {
                    return url
                }
            }
        }
        // 2. Location field.
        if let location = event.location, let url = firstMatch(in: location) {
            return url
        }
        // 3. Description field.
        if let description = event.description, let url = firstMatch(in: description) {
            return url
        }
        return nil
    }

    private static func firstMatch(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let matchRange = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[matchRange]))
    }
}
