import Foundation

/// The ways Amino writes times.
enum TimeText {
    /// Chat list: "a moment ago", "8 minutes ago", "3 hours ago", "Yesterday", "Dec 12".
    static func relative(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "" }
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "a moment ago" }
        if seconds < 3600 { let m = Int(seconds / 60); return m == 1 ? "a minute ago" : "\(m) minutes ago" }
        if seconds < 86_400, Calendar.current.isDateInToday(date) { let h = Int(seconds / 3600); return h == 1 ? "an hour ago" : "\(h) hours ago" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        if seconds < 6 * 86_400 { return date.formatted(.dateTime.weekday(.wide)) }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Chat separators: "1:54 AM", "Yesterday at 1:02 AM", "Sat 10:28 AM", "Dec 2 at 9:31 PM".
    static func separator(_ date: Date, now: Date = Date()) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return time }
        if calendar.isDateInYesterday(date) { return "Yesterday at \(time)" }
        if now.timeIntervalSince(date) < 6 * 86_400 { return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)" }
        return "\(date.formatted(.dateTime.month(.abbreviated).day())) at \(time)"
    }
}
