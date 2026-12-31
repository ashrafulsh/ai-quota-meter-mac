import CryptoKit
import Foundation

public struct Credentials: Equatable {
    public let token: String
    public let expiresAt: Date?
    public let plan: String?
}

public struct Account: Equatable, Identifiable {
    public let dir: String
    public let manual: Bool
    public let valid: Bool

    public var key: String { "claude:\(dir)" }
    public var id: String { key }

    public init(dir: String, manual: Bool, valid: Bool) {
        self.dir = dir
        self.manual = manual
        self.valid = valid
    }

    public var defaultLabel: String {
        var name = (dir as NSString).lastPathComponent
        if name.hasPrefix(".") { name.removeFirst() }
        guard name.hasPrefix("claude") else { return name }
        let suffix = name.dropFirst("claude".count).drop { "-_.".contains($0) }
        return suffix.isEmpty ? "default" : String(suffix)
    }

    public func title(label: String, email: String?) -> String {
        if !label.isEmpty { return label }
        return email ?? defaultLabel
    }
}

public func parseCredentials(_ data: Data) -> Credentials? {
    guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let oauth = json["claudeAiOauth"] as? [String: Any],
          let token = oauth["accessToken"] as? String, token.hasPrefix("sk-ant-") else { return nil }

    let expiresAt = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    return Credentials(token: token, expiresAt: expiresAt, plan: oauth["subscriptionType"] as? String)
}

public func keychainService(dir: String, home: String = NSHomeDirectory()) -> String {
    let base = "Claude Code-credentials"
    guard dir != "\(home)/.claude" else { return base }
    let digest = SHA256.hash(data: Data(dir.precomposedStringWithCanonicalMapping.utf8))
    return base + "-" + digest.prefix(4).map { String(format: "%02x", $0) }.joined()
}

private let maxLoginFileSize = 64 * 1024

private func loginFilePath(_ dir: String) -> String {
    "\(dir)/.credentials.json"
}

private func regularFileInfo(_ path: String) -> stat? {
    var info = stat()
    guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= maxLoginFileSize else { return nil }
    return info
}

private func readLoginFile(_ dir: String) -> (credentials: Credentials, id: String)? {
    let path = loginFilePath(dir)
    guard let info = regularFileInfo(path),
          let data = FileManager.default.contents(atPath: path),
          let credentials = parseCredentials(data) else { return nil }
    return (credentials, "\(info.st_dev):\(info.st_ino)")
}

public func readCredentials(dir: String, keychain: Keychain = .system, home: String = NSHomeDirectory()) -> Credentials? {
    if let data = keychain.password(keychainService(dir: dir, home: home)), let credentials = parseCredentials(data) {
        return credentials
    }
    return readLoginFile(dir)?.credentials
}

public func loginVersion(dir: String, keychainItems: [String: Date], home: String = NSHomeDirectory()) -> [Double] {
    let keychainDate = keychainItems[keychainService(dir: dir, home: home)]?.timeIntervalSince1970 ?? 0
    let file = regularFileInfo(loginFilePath(dir))
    let fileDate = file.map { Double($0.st_mtimespec.tv_sec) + Double($0.st_mtimespec.tv_nsec) / 1e9 } ?? 0
    return [keychainDate, fileDate]
}

private let privacyProtectedFolders: Set<String> = [
    ".Trash", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public",
]

private func homeFolders(_ home: String) -> [String] {
    var homeInfo = stat()
    guard stat(home, &homeInfo) == 0 else { return [] }

    var folders: [String] = []
    var links: [String] = []
    for name in (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [] {
        guard !privacyProtectedFolders.contains(name) else { continue }

        let path = "\(home)/\(name)"
        let isLink = (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_dev == homeInfo.st_dev else { continue }

        if isLink { links.append(path) } else { folders.append(path) }
    }
    return folders.sorted() + links.sorted()
}

public func detectAccounts(
    manualFolders: [String], autoDetect: Bool,
    keychain: Keychain = .system, home: String = NSHomeDirectory()
) -> [Account] {
    let keychainItems = keychain.items()
    let candidates = manualFolders.map { ($0, true) } + (autoDetect ? homeFolders(home).map { ($0, false) } : [])
    var accounts: [Account] = []
    var seen: Set<String> = []

    for (dir, manual) in candidates where dir.hasPrefix("/") {
        let service = keychainService(dir: dir, home: home)
        let loginIds = [keychainItems[service] == nil ? nil : service, readLoginFile(dir)?.id].compactMap { $0 }
        let ids = loginIds.isEmpty ? [dir] : loginIds

        guard manual || !loginIds.isEmpty, seen.isDisjoint(with: ids) else { continue }
        seen.formUnion(ids)
        accounts.append(Account(dir: dir, manual: manual, valid: !loginIds.isEmpty))
    }

    func rank(_ account: Account) -> Int {
        (account.dir as NSString).lastPathComponent == ".claude" ? 0 : 1
    }
    return accounts.sorted {
        rank($0) == rank($1) ? $0.dir.localizedCompare($1.dir) == .orderedAscending : rank($0) < rank($1)
    }
}
