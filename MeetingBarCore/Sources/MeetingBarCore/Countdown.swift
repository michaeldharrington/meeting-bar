import Foundation

public enum Countdown {
    /// "2h 5m" when >= 1h out, "12m" when < 1h, "now" when under a minute or already started.
    public static func label(from now: Date, to start: Date) -> String {
        let remaining = start.timeIntervalSince(now)
        if remaining < 60 { return "now" }
        let totalMinutes = Int(remaining) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
