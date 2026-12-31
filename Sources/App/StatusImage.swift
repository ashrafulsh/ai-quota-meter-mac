import AppKit
import QuotaCore

@MainActor
struct StatusImage {
    private struct Piece {
        let width: CGFloat
        let gapAfter: CGFloat
        let alpha: CGFloat
        let draw: (NSRect) -> Void
    }

    private static let height: CGFloat = 22
    private static let barSize = NSSize(width: 40, height: 8)

    let image: NSImage
    let summary: String

    init(entries: [Entry]?, settings: Settings) {
        let inPanel = (entries ?? []).filter(\.config.isInPanel)
        let showLabels = settings.showLabels && inPanel.count > 1
        var pieces: [Piece] = []
        var summaries: [String] = []

        if settings.showIcon || inPanel.isEmpty {
            pieces.append(Self.gauge(gapAfter: 6))
        }

        for entry in inPanel {
            let alpha: CGFloat = entry.state.error == nil ? 1 : 0.55
            let windows = entry.state.usage?.windows
            let values = windows.map { panelValues($0, metric: settings.panelMetric) } ?? []
            let highest = values.max() ?? 0
            let level = settings.level(highest)
            var segment: [Piece] = []

            if showLabels {
                let color = NSColor(hex: entry.config.color) ?? .labelColor
                segment.append(Self.text(entry.shortLabel, size: 11, color: color, alpha: alpha * 0.75))
            }
            if settings.displayMode != .text {
                segment.append(Self.bar(percent: highest, color: level.fill, alpha: alpha))
            }

            var value = entry.state.error == nil ? "…" : "!"
            if windows != nil { value = values.map(percentText).joined(separator: "·") }
            if settings.displayMode != .bar {
                let color = windows != nil && settings.colorize ? level.text : .labelColor
                segment.append(Self.text(value, size: 13, color: color, alpha: alpha))
            }

            if let last = segment.popLast() {
                segment.append(Piece(width: last.width, gapAfter: 10, alpha: last.alpha, draw: last.draw))
            }
            pieces += segment
            summaries.append("\(entry.title) \(value)")
        }

        let width = pieces.reduce(0) { $0 + $1.width + $1.gapAfter } - (pieces.last?.gapAfter ?? 0)
        image = NSImage(size: NSSize(width: ceil(width), height: Self.height), flipped: false) { bounds in
            var x: CGFloat = 0
            for piece in pieces {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.cgContext.setAlpha(piece.alpha)
                piece.draw(NSRect(x: x, y: 0, width: piece.width, height: bounds.height))
                NSGraphicsContext.restoreGraphicsState()
                x += piece.width + piece.gapAfter
            }
            return true
        }
        image.cacheMode = .never
        summary = (["AI Quota Meter"] + summaries).joined(separator: ", ")
    }

    private static func text(_ string: String, size: CGFloat, color: NSColor, alpha: CGFloat) -> Piece {
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold),
            .foregroundColor: color,
        ])
        let textSize = text.size()
        return Piece(width: ceil(textSize.width), gapAfter: 4, alpha: alpha) { rect in
            text.draw(at: NSPoint(x: rect.minX, y: rect.midY - textSize.height / 2))
        }
    }

    private static func bar(percent: Double, color: NSColor, alpha: CGFloat) -> Piece {
        Piece(width: barSize.width, gapAfter: 4, alpha: alpha) { rect in
            let track = NSRect(
                x: rect.minX, y: rect.midY - barSize.height / 2, width: barSize.width, height: barSize.height)
            let radius = barSize.height / 2
            NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius).addClip()
            NSColor.labelColor.withAlphaComponent(0.2).setFill()
            track.fill()

            var fill = track
            fill.size.width = floor(track.width * min(max(percent, 0), 100) / 100)
            color.setFill()
            NSBezierPath(roundedRect: fill, xRadius: min(radius, fill.width / 2), yRadius: radius).fill()
        }
    }

    private static func gauge(gapAfter: CGFloat) -> Piece {
        Piece(width: 16, gapAfter: gapAfter, alpha: 1) { rect in
            let center = NSPoint(x: rect.minX + 8, y: rect.midY - 1)
            NSColor.labelColor.set()

            let arc = NSBezierPath()
            arc.lineWidth = 1.5
            arc.appendArc(withCenter: center, radius: 6.25, startAngle: -37, endAngle: 217)
            arc.stroke()

            let needle = NSBezierPath()
            needle.move(to: NSPoint(x: center.x + 3.5, y: center.y + 3.8))
            needle.line(to: NSPoint(x: center.x - 0.7, y: center.y + 0.9))
            needle.line(to: NSPoint(x: center.x + 0.9, y: center.y - 0.7))
            needle.close()
            needle.fill()
            NSBezierPath(ovalIn: NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)).fill()
        }
    }
}
