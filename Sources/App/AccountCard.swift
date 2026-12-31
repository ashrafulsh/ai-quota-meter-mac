import QuotaCore
import SwiftUI

struct AccountCard: View {
    static let width: CGFloat = 300

    let entry: Entry
    let resetFormat: ResetFormat
    let level: (Double) -> Level
    let now = Date()

    private var usage: SavedUsage? { entry.state.usage }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(entry.title).bold().lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                dim(["Claude", usage?.plan].compactMap { $0 }.joined(separator: " · ")).fixedSize()
            }
            dim(details).lineLimit(1).truncationMode(.middle)

            ForEach(usage?.windows ?? [], id: \.label, content: windowRow)

            if let error = entry.state.error {
                Label(error.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .notice))
                    .fixedSize(horizontal: false, vertical: true)
            }
            dim(status)
        }
        .font(.system(size: 13))
        .frame(width: Self.width)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var details: String {
        [usage?.email, shortPath(entry.account.dir)]
            .compactMap { $0 }.filter { $0 != entry.title }.joined(separator: " · ")
    }

    private var status: String {
        if let usage { return "Updated \(formatAgo(usage.fetchedAt, now: now))" }
        return entry.state.busy ? "Loading…" : "No data yet"
    }

    @ViewBuilder
    private func windowRow(_ window: UsageWindow) -> some View {
        let percent = window.currentPercent(now: now)
        let level = level(percent)

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.label)
                Spacer()
                Text(percentText(percent)).bold().monospacedDigit().foregroundStyle(Color(nsColor: level.text))
            }
            UsageBar(percent: percent, color: Color(nsColor: level.fill))
            if let resetsAt = window.resetsAt {
                dim(resetText(resetsAt, format: resetFormat, now: now))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func dim(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
    }
}

private struct UsageBar: View {
    let percent: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(Color.gray.opacity(0.25))
            Capsule().fill(color)
                .frame(width: floor(geometry.size.width * min(max(percent, 0), 100) / 100))
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .padding(.vertical, 2)
        .accessibilityHidden(true)
    }
}
