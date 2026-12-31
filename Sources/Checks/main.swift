import Foundation
import QuotaCore

var failures = 0
var total = 0

func test(_ name: String, _ body: () throws -> Void) {
    total += 1
    let before = failures
    do { try body() } catch {
        failures += 1
        print("     threw \(error)")
    }
    print(failures == before ? "ok   \(name)" : "FAIL \(name)")
}

func equal<T: Equatable>(_ actual: T, _ expected: T, line: Int = #line) {
    guard actual != expected else { return }
    failures += 1
    print("     line \(line): expected \(expected), got \(actual)")
}

func throwsError(_ json: String, line: Int = #line) {
    equal((try? parseUsage(Data(json.utf8))) == nil, true, line: line)
}

func at(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

func window(_ kind: UsageWindow.Kind, _ percent: Double, _ resetsAt: Double? = nil, label: String = "5-hour") -> UsageWindow {
    UsageWindow(label: label, kind: kind, percent: percent, resetsAt: resetsAt.map(at))
}

let home = NSTemporaryDirectory() + "aqm-test-\(UUID().uuidString)"
let files = FileManager.default

func writeFile(_ path: String, _ text: String) throws {
    try files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try text.write(toFile: path, atomically: true, encoding: .utf8)
}

test("usage: real response shape, no model limits") {
    let windows = try parseUsage(Data("""
    {"five_hour":{"utilization":42.0,"resets_at":"2027-01-01T02:00:00.892299+00:00"},
     "seven_day":{"utilization":78.0,"resets_at":null},"seven_day_opus":null,
     "limits":[{"kind":"session","group":"session","percent":42,"resets_at":null,"scope":null},
               {"kind":"weekly_all","group":"weekly","percent":78,"resets_at":null,"scope":null}]}
    """.utf8))
    equal(windows, [
        window(.session, 42, 1_798_768_800),
        window(.weekly, 78, label: "7-day"),
    ])
}

test("usage: per-model weekly limits") {
    let windows = try parseUsage(Data("""
    {"five_hour":{"utilization":1},"limits":[
      {"kind":"weekly_model","group":"weekly","percent":26,"scope":"Fable"},
      {"kind":"weekly_model","group":"weekly","percent":12,"scope":{"display_name":"Opus"}},
      {"kind":"weekly_model","group":"weekly","percent":7,"scope":{"model":{"id":null,"display_name":"Sonnet"}}},
      {"kind":"weekly_model","group":"weekly","percent":"x","scope":"Bad"}]}
    """.utf8))
    equal(windows.map(\.label), ["5-hour", "7-day · Fable", "7-day · Opus", "7-day · Sonnet"])
    equal(windows.map(\.percent), [1, 26, 12, 7])
}

test("usage: missing windows throw") {
    throwsError(#"{"error":{"type":"rate_limit_error"}}"#)
    throwsError(#"{"five_hour":{"utilization":"x"}}"#)
    throwsError(#"{"five_hour":{"utilization":true}}"#)
    throwsError("null")
    throwsError("<html>")
}

test("current percent is 0 once the window has reset") {
    equal(window(.session, 80, 1000).currentPercent(now: at(999)), 80)
    equal(window(.session, 80, 1000).currentPercent(now: at(1000)), 0)
    equal(window(.session, 80).currentPercent(now: at(5000)), 80)
}

test("panel values for each metric") {
    let windows = [window(.session, 10), window(.weekly, 50), window(.model, 70, 3000)]
    equal(panelValues(windows, metric: .session, now: at(2000)), [10])
    equal(panelValues(windows, metric: .weekly, now: at(2000)), [50])
    equal(panelValues(windows, metric: .both, now: at(2000)), [10, 50])
    equal(panelValues(windows, metric: .highest, now: at(2000)), [70])
    equal(panelValues(windows, metric: .highest, now: at(4000)), [50])
    equal(panelValues([windows[1]], metric: .session), [50])
    equal(panelValues([windows[0]], metric: .weekly), [10])
}

test("same reset allows a few minutes of jitter") {
    equal(sameReset(at(1000), at(1001)), true)
    equal(sameReset(at(1000), at(1360)), false)
    equal(sameReset(nil, nil), true)
    equal(sameReset(nil, at(1000)), false)
}

test("only 401 and 403 count as a rejected login") {
    equal([401, 403, 429, 500].map { QuotaError(status: $0).kind }, [.auth, .auth, .other, .other])
}

test("levels, durations and ages") {
    equal([0, 69, 70, 89, 90, 100].map { Level(percent: $0, warn: 70, critical: 90) },
          [.ok, .ok, .warn, .warn, .critical, .critical])
    equal([0, 30, 125 * 60, 50 * 3600].map(formatDuration), ["now", "1m", "2h 5m", "2d 2h"])
    equal(formatAgo(at(1), now: at(30)), "just now")
    equal(formatAgo(at(0), now: at(300)), "5m ago")
}

test("reset text") {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Dhaka")!
    let british = Locale(identifier: "en_GB")
    let now = at(1_798_768_800)
    func text(_ offset: Double, _ format: ResetFormat) -> String {
        resetText(now.addingTimeInterval(offset), format: format, now: now, calendar: calendar, locale: british)
    }
    equal(text(-1, .both), "Reset, waiting for new data")
    equal(text(7200, .relative), "Resets in 2h 0m")
    equal(text(7200, .absolute), "Resets 10:00")
    equal(text(7200, .both), "Resets in 2h 0m (10:00)")
    equal(text(86400, .both), "Resets in 1d 0h (Sat 08:00)")
}

test("text, paths, colors and proxies") {
    equal(cleanText("  a very long name that keeps going on and on  ", maxLength: 20), "a very long name tha")
    equal(cleanText("abc  ", maxLength: 4), "abc")
    equal(cleanText(nil, maxLength: 4), "")
    equal(shortPath("/Users/u/.claude", home: "/Users/u"), "~/.claude")
    equal(shortPath("/Users/ux/.claude", home: "/Users/u"), "/Users/ux/.claude")
    equal(validColor("#FF8800"), "#ff8800")
    equal(["#f80", "red", "#ff8800; x: y", "#ff8800\n", nil].map(validColor), [nil, nil, nil, nil, nil])
    equal(["http://localhost:8080", "socks4a://proxy:1080", "socks5://127.0.0.1:1080"].map { Proxy.dictionary(for: $0) != nil },
          [true, true, true])
    equal(["localhost:8080", "ftp://host", "http://", "", "https://host", "http://user:pw@host"].map { Proxy.dictionary(for: $0) != nil },
          [false, false, false, false, false, false])
    equal(Proxy.dictionary(for: "http://p:3128")?["HTTPSPort"] as? Int, 3128)
}

test("credentials") {
    let login = parseCredentials(Data(
        #"{"claudeAiOauth":{"accessToken":"sk-ant-oat01-x","expiresAt":123000,"subscriptionType":"pro"}}"#.utf8))
    equal(login?.token, "sk-ant-oat01-x")
    equal(login?.expiresAt, at(123))
    equal(login?.plan, "pro")
    equal(parseCredentials(Data("{".utf8)), nil)
    equal(parseCredentials(Data(#"{"claudeAiOauth":{"accessToken":"other-service-token"}}"#.utf8)), nil)
    equal(parseCredentials(Data(#"{"claudeAiOauth":{"accessToken":5}}"#.utf8)), nil)
}

test("default label from the folder name") {
    equal(["/u/.claude", "/u/.claude-personal", "/u/work"].map { Account(dir: $0, manual: false, valid: true).defaultLabel },
          ["default", "personal", "work"])
}

test("keychain service names") {
    equal(keychainService(dir: "/Users/u/.claude", home: "/Users/u"), "Claude Code-credentials")
    equal(keychainService(dir: "/Users/u/.claude-work", home: "/Users/u"), "Claude Code-credentials-87169a1d")
}

test("detection: keychain, files, symlinks, manual folders, FIFO, other tokens, private folders") {
    let login = #"{"claudeAiOauth":{"accessToken":"sk-ant-test"}}"#
    try writeFile("\(home)/.claude/settings.json", "{}")
    try writeFile("\(home)/work-claude/.credentials.json", login)
    try writeFile("\(home)/Documents/.credentials.json", login)
    try writeFile("\(home)/project/.credentials.json", #"{"claudeAiOauth":{"accessToken":"not-claude"}}"#)
    try files.createDirectory(atPath: "\(home)/pipe", withIntermediateDirectories: true)
    equal(mkfifo("\(home)/pipe/.credentials.json", 0o600), 0)
    try files.createSymbolicLink(atPath: "\(home)/link-claude", withDestinationPath: "\(home)/work-claude")

    let keychainLogin = Data(#"{"claudeAiOauth":{"accessToken":"sk-ant-keychain"}}"#.utf8)
    let keychain = Keychain(
        items: { ["Claude Code-credentials": at(5)] },
        password: { $0 == "Claude Code-credentials" ? keychainLogin : nil })

    let found = detectAccounts(
        manualFolders: ["\(home)/empty", "relative/path"], autoDetect: true, keychain: keychain, home: home)
    equal(found, [
        Account(dir: "\(home)/.claude", manual: false, valid: true),
        Account(dir: "\(home)/empty", manual: true, valid: false),
        Account(dir: "\(home)/work-claude", manual: false, valid: true),
    ])

    equal(detectAccounts(manualFolders: [], autoDetect: false, keychain: keychain, home: home), [])
    equal(readCredentials(dir: "\(home)/.claude", keychain: keychain, home: home)?.token, "sk-ant-keychain")
    equal(readCredentials(dir: "\(home)/work-claude", keychain: keychain, home: home)?.token, "sk-ant-test")
    equal(readCredentials(dir: "\(home)/pipe", keychain: keychain, home: home), nil)

    equal(loginVersion(dir: "\(home)/.claude", keychainItems: keychain.items(), home: home), [5, 0])
    equal(loginVersion(dir: "\(home)/work-claude", keychainItems: [:], home: home)[1] > 0, true)
}

test("detection: a login in both keychain and file, reached through a link, is one account") {
    let dir = "\(home)/.claude-Work"
    try writeFile("\(dir)/.credentials.json", #"{"claudeAiOauth":{"accessToken":"sk-ant-test"}}"#)
    try writeFile("\(home)/.claude-alpha/.credentials.json", #"{"claudeAiOauth":{"accessToken":"sk-ant-test"}}"#)
    try files.createSymbolicLink(atPath: "\(home)/.claude-link", withDestinationPath: dir)
    let keychain = Keychain(items: { [keychainService(dir: dir, home: home): at(5)] }, password: { _ in nil })

    let found = detectAccounts(manualFolders: [], autoDetect: true, keychain: keychain, home: home)
    equal(found.map(\.defaultLabel), ["alpha", "Work", "work-claude"])
}

test("notices: once per window, then on reset") {
    var notified: [String: Notified] = [:]
    let rules = NoticeRules(threshold: 90, onHighUsage: true, onReset: true)
    func run(_ percent: Double, _ resetsAt: Double, rules: NoticeRules = rules) -> [String] {
        limitNotices(account: "Work", windows: [window(.session, percent, resetsAt)],
                     notified: &notified, rules: rules, now: at(0)).map { "\($0.title) | \($0.body)" }
    }
    equal(run(89, 7200), [])
    equal(run(91, 7200), ["Work: 5-hour usage at 91% | Resets in 2h 0m"])
    equal(run(95, 7260), [])
    equal(run(3, 25200), ["Work: 5-hour limit reset | Now at 3%"])
    equal(run(3, 25200), [])
    equal(run(95, 25200, rules: NoticeRules(threshold: 90, onHighUsage: false, onReset: true)), [])
    equal(notified, [:])
}

try? files.removeItem(atPath: home)
print("\n\(total) tests, \(failures) failed checks")
exit(failures == 0 ? 0 : 1)
