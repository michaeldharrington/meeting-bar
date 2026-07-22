import Foundation
import EventKit
import MeetingBarCore

@MainActor
final class EventKitClient: ObservableObject {
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

    private let store = EKEventStore()

    var granted: Bool { status == .fullAccess }

    /// Prompts for calendar access (macOS 14+ full-access API) and refreshes status.
    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        status = EKEventStore.authorizationStatus(for: .event)
    }

    /// Fetches events across all calendars in [now, now+window] and maps them to CalendarEvent.
    func fetchUpcoming(now: Date, window: TimeInterval) -> [CalendarEvent] {
        guard granted else { return [] }
        let predicate = store.predicateForEvents(withStart: now,
                                                 end: now.addingTimeInterval(window),
                                                 calendars: nil)
        return store.events(matching: predicate).map(Self.adapt)
    }

    /// Maps an EventKit event into the source-neutral CalendarEvent.
    static func adapt(_ ek: EKEvent) -> CalendarEvent {
        let accepted: Bool
        if let attendees = ek.attendees, !attendees.isEmpty {
            if let me = attendees.first(where: { $0.isCurrentUser }) {
                accepted = me.participantStatus == .accepted
            } else {
                accepted = false
            }
        } else {
            accepted = true // self-organized / no attendees
        }
        return CalendarEvent(
            id: ek.eventIdentifier ?? ek.calendarItemIdentifier,
            title: ek.title,
            start: ek.startDate,
            end: ek.endDate,
            isAllDay: ek.isAllDay,
            location: ek.location,
            notes: ek.notes,
            conferenceURLs: [ek.url?.absoluteString].compactMap { $0 },
            isAccepted: accepted
        )
    }
}
