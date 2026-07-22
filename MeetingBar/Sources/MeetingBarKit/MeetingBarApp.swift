import SwiftUI
import AppKit
import MeetingBarCore

public struct MeetingBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthManager()
    @StateObject private var viewModel = MenuBarViewModel()

    public init() {}

    public var body: some Scene {
        MenuBarExtra {
            DropdownView(auth: auth, viewModel: viewModel)
        } label: {
            if let label = viewModel.barLabel {
                Text(label)
            } else {
                Image(systemName: "calendar")
            }
        }
        .menuBarExtraStyle(.window)
        .onChange(of: auth.isAuthenticated) { authed in
            if authed { wire() }
        }
    }

    private func wire() {
        viewModel.configure {
            let token = try await auth.currentAccessToken()
            let client = CalendarClient()
            let raw = try await client.fetchUpcoming(token: token, now: Date(), window: 6 * 3600)
            return MeetingFilter.eligible(raw, now: Date(), window: 6 * 3600)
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
    @ObservedObject var auth: AuthManager
    @ObservedObject var viewModel: MenuBarViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !auth.isAuthenticated {
                Button("Connect Google Calendar") {
                    Task {
                        do { try await auth.authenticate() }
                        catch { viewModel.errorMessage = "Sign-in failed or timed out. Try again." }
                    }
                }
            } else if let next = viewModel.next {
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

            if let error = viewModel.errorMessage {
                Text(error).font(.caption).foregroundStyle(.orange)
            }

            Divider()
            Button("Refresh") { Task { await viewModel.refresh() } }
            if auth.isAuthenticated {
                Button("Sign out") { auth.signOut() }
            }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(12)
        .frame(width: 260)
    }
}
