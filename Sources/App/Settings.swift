import QuotaCore
import SwiftUI

enum DisplayMode: String, CaseIterable {
    case text, bar, both
}

struct AccountConfig: Codable, Equatable {
    var label: String?
    var short: String?
    var color: String?
    var enabled: Bool?
    var panel: Bool?

    var cleanLabel: String { cleanText(label, maxLength: 40) }
    var cleanShort: String { cleanText(short, maxLength: 4) }
    var isEnabled: Bool { enabled ?? true }
    var isInPanel: Bool { panel ?? true }
}

extension AccountConfig {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        label = try? values.decode(String.self, forKey: .label)
        short = try? values.decode(String.self, forKey: .short)
        color = try? values.decode(String.self, forKey: .color)
        enabled = try? values.decode(Bool.self, forKey: .enabled)
        panel = try? values.decode(Bool.self, forKey: .panel)
    }
}

final class Settings: ObservableObject {
    static let percentRange = 1...100
    static let intervalRange = 60...3600

    @AppStorage("refresh-interval") var refreshInterval = 300
    @AppStorage("display-mode") var displayMode = DisplayMode.both
    @AppStorage("panel-metric") var panelMetric = PanelMetric.session
    @AppStorage("show-icon") var showIcon = true
    @AppStorage("show-labels") var showLabels = true
    @AppStorage("colorize") var colorize = true
    @AppStorage("warn-threshold") var warnThreshold = 70
    @AppStorage("critical-threshold") var criticalThreshold = 90
    @AppStorage("notify") var notify = true
    @AppStorage("notify-threshold") var notifyThreshold = 90
    @AppStorage("notify-reset") var notifyReset = true
    @AppStorage("reset-format") var resetFormat = ResetFormat.both
    @AppStorage("auto-detect") var autoDetect = true
    @AppStorage("proxy-url") var proxyURL = ""
    @AppStorage("manual-folders") private var manualFoldersJSON = "[]"
    @AppStorage("account-config") private var accountConfigJSON = "{}"

    var manualFolders: [String] {
        get { decode(manualFoldersJSON) ?? [] }
        set { manualFoldersJSON = encode(newValue) }
    }

    var safeRefreshInterval: TimeInterval {
        TimeInterval(min(max(refreshInterval, Self.intervalRange.lowerBound), Self.intervalRange.upperBound))
    }

    func config(for account: Account) -> AccountConfig {
        accountConfigs[account.key] ?? AccountConfig()
    }

    func updateConfig(for account: Account, _ change: (inout AccountConfig) -> Void) {
        var configs = accountConfigs
        change(&configs[account.key, default: AccountConfig()])
        accountConfigJSON = encode(configs)
    }

    func level(_ percent: Double) -> Level {
        Level(percent: percent, warn: warnThreshold, critical: criticalThreshold)
    }

    private var accountConfigs: [String: AccountConfig] {
        decode(accountConfigJSON) ?? [:]
    }

    private func decode<T: Decodable>(_ json: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private func encode<T: Encodable>(_ value: T) -> String {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
