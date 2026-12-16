import SwiftUI
import AppKit

public enum HealthColor {
    private static let stops: [(score: Double, r: Double, g: Double, b: Double)] = [
        (0.0,   0.94, 0.27, 0.27), // Crimson Red
        (35.0,  0.98, 0.45, 0.09), // Vivid Orange
        (60.0,  0.92, 0.70, 0.03), // Warm Amber
        (80.0,  0.13, 0.77, 0.37), // Fresh Green
        (100.0, 0.06, 0.78, 0.62)  // Emerald-Cyan
    ]

    public static func rgb(forScore score: Int) -> (r: Double, g: Double, b: Double) {
        let clamped = max(0.0, min(100.0, Double(score)))

        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if clamped <= b.score {
                let t = (clamped - a.score) / max(1.0, b.score - a.score)
                return (
                    r: a.r + (b.r - a.r) * t,
                    g: a.g + (b.g - a.g) * t,
                    b: a.b + (b.b - a.b) * t
                )
            }
        }
        let last = stops.last!
        return (last.r, last.g, last.b)
    }

    public static func swiftUIColor(score: Int, status: ChannelStatus) -> Color {
        if status == .probing {
            return .gray
        }
        let c = rgb(forScore: score)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    public static func nsColor(score: Int, status: ChannelStatus) -> NSColor {
        if status == .probing {
            return .systemGray
        }
        let c = rgb(forScore: score)
        return NSColor(calibratedRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: 1.0)
    }

    public static func barGradient(score: Int, status: ChannelStatus) -> LinearGradient {
        if status == .probing {
            return LinearGradient(colors: [.gray.opacity(0.6), .gray], startPoint: .leading, endPoint: .trailing)
        }
        let lowerScore = max(0, score - 25)
        let c1 = rgb(forScore: lowerScore)
        let c2 = rgb(forScore: score)
        return LinearGradient(
            colors: [
                Color(red: c1.r, green: c1.g, blue: c1.b),
                Color(red: c2.r, green: c2.g, blue: c2.b)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
