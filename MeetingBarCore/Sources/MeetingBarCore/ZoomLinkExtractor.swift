import Foundation

public enum ZoomLinkExtractor {
    /// Matches Zoom join (/j/), personal room (/my/), and webinar (/w/) links.
    private static let pattern = #"https://[a-z0-9.-]*zoom\.us/(?:j|my|w)/[^\s"'<>]+"#

    public static func zoomURL(for event: CalendarEvent) -> URL? {
        // 1. Structured conference links (first that matches).
        for uri in event.conferenceURLs {
            if let url = firstMatch(in: uri) { return url }
        }
        // 2. Location field.
        if let location = event.location, let url = firstMatch(in: location) { return url }
        // 3. Notes field.
        if let notes = event.notes, let url = firstMatch(in: notes) { return url }
        return nil
    }

    private static func firstMatch(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let matchRange = Range(match.range, in: text),
              let url = URL(string: String(text[matchRange])),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "zoom.us" || host.hasSuffix(".zoom.us")
        else { return nil }
        return url
    }
}
