import Foundation
import SwiftUI
import MeetingBarCore

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published private(set) var upcoming: [Meeting] = []
    @Published private(set) var barLabel: String?
    @Published var errorMessage: String?

    var isIdle: Bool { upcoming.isEmpty }
    var next: Meeting? { upcoming.first }

    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var fetch: (() async throws -> [Meeting])?

    /// Wire in the real data source (called from the App with a live closure).
    func configure(fetch: @escaping () async throws -> [Meeting]) {
        self.fetch = fetch
    }

    /// Pure state update — used by tests and by refresh().
    func update(meetings: [Meeting], now: Date) {
        upcoming = meetings
        recomputeLabel(now: now)
    }

    private func recomputeLabel(now: Date) {
        guard let next else { barLabel = nil; return }
        barLabel = "\(next.title) · \(Countdown.label(from: now, to: next.start))"
    }

    func refresh() async {
        guard let fetch else { return }
        do {
            let meetings = try await fetch()
            errorMessage = nil
            update(meetings: meetings, now: Date())
        } catch {
            errorMessage = "Couldn't reach Google Calendar."
        }
    }

    func start() {
        pollTimer?.invalidate()
        tickTimer?.invalidate()
        Task { await refresh() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recomputeLabel(now: Date()) }
        }
    }
}
