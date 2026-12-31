import Foundation

public struct Notified: Codable, Equatable {
    public let resetsAt: Date?

    public init(resetsAt: Date?) {
        self.resetsAt = resetsAt
    }
}

public struct Notice: Equatable {
    public let title: String
    public let body: String
}

public struct NoticeRules {
    public let threshold: Int
    public let onHighUsage: Bool
    public let onReset: Bool

    public init(threshold: Int, onHighUsage: Bool, onReset: Bool) {
        self.threshold = threshold
        self.onHighUsage = onHighUsage
        self.onReset = onReset
    }
}

public func limitNotices(
    account: String, windows: [UsageWindow], notified: inout [String: Notified],
    rules: NoticeRules, now: Date = Date()
) -> [Notice] {
    var notices: [Notice] = []

    for window in windows {
        let percent = window.currentPercent(now: now).rounded()
        let previous = notified[window.label]
        let sameWindow = previous.map { sameReset($0.resetsAt, window.resetsAt) } ?? false

        if percent >= Double(rules.threshold) {
            guard !sameWindow, rules.onHighUsage else { continue }
            notices.append(Notice(
                title: "\(account): \(window.label) usage at \(percentText(percent))",
                body: window.resetsAt.map { "Resets in \(formatDuration($0.timeIntervalSince(now)))" } ?? ""))
            notified[window.label] = Notified(resetsAt: window.resetsAt)
        } else if previous != nil {
            notified[window.label] = nil
            if !sameWindow, rules.onReset {
                notices.append(Notice(
                    title: "\(account): \(window.label) limit reset", body: "Now at \(percentText(percent))"))
            }
        }
    }
    return notices
}
