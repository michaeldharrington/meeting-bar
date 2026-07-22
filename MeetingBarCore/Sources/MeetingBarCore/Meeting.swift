import Foundation

public struct Meeting: Equatable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let zoomURL: URL

    public init(id: String, title: String, start: Date, end: Date, zoomURL: URL) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.zoomURL = zoomURL
    }
}
