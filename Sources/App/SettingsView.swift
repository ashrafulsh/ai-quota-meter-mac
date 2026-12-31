import QuotaCore
import ServiceManagement
import SwiftUI

typealias ViewState = SwiftUI.State

struct AccountsPane: View {
    @ObservedObject var settings: Settings
    @ObservedObject var store: Store
    @ViewState private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("Find Accounts Automatically", isOn: settings.$autoDetect)
            } footer: {
                Text("Folders in your home folder that contain a Claude Code login are added automatically.")
                    .foregroundStyle(.secondary)
            }

            Section {
                if store.accounts?.isEmpty ?? true {
                    Text(store.accounts == nil ? "Looking for accounts…" : "No accounts found").foregroundStyle(.secondary)
                }
                ForEach(store.accounts ?? []) { account in
                    AccountRow(account: account, email: store.email(of: account), settings: settings)
                }
            } header: {
                HStack {
                    Text("Accounts")
                    Spacer()
                    Button("Add Folder…", action: addFolder)
                }
            } footer: {
                if let message { Text(message).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.message = "Select an account folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        guard panel.runModal() == .OK, let dir = panel.url?.path else { return }

        Task {
            let found = await Task.detached { detectAccounts(manualFolders: [dir], autoDetect: false) }.value
            if settings.manualFolders.contains(dir) {
                message = "This folder is already added"
            } else if found.first?.valid != true {
                message = "No Claude Code login in this folder"
            } else {
                settings.manualFolders.append(dir)
                message = "Account added"
            }
        }
    }
}

private struct AccountRow: View {
    let account: Account
    let email: String?
    @ObservedObject var settings: Settings
    @ViewState private var expanded = false

    private var config: AccountConfig { settings.config(for: account) }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            CommitField(title: "Name", saved: config.cleanLabel, clean: { cleanText($0, maxLength: 40) }) { text in
                settings.updateConfig(for: account) { $0.label = text }
            }
            CommitField(title: "Menu Bar Label", saved: config.cleanShort, clean: { cleanText($0, maxLength: 4) }) { text in
                settings.updateConfig(for: account) { $0.short = text }
            }
            LabeledContent("Menu Bar Label Color") {
                if validColor(config.color) == nil {
                    Text("Default").foregroundStyle(.secondary)
                } else {
                    Button("Use Default") { settings.updateConfig(for: account) { $0.color = nil } }
                }
                ColorPicker("Menu Bar Label Color", selection: color, supportsOpacity: false).labelsHidden()
            }
            Toggle("Show in Menu Bar", isOn: toggle(\.panel, config.isInPanel))
            if account.manual {
                LabeledContent("Remove Folder") {
                    Button("Remove", role: .destructive) {
                        settings.manualFolders.removeAll { $0 == account.dir }
                    }
                }
            }
        } label: {
            Toggle(isOn: toggle(\.enabled, config.isEnabled)) {
                Text(account.title(label: config.cleanLabel, email: email))
                Text(subtitle)
            }
        }
    }

    private var subtitle: String {
        [shortPath(account.dir), account.valid ? nil : "no login found", account.manual ? "added manually" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var color: Binding<Color> {
        Binding {
            Color(nsColor: NSColor(hex: config.color) ?? .white)
        } set: { picked in
            settings.updateConfig(for: account) { $0.color = NSColor(picked).hex }
        }
    }

    private func toggle(_ field: WritableKeyPath<AccountConfig, Bool?>, _ value: Bool) -> Binding<Bool> {
        Binding { value } set: { isOn in
            settings.updateConfig(for: account) { $0[keyPath: field] = isOn }
        }
    }
}

private struct CommitField: View {
    let title: String
    let saved: String
    var prompt = "Default"
    let clean: (String) -> String?
    let commit: (String) -> Void

    @ViewState private var text = ""
    @ViewState private var invalid = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .foregroundStyle(invalid ? Color.red : Color.primary)
            .focused($focused)
            .onAppear { text = saved }
            .onSubmit(save)
            .onChange(of: focused) { isFocused in
                if !isFocused { save() }
            }
            .onDisappear(perform: save)
    }

    private func save() {
        guard let cleaned = clean(text) else {
            invalid = true
            return
        }
        invalid = false
        text = cleaned
        if cleaned != saved { commit(cleaned) }
    }
}

private struct NumberRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    private var clamped: Binding<Int> {
        Binding { value } set: { value = min(max($0, range.lowerBound), range.upperBound) }
    }

    var body: some View {
        LabeledContent(title) {
            TextField(title, value: clamped, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
            Stepper(title, value: clamped, in: range, step: step).labelsHidden()
        }
    }
}

struct DisplayPane: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Form {
            Section("Menu Bar") {
                Picker("Show", selection: settings.$displayMode) {
                    Text("Percentage").tag(DisplayMode.text)
                    Text("Bar").tag(DisplayMode.bar)
                    Text("Bar and Percentage").tag(DisplayMode.both)
                }
                Picker("Limit", selection: settings.$panelMetric) {
                    Text("5-Hour").tag(PanelMetric.session)
                    Text("Weekly").tag(PanelMetric.weekly)
                    Text("5-Hour and Weekly").tag(PanelMetric.both)
                    Text("Highest").tag(PanelMetric.highest)
                }
                Toggle("Show Icon", isOn: settings.$showIcon)
                Toggle(isOn: settings.$showLabels) {
                    Text("Show Account Labels")
                    Text("Only shown when there is more than one account")
                }
                Toggle("Color by Usage", isOn: settings.$colorize)
            }
            Section {
                NumberRow(title: "Warning Level (%)", value: settings.$warnThreshold, range: Settings.percentRange)
                NumberRow(title: "Critical Level (%)", value: settings.$criticalThreshold, range: Settings.percentRange)
            } header: {
                Text("Levels")
            } footer: {
                Text("Usage turns yellow at the warning level and red at the critical level.").foregroundStyle(.secondary)
            }
            Section("Menu") {
                Picker("Reset Time", selection: settings.$resetFormat) {
                    Text("Countdown").tag(ResetFormat.relative)
                    Text("Clock Time").tag(ResetFormat.absolute)
                    Text("Countdown and Clock Time").tag(ResetFormat.both)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct GeneralPane: View {
    @ObservedObject var settings: Settings
    @ViewState private var openAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at Login", isOn: Binding { openAtLogin } set: { setOpenAtLogin($0) })
            } footer: {
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section {
                NumberRow(
                    title: "Interval (Seconds)", value: settings.$refreshInterval, range: Settings.intervalRange, step: 30)
            } header: {
                Text("Refresh")
            } footer: {
                Text("Usage also updates when Claude Code renews its login.").foregroundStyle(.secondary)
            }
            Section("Notifications") {
                Toggle(isOn: settings.$notify) {
                    Text("High Usage")
                    Text("Once per limit window")
                }
                NumberRow(title: "Notification Level (%)", value: settings.$notifyThreshold, range: Settings.percentRange)
                Toggle(isOn: settings.$notifyReset) {
                    Text("Limit Reset")
                    Text("After a high usage notification")
                }
            }
            Section {
                CommitField(title: "Proxy URL", saved: settings.proxyURL, prompt: "None", clean: validProxy) { settings.proxyURL = $0 }
            } header: {
                Text("Network")
            } footer: {
                Text("Leave the proxy empty to connect directly. HTTP and SOCKS proxies without a password work.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { openAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func validProxy(_ text: String) -> String? {
        let url = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.isEmpty || Proxy.dictionary(for: url) != nil ? url : nil
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.set(enabled)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

enum LoginItem {
    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
