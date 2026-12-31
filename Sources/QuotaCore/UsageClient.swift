import Foundation

public enum Proxy {
    public static func dictionary(for value: String) -> [String: Any]? {
        guard let url = URLComponents(string: value), let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty, url.user == nil else { return nil }

        switch scheme {
        case "http":
            let port = url.port ?? 80
            return [
                "HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
                "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port,
            ]
        case "socks", "socks4", "socks4a", "socks5":
            return ["SOCKSEnable": 1, "SOCKSProxy": host, "SOCKSPort": url.port ?? 1080]
        default:
            return nil
        }
    }
}

public final class UsageClient {
    private static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    private static let profileURL = URL(string: "https://api.anthropic.com/api/oauth/profile")!

    private let session: URLSession
    private let invalidProxy: Bool

    public init(proxy: String) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["User-Agent": "ai-quota-meter"]

        let proxySettings = Proxy.dictionary(for: proxy)
        invalidProxy = !proxy.isEmpty && proxySettings == nil
        if let proxySettings { configuration.connectionProxyDictionary = proxySettings }
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    public func fetchUsage(_ credentials: Credentials) async throws -> [UsageWindow] {
        guard !invalidProxy else { throw QuotaError("The proxy URL in settings is not valid") }
        return try parseUsage(await get(Self.usageURL, credentials))
    }

    public func fetchEmail(_ credentials: Credentials) async -> String? {
        guard let data = try? await get(Self.profileURL, credentials),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let account = json["account"] as? [String: Any] else { return nil }
        return account["email"] as? String
    }

    private func get(_ url: URL, _ credentials: Credentials) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw QuotaError("Cannot reach the usage API: \(error.localizedDescription)", kind: .network)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw QuotaError(status: status) }
        return data
    }
}
