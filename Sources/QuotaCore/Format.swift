import Foundation

public enum Level: String {
    case ok, warn, critical

    public init(percent: Double, warn: Int, critical: Int) {
        if percent >= Double(critical) {
            self = .critical
        } else if percent >= Double(warn) {
            self = .warn
        } else {
            self = .ok
        }
    }
}

public func percentText(_ percent: Double) -> String {
    "\(Int(percent.rounded()))%"
}

public func formatDuration(_ seconds: TimeInterval) -> String {
    guard seconds > 0 else { return "now" }

    let minutes = Int(seconds / 60)
    let hours = minutes / 60
    let days = hours / 24

    if days > 0 { return "\(days)d \(hours % 24)h" }
    if hours > 0 { return "\(hours)h \(minutes % 60)m" }
    return "\(max(1, minutes))m"
}

public func formatAgo(_ date: Date, now: Date = Date()) -> String {
    let elapsed = now.timeIntervalSince(date)
    return elapsed < 60 ? "just now" : "\(formatDuration(elapsed)) ago"
}

public enum ResetFormat: String, CaseIterable {
    case relative, absolute, both
}

public func resetText(
    _ resetsAt: Date, format: ResetFormat, now: Date = Date(),
    calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent
) -> String {
    guard resetsAt > now else { return "Reset, waiting for new data" }

    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = locale
    formatter.setLocalizedDateFormatFromTemplate(calendar.isDate(resetsAt, inSameDayAs: now) ? "jmm" : "EEEjmm")

    let clock = formatter.string(from: resetsAt)
    let countdown = "Resets in \(formatDuration(resetsAt.timeIntervalSince(now)))"
    switch format {
    case .relative: return countdown
    case .absolute: return "Resets \(clock)"
    case .both: return "\(countdown) (\(clock))"
    }
}

public func shortPath(_ path: String, home: String = NSHomeDirectory()) -> String {
    guard path == home || path.hasPrefix(home + "/") else { return path }
    return "~" + path.dropFirst(home.count)
}

public func cleanText(_ value: String?, maxLength: Int) -> String {
    let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return String(trimmed.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
}

public func validColor(_ value: String?) -> String? {
    guard let value, value.range(of: "^#[0-9a-fA-F]{6}\\z", options: .regularExpression) != nil else { return nil }
    return value.lowercased()
}
