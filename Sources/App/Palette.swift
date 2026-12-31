import AppKit
import QuotaCore

extension NSColor {
    convenience init?(hex: String?) {
        guard let hex = validColor(hex), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat(value >> 16 & 0xff) / 255, green: CGFloat(value >> 8 & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }

    var hex: String? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        let channels = [color.redComponent, color.greenComponent, color.blueComponent]
        return "#" + channels.map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }

    static let notice = NSColor(hex: "#ff7800")!
}

extension Level {
    var fill: NSColor {
        switch self {
        case .ok: return NSColor(hex: "#33d17a")!
        case .warn: return NSColor(hex: "#f6d32d")!
        case .critical: return NSColor(hex: "#e01b24")!
        }
    }

    var text: NSColor {
        switch self {
        case .ok: return .labelColor
        case .warn: return NSColor(hex: "#e5a50a")!
        case .critical: return NSColor(hex: "#e01b24")!
        }
    }
}
