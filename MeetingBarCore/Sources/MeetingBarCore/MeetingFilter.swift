import Foundation

public enum MeetingFilter {
    public static func eligible(_ events: [RawEvent],
                                now: Date,
                                window: TimeInterval) -> [Meeting] {
        let cutoff = now.addingTimeInterval(window)

        return events.compactMap { event -> Meeting? in
            // Not all-day: must have timed start and end.
            guard let start = event.start.dateTime, let end = event.end.dateTime else { return nil }
            // Has a Zoom link.
            guard let zoomURL = ZoomLinkExtractor.zoomURL(for: event) else { return nil }
            // Accepted: self-attendee accepted, or no attendees (self-organized).
            guard isAccepted(event) else { return nil }
            // Not ended, and starts within the window.
            guard end > now, start < cutoff else { return nil }

            return Meeting(
                id: event.id,
                title: event.summary ?? "(no title)",
                start: start,
                end: end,
                zoomURL: zoomURL
            )
        }
        .sorted { $0.start < $1.start }
    }

    private static func isAccepted(_ event: RawEvent) -> Bool {
        guard let attendees = event.attendees, !attendees.isEmpty else { return true }
        if let selfAttendee = attendees.first(where: { $0.isSelf == true }) {
            return selfAttendee.responseStatus == "accepted"
        }
        return false
    }
}
