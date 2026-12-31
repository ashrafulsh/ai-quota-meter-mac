import Combine
import Network
import QuotaCore
import UserNotifications

struct SavedUsage: Codable {
    var windows: [UsageWindow]
    var fetchedAt: Date
    var email: String?
    var plan: String?
    var notified: [String: Notified]
}

struct AccountState {
    var usage: SavedUsage?
    var attemptAt = Date.distantPast
    var error: QuotaError?
    var busy = false
    var pending = false
}

struct Entry: Identifiable {
    let account: Account
    let config: AccountConfig
    let state: AccountState

    var id: String { account.key }
    var title: String { account.title(label: config.cleanLabel, email: state.usage?.email) }

    var shortLabel: String {
        guard config.cleanShort.isEmpty else { return config.cleanShort }
        let name = config.cleanLabel.isEmpty ? account.defaultLabel : config.cleanLabel
        return name.prefix(1).uppercased()
    }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var accounts: [Account]?
    @Published private var states: [String: AccountState] = [:]

    private struct Cache: Codable {
        var version = 1
        var accounts: [String: SavedUsage]
    }

    private static let loginCheckInterval: TimeInterval = 10

    private let settings: Settings
    private let cacheFile: URL
    private let network = NWPathMonitor()
    private var client: UsageClient
    private var refreshTimer: Timer?
    private var loginTimer: Timer?
    private var loginVersions: [String: [Double]] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var scanNumber = 0
    private var forceAfterScan = false
    private var applied: (interval: TimeInterval, proxy: String, folders: [String], autoDetect: Bool, enabled: [String])

    init(settings: Settings) {
        self.settings = settings
        client = UsageClient(proxy: settings.proxyURL)
        applied = (settings.safeRefreshInterval, settings.proxyURL, settings.manualFolders, settings.autoDetect, [])
        cacheFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(Bundle.main.bundleIdentifier ?? "ai-quota-meter")/state.json")
    }

    func start() {
        loadCache()
        refresh(force: false)
        startRefreshTimer()

        loginTimer = repeatingTimer(every: Self.loginCheckInterval) { [weak self] in self?.checkLogins() }

        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.applySettings() } }
            .store(in: &subscriptions)

        network.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            MainActor.assumeIsolated { self?.retryNetworkErrors() }
        }
        network.start(queue: .main)
    }

    var entries: [Entry]? {
        accounts?.map { Entry(account: $0, config: settings.config(for: $0), state: states[$0.key] ?? AccountState()) }
            .filter(\.config.isEnabled)
    }

    func email(of account: Account) -> String? {
        states[account.key]?.usage?.email
    }

    func refresh(force: Bool) {
        scanNumber += 1
        forceAfterScan = forceAfterScan || force
        let scan = scanNumber
        let folders = settings.manualFolders
        let autoDetect = settings.autoDetect

        Task {
            let found = await Task.detached { detectAccounts(manualFolders: folders, autoDetect: autoDetect) }.value
            guard scan == scanNumber else { return }
            accounts = found
            applied.enabled = enabledKeys
            let force = forceAfterScan
            forceAfterScan = false
            refreshVisible(force: force)
            checkLogins()
        }
    }

    private var enabledKeys: [String] {
        (entries ?? []).map(\.account.key)
    }

    private func refreshVisible(force: Bool) {
        for entry in entries ?? [] {
            refreshAccount(entry.account, force: force)
        }
    }

    private func repeatingTimer(every interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { action() } }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = repeatingTimer(every: settings.safeRefreshInterval) { [weak self] in self?.refresh(force: false) }
    }

    private func applySettings() {
        if applied.interval != settings.safeRefreshInterval {
            applied.interval = settings.safeRefreshInterval
            startRefreshTimer()
        }
        if applied.proxy != settings.proxyURL {
            applied.proxy = settings.proxyURL
            client = UsageClient(proxy: settings.proxyURL)
            refresh(force: true)
        }
        if applied.folders != settings.manualFolders || applied.autoDetect != settings.autoDetect {
            applied.folders = settings.manualFolders
            applied.autoDetect = settings.autoDetect
            refresh(force: false)
        }
        if applied.enabled != enabledKeys {
            applied.enabled = enabledKeys
            refreshVisible(force: false)
        }
    }

    private func retryNetworkErrors() {
        for entry in entries ?? [] where entry.state.error?.kind == .network {
            refreshAccount(entry.account, force: true)
        }
    }

    private func checkLogins() {
        let visible = (entries ?? []).map(\.account)
        Task {
            let versions = await Task.detached {
                let items = Keychain.system.items()
                return visible.map { loginVersion(dir: $0.dir, keychainItems: items) }
            }.value

            for (account, version) in zip(visible, versions) {
                let previous = loginVersions.updateValue(version, forKey: account.key)
                if let previous, previous != version { refreshAccount(account, force: true) }
            }
        }
    }

    private func isDue(_ state: AccountState) -> Bool {
        guard state.error?.kind != .auth else { return false }
        return Date().timeIntervalSince(state.attemptAt) >= settings.safeRefreshInterval * 0.9
    }

    private func refreshAccount(_ account: Account, force: Bool) {
        var state = states[account.key] ?? AccountState()
        if state.busy {
            state.pending = state.pending || force
            states[account.key] = state
            return
        }
        guard force || isDue(state) else { return }

        state.busy = true
        state.attemptAt = Date()
        states[account.key] = state

        Task {
            let result = await fetch(account, previous: state.usage)
            finishRefresh(account, result)
        }
    }

    private func fetch(_ account: Account, previous: SavedUsage?) async -> Result<SavedUsage, QuotaError> {
        let client = client
        let (version, credentials) = await Task.detached {
            (loginVersion(dir: account.dir, keychainItems: Keychain.system.items()), readCredentials(dir: account.dir))
        }.value
        loginVersions[account.key] = version
        guard let credentials else { return .failure(QuotaError("No Claude Code login in this folder.")) }
        if let expiresAt = credentials.expiresAt, expiresAt <= Date() {
            return .failure(QuotaError("Token expired. Open Claude Code to renew it."))
        }

        do {
            let windows = try await client.fetchUsage(credentials)
            var email = previous?.email
            if email == nil { email = await client.fetchEmail(credentials) }
            return .success(SavedUsage(
                windows: windows, fetchedAt: Date(), email: email, plan: credentials.plan,
                notified: previous?.notified ?? [:]))
        } catch {
            return .failure(error as? QuotaError ?? QuotaError(error.localizedDescription))
        }
    }

    private func finishRefresh(_ account: Account, _ result: Result<SavedUsage, QuotaError>) {
        guard var state = states[account.key] else { return }
        let retry = state.pending
        state.busy = false
        state.pending = false

        switch result {
        case .success(var usage):
            let title = account.title(label: settings.config(for: account).cleanLabel, email: usage.email)
            let rules = NoticeRules(
                threshold: settings.notifyThreshold, onHighUsage: settings.notify, onReset: settings.notifyReset)
            limitNotices(account: title, windows: usage.windows, notified: &usage.notified, rules: rules)
                .forEach(post)
            state.usage = usage
            state.error = nil
        case .failure(let error):
            state.error = error
        }

        states[account.key] = state
        if state.error == nil { saveCache() }
        if retry { refreshAccount(account, force: true) }
    }

    private func post(_ notice: Notice) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)


        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            try? await center.add(request)
        }
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheFile),
              let cache = try? JSONDecoder().decode(Cache.self, from: data), cache.version == 1 else { return }
        states = cache.accounts.mapValues { AccountState(usage: $0, attemptAt: $0.fetchedAt) }
    }

    private func saveCache() {
        let cache = Cache(accounts: states.compactMapValues(\.usage))
        do {
            try FileManager.default.createDirectory(
                at: cacheFile.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(cache).write(to: cacheFile, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheFile.path)
        } catch {
            NSLog("AI Quota Meter: cannot write the cache: \(error.localizedDescription)")
        }
    }
}
