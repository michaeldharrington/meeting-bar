import Foundation
import MeetingBarCore

protocol HTTPFetching {
    func fetch(_ request: URLRequest) async throws -> Data
}

struct URLSessionFetcher: HTTPFetching {
    func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CalendarError.badStatus
        }
        return data
    }
}

enum CalendarError: Error { case badStatus }

struct CalendarClient {
    private let fetcher: HTTPFetching

    init(fetcher: HTTPFetching = URLSessionFetcher()) {
        self.fetcher = fetcher
    }

    func fetchUpcoming(token: String, now: Date, window: TimeInterval) async throws -> [RawEvent] {
        let request = Self.makeRequest(token: token, now: now, window: window)
        let data = try await fetcher.fetch(request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RawEventList.self, from: data).items
    }

    static func makeRequest(token: String, now: Date, window: TimeInterval) -> URLRequest {
        var components = URLComponents(string:
            "https://www.googleapis.com/calendar/v3/calendars/primary/events")!
        let iso = ISO8601DateFormatter()
        components.queryItems = [
            .init(name: "singleEvents", value: "true"),
            .init(name: "orderBy", value: "startTime"),
            .init(name: "timeMin", value: iso.string(from: now)),
            .init(name: "timeMax", value: iso.string(from: now.addingTimeInterval(window))),
            .init(name: "maxResults", value: "20"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
