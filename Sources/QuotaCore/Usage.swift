import Foundation

public struct QuotaError: Error, Equatable {
    public enum Kind { case auth, network, other }

    public let message: String
    public let kind: Kind

    public init(_ message: String, kind: Kind = .other) {
        self.message = message
        self.kind = kind
    }

    public init(status: Int) {
        switch status {
        case 401, 403: self.init("Login rejected. Log in again with Claude Code.", kind: .auth)
        case 429: self.init("Too many requests, will try again later")
        default: self.init("Usage API returned HTTP \(status)")
        }
    }
}

public struct UsageWindow: Codable, Equatable {
    public enum Kind: String, Codable { case session, weekly, model }

    public let label: String
    public let kind: Kind
    public let percent: Double
    public let resetsAt: Date?

    public init(label: String, kind: Kind, percent: Double, resetsAt: Date?) {
        self.label = label
        self.kind = kind
        self.percent = percent
        self.resetsAt = resetsAt
    }

    public func currentPercent(now: Date = Date()) -> Double {
        if let resetsAt, resetsAt <= now { return 0 }
        return percent
    }
}

public enum PanelMetric: String, CaseIterable {
    case session, weekly, both, highest
}

public func parseUsage(_ data: Data) throws -> [UsageWindow] {
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    var windows: [UsageWindow] = []

    let fields: [(String, String, UsageWindow.Kind)] = [
        ("five_hour", "5-hour", .session),
        ("seven_day", "7-day", .weekly),
    ]
    for (field, label, kind) in fields {
        guard let usage = json[field] as? [String: Any], let percent = number(usage["utilization"]) else { continue }
        windows.append(UsageWindow(label: label, kind: kind, percent: percent, resetsAt: parseDate(usage["resets_at"])))
    }

    for limit in json["limits"] as? [[String: Any]] ?? [] {
        guard limit["group"] as? String == "weekly",
              let model = modelName(limit["scope"]),
              let percent = number(limit["percent"]) else { continue }
        windows.append(UsageWindow(
            label: "7-day · \(model)", kind: .model, percent: percent, resetsAt: parseDate(limit["resets_at"])))
    }

    guard !windows.isEmpty else { throw QuotaError("Unexpected response from the usage API") }
    return windows
}

private func number(_ value: Any?) -> Double? {
    guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
    return value.doubleValue
}

private func parseDate(_ value: Any?) -> Date? {
    guard let text = value as? String else { return nil }
    let wholeSeconds = text.replacingOccurrences(of: "\\.\\d+", with: "", options: .regularExpression)
    return ISO8601DateFormatter().date(from: wholeSeconds)
}

private func modelName(_ scope: Any?) -> String? {
    if let name = scope as? String {
        let cleaned = cleanText(name, maxLength: 40)
        return cleaned.isEmpty ? nil : cleaned
    }
    guard let scope = scope as? [String: Any] else { return nil }
    return ["display_name", "name", "model"].lazy.compactMap { modelName(scope[$0]) }.first
}

public func panelValues(_ windows: [UsageWindow], metric: PanelMetric, now: Date = Date()) -> [Double] {
    let session = windows.first { $0.kind == .session }?.currentPercent(now: now)
    let weekly = windows.first { $0.kind == .weekly }?.currentPercent(now: now)

    switch metric {
    case .session: return [session ?? weekly].compactMap { $0 }
    case .weekly: return [weekly ?? session].compactMap { $0 }
    case .both: return [session, weekly].compactMap { $0 }
    case .highest: return [windows.map { $0.currentPercent(now: now) }.max()].compactMap { $0 }
    }
}

public func sameReset(_ a: Date?, _ b: Date?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return abs(a.timeIntervalSince(b)) < 5 * 60
}
