import Foundation

/// A source-neutral calendar event. Both EventKit (and any future source) map into this.
public struct CalendarEvent {
    public let id: String
    public let title: String?
    public let start: Date?
    public let end: Date?
    public let isAllDay: Bool
    public let location: String?
    public let notes: String?
    /// Structured meeting links (e.g. EKEvent.url). Checked before location/notes.
    public let conferenceURLs: [String]
    /// Whether the current user has accepted (resolved by the source adapter).
    public let isAccepted: Bool

    public init(id: String, title: String?, start: Date?, end: Date?, isAllDay: Bool,
                location: String?, notes: String?, conferenceURLs: [String], isAccepted: Bool) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.conferenceURLs = conferenceURLs
        self.isAccepted = isAccepted
    }
}
