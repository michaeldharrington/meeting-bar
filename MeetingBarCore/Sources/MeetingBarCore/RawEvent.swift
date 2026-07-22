import Foundation

public struct RawEventList: Decodable {
    public let items: [RawEvent]

    public init(items: [RawEvent]) {
        self.items = items
    }
}

public struct RawEvent: Decodable {
    public let id: String
    public let summary: String?
    public let status: String?
    public let start: EventDate
    public let end: EventDate
    public let location: String?
    public let description: String?
    public let conferenceData: ConferenceData?
    public let attendees: [Attendee]?

    public init(
        id: String,
        summary: String? = nil,
        status: String? = nil,
        start: EventDate,
        end: EventDate,
        location: String? = nil,
        description: String? = nil,
        conferenceData: ConferenceData? = nil,
        attendees: [Attendee]? = nil
    ) {
        self.id = id
        self.summary = summary
        self.status = status
        self.start = start
        self.end = end
        self.location = location
        self.description = description
        self.conferenceData = conferenceData
        self.attendees = attendees
    }
}

public struct EventDate: Decodable {
    /// RFC3339 timestamp for timed events; nil for all-day events.
    public let dateTime: Date?
    /// "YYYY-MM-DD" for all-day events; nil for timed events.
    public let date: String?

    public init(dateTime: Date? = nil, date: String? = nil) {
        self.dateTime = dateTime
        self.date = date
    }
}

public struct ConferenceData: Decodable {
    public let entryPoints: [EntryPoint]?

    public init(entryPoints: [EntryPoint]? = nil) {
        self.entryPoints = entryPoints
    }
}

public struct EntryPoint: Decodable {
    public let entryPointType: String?
    public let uri: String?

    public init(entryPointType: String? = nil, uri: String? = nil) {
        self.entryPointType = entryPointType
        self.uri = uri
    }
}

public struct Attendee: Decodable {
    public let isSelf: Bool?
    public let responseStatus: String?

    enum CodingKeys: String, CodingKey {
        case isSelf = "self"
        case responseStatus
    }

    public init(isSelf: Bool? = nil, responseStatus: String? = nil) {
        self.isSelf = isSelf
        self.responseStatus = responseStatus
    }
}
