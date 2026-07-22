import Foundation

public enum MeetingFilter {
    public static func eligible(_ events: [CalendarEvent],
                                now: Date,
                                window: TimeInterval) -> [Meeting] {
        let cutoff = now.addingTimeInterval(window)

        return events.compactMap { event -> Meeting? in
            // Not all-day, and has timed start/end.
            guard !event.isAllDay, let start = event.start, let end = event.end else { return nil }
            // Has a Zoom link.
            guard let zoomURL = ZoomLinkExtractor.zoomURL(for: event) else { return nil }
            // Accepted (resolved upstream).
            guard event.isAccepted else { return nil }
            // Not ended, and starts within the window.
            guard end > now, start < cutoff else { return nil }

            return Meeting(
                id: event.id,
                title: event.title ?? "(no title)",
                start: start,
                end: end,
                zoomURL: zoomURL
            )
        }
        .sorted { $0.start < $1.start }
    }
}
