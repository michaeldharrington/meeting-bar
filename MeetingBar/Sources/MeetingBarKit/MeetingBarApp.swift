import SwiftUI
import AppKit
import EventKit
import MeetingBarCore

public struct MeetingBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var calendar = EventKitClient()
    @StateObject private var viewModel = MenuBarViewModel()

    public init() {}

    public var body: some Scene {
        MenuBarExtra {
            DropdownView(calendar: calendar, viewModel: viewModel)
        } label: {
            barLabel
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var barLabel: some View {
        Group {
            if let text = viewModel.barLabel {
                Text(text)
            } else {
                Image(systemName: "calendar")
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            if calendar.granted { wire() }
        }
        .onChange(of: calendar.status) { _, newStatus in
            if newStatus == .fullAccess { wire() }
        }
    }

    private func wire() {
        viewModel.configure {
            let events = calendar.fetchUpcoming(now: Date(), window: 6 * 3600)
            return MeetingFilter.eligible(events, now: Date(), window: 6 * 3600)
        }
        viewModel.start()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct DropdownView: View {
    @ObservedObject var calendar: EventKitClient
    @ObservedObject var viewModel: MenuBarViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch calendar.status {
            case .notDetermined:
                Text("Meeting Bar needs access to your calendar.")
                    .foregroundStyle(.secondary)
                Button("Enable Calendar Access") { Task { await calendar.requestAccess() } }
            case .denied, .restricted:
                Text("Calendar access is off. Turn it on in System Settings → Privacy & Security → Calendars, then reopen this menu.")
                    .foregroundStyle(.secondary)
            default:
                if let next = viewModel.next {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(next.title).font(.headline)
                        Text(next.start.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(.secondary)
                        Button("Join Zoom") { NSWorkspace.shared.open(next.zoomURL) }
                            .buttonStyle(.borderedProminent)
                    }
                    if viewModel.upcoming.count > 1 {
                        Divider()
                        Text("Later today").font(.caption).foregroundStyle(.secondary)
                        ForEach(viewModel.upcoming.dropFirst(), id: \.id) { m in
                            Button {
                                NSWorkspace.shared.open(m.zoomURL)
                            } label: {
                                HStack {
                                    Text(m.title)
                                    Spacer()
                                    Text(m.start.formatted(date: .omitted, time: .shortened))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("No Zoom meetings in the next 6 hours.")
                        .foregroundStyle(.secondary)
                }
            }

            if let error = viewModel.errorMessage {
                Text(error).font(.caption).foregroundStyle(.orange)
            }

            Divider()
            Button("Refresh") { Task { await viewModel.refresh() } }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(12)
        .frame(width: 260)
    }
}
