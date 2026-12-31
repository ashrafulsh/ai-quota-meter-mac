import Foundation
import Security

public struct Keychain {
    public let items: () -> [String: Date]
    public let password: (String) -> Data?

    public init(items: @escaping () -> [String: Date], password: @escaping (String) -> Data?) {
        self.items = items
        self.password = password
    }

    public static let system = Keychain(items: listLoginItems, password: readWithSecurityTool)
}

private func listLoginItems() -> [String: Date] {
    let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecMatchLimit: kSecMatchLimitAll,
        kSecReturnAttributes: true,
    ]
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
          let items = result as? [[CFString: Any]] else { return [:] }

    var dates: [String: Date] = [:]
    for item in items {
        guard let service = item[kSecAttrService] as? String, service.hasPrefix("Claude Code-credentials") else { continue }
        let modified = item[kSecAttrModificationDate] as? Date ?? .distantPast
        dates[service] = max(modified, dates[service] ?? .distantPast)
    }
    return dates
}

private func readWithSecurityTool(service: String) -> Data? {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = ["find-generic-password", "-s", service, "-w"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }

    let timeout = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: timeout)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timeout.cancel()

    return process.terminationStatus == 0 ? data : nil
}
