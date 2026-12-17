import SwiftUI
import AppKit

private final class HoverTrackingNSView: NSView {
    var onHoverX: ((CGFloat?) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.contains(loc) {
            onHoverX?(loc.x)
        } else {
            onHoverX?(nil)
        }
    }

    override func mouseExited(with event: NSEvent) {
        onHoverX?(nil)
    }
}

private struct HoverTrackingOverlay: NSViewRepresentable {
    let onHoverX: (CGFloat?) -> Void

    func makeNSView(context: Context) -> HoverTrackingNSView {
        let v = HoverTrackingNSView()
        v.onHoverX = onHoverX
        return v
    }

    func updateNSView(_ nsView: HoverTrackingNSView, context: Context) {
        nsView.onHoverX = onHoverX
    }
}

public struct SparklineView: View {
    public let points: [ChartPoint]
    public let isLowerBetter: Bool
    public let unitSuffix: String
    public let isSpeedUnit: Bool
    public let fallbackColor: Color
    public let fixedBounds: (min: Double, max: Double)?
    public let l10n: L10n
    private let average: Double
    let fractional: Bool
    let emptyLabel: String?

    @State private var hoverX: CGFloat?

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    public init(
        points: [ChartPoint],
        isLowerBetter: Bool,
        unitSuffix: String = "ms",
        isSpeedUnit: Bool = false,
        fallbackColor: Color = .green,
        fixedBounds: (min: Double, max: Double)? = nil,
        l10n: L10n = L10n(lang: .en), fractional: Bool = false, emptyLabel: String? = nil
    ) {
        let valid = points.filter(Self.valid)
        self.average = valid.isEmpty ? 0 : valid.reduce(0) { $0 + $1.value } / Double(valid.count)
        self.points = Self.reducePoints(valid)
        self.fractional = fractional
        self.emptyLabel = emptyLabel
        self.isLowerBetter = isLowerBetter
        self.unitSuffix = unitSuffix
        self.isSpeedUnit = isSpeedUnit
        self.fallbackColor = fallbackColor
        self.fixedBounds = fixedBounds
        self.l10n = l10n
    }

    static func clean(_ points: [ChartPoint]) -> [ChartPoint] {
        reducePoints(points.filter(valid))
    }

    private static func valid(_ point: ChartPoint) -> Bool {
        Metric.valid(point.value) != nil && abs(point.timestamp.timeIntervalSince1970) < 100_000_000_000
    }

    private static func reducePoints(_ points: [ChartPoint]) -> [ChartPoint] {
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count > 360 else { return sorted }
        var result: [ChartPoint] = []
        let strideSize = (sorted.count + 178) / 179
        for start in stride(from: 0, to: sorted.count, by: strideSize) {
            let group = sorted[start..<min(sorted.count, start + strideSize)]
            if let low = group.min(by: { $0.value < $1.value }),
               let high = group.max(by: { $0.value < $1.value }) {
                result += low.timestamp < high.timestamp ? [low, high] : [high, low]
            }
        }
        return [sorted[0]] + result + [sorted[sorted.count - 1]]
    }

    public var body: some View {
        let values = points.map { $0.value }
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 1
        let avgVal = average

        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                let scaleWidth: CGFloat = 34
                let plotWidth = max(10, geo.size.width - scaleWidth - 4)
                let plotSize = CGSize(width: plotWidth, height: geo.size.height)
                let minBound = fixedBounds?.min ?? minVal
                let maxBound = fixedBounds?.max ?? max(maxVal, minVal + 1.0)
                let midBound = (minBound + maxBound) / 2.0
                let coords = normalizedPoints(in: plotSize, minV: minBound, maxV: maxBound)

                if coords.count >= 2 {
                    HStack(spacing: 4) {
                        ZStack(alignment: .topLeading) {
                            // 1. Dashed horizontal gridlines (top / mid / bottom)
                            gridLines(in: plotSize)

                            // 2. Dashed average reference line
                            let avgY = yPosition(for: avgVal, height: plotSize.height, minV: minBound, maxV: maxBound)
                            Path { p in
                                p.move(to: CGPoint(x: 0, y: avgY))
                                p.addLine(to: CGPoint(x: plotSize.width, y: avgY))
                            }
                            .stroke(
                                Color.secondary.opacity(0.45),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                            )

                            // 3. Soft multi-color gradient area fill
                            fillPath(points: coords, size: plotSize)
                                .fill(areaGradient)

                            // 4. Multi-color gradient curve
                            linePath(points: coords)
                                .stroke(
                                    curveGradient,
                                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                                )

                            // 5. Latest point dot or hover crosshair
                            if let hx = hoverX,
                               let hovered = nearestPoint(forX: hx, coords: coords) {
                                Path { p in
                                    p.move(to: CGPoint(x: hovered.coord.x, y: 0))
                                    p.addLine(to: CGPoint(x: hovered.coord.x, y: plotSize.height))
                                }
                                .stroke(Color.primary.opacity(0.35), lineWidth: 1)

                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 7, height: 7)
                                    .overlay(Circle().stroke(fallbackColor, lineWidth: 2))
                                    .position(hovered.coord)

                                hoverBadge(for: hovered.sample, atX: hovered.coord.x, maxWidth: plotSize.width)
                            } else if let last = coords.last {
                                Circle()
                                    .fill(fallbackColor)
                                    .frame(width: 6, height: 6)
                                    .position(last)
                            }

                            HoverTrackingOverlay { x in
                                hoverX = x
                            }
                        }
                        .frame(width: plotSize.width, height: plotSize.height)

                        // Right-aligned Y-axis scale labels
                        VStack(alignment: .trailing) {
                            Text(formatScale(maxBound))
                            Spacer()
                            Text(formatScale(midBound))
                            Spacer()
                            Text(formatScale(minBound))
                        }
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.85))
                        .frame(width: scaleWidth, height: plotSize.height)
                    }
                } else {
                    HStack {
                        Spacer()
                        if let point = points.first {
                            Text(formatWithUnit(point.value) + " · " + Self.timeFormatter.string(from: point.timestamp))
                                .font(.system(size: 14, weight: .medium, design: .monospaced))
                        } else {
                            Text(emptyLabel ?? l10n.collectingSamples)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: 80)

            if points.count >= 2 {
                HStack {
                    Text("\(l10n.chartMin): \(formatWithUnit(minVal))")
                    Spacer()
                    Text("\(l10n.chartAvg): \(formatWithUnit(avgVal))")
                    Spacer()
                    Text("\(l10n.chartMax): \(formatWithUnit(maxVal))")
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(.secondary)
            }
        }
    }

    private var curveGradient: LinearGradient {
        let lowColor = Color(red: 0.13, green: 0.80, blue: 0.45)
        let midColor = Color(red: 0.95, green: 0.68, blue: 0.10)
        let highColor = Color(red: 0.94, green: 0.30, blue: 0.28)
        let colors = isLowerBetter ? [highColor, midColor, lowColor] : [lowColor, midColor, highColor]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private var areaGradient: LinearGradient {
        let lowColor = Color(red: 0.13, green: 0.80, blue: 0.45).opacity(0.18)
        let midColor = Color(red: 0.95, green: 0.68, blue: 0.10).opacity(0.12)
        let highColor = Color(red: 0.94, green: 0.30, blue: 0.28).opacity(0.22)
        let colors = isLowerBetter ? [highColor, midColor, lowColor.opacity(0.03)] : [lowColor, midColor, highColor.opacity(0.03)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private func gridLines(in size: CGSize) -> some View {
        Path { p in
            for frac in [0.05, 0.5, 0.95] {
                let y = size.height * CGFloat(frac)
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
    }

    private func hoverBadge(for sample: ChartPoint, atX x: CGFloat, maxWidth: CGFloat) -> some View {
        let valText = fixedBounds != nil ? "\(formatVal(sample.value))/100" : formatWithUnit(sample.value)
        let text = "\(valText) • \(Self.timeFormatter.string(from: sample.timestamp))"
        let clampedX = min(max(58, x), max(58, maxWidth - 58))
        return Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color(NSColor.windowBackgroundColor).opacity(0.92))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
            )
            .cornerRadius(5)
            .position(x: clampedX, y: 12)
    }

    private func nearestPoint(forX x: CGFloat, coords: [CGPoint]) -> (sample: ChartPoint, coord: CGPoint)? {
        guard coords.count == points.count, !coords.isEmpty else { return nil }
        var bestIdx = 0
        var bestDist = abs(coords[0].x - x)
        for i in 1..<coords.count {
            let d = abs(coords[i].x - x)
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        return (points[bestIdx], coords[bestIdx])
    }

    private func yPosition(for value: Double, height: CGFloat, minV: Double, maxV: Double) -> CGFloat {
        let span = max(maxV - minV, 1.0)
        let padY: CGFloat = 5
        let normY = (value - minV) / span
        return (height - padY) - CGFloat(normY) * (height - padY * 2)
    }

    private func normalizedPoints(in size: CGSize, minV: Double, maxV: Double) -> [CGPoint] {
        guard points.count >= 2, size.width > 0, size.height > 0 else { return [] }
        let start = points[0].timestamp
        let duration = max(0.001, points[points.count - 1].timestamp.timeIntervalSince(start))
        return points.map { pt in
            let x = size.width * CGFloat(pt.timestamp.timeIntervalSince(start) / duration)
            let y = yPosition(for: pt.value, height: size.height, minV: minV, maxV: maxV)
            return CGPoint(x: x, y: y)
        }
    }

    private func linePath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let midX = (prev.x + curr.x) / 2
            path.addCurve(
                to: curr,
                control1: CGPoint(x: midX, y: prev.y),
                control2: CGPoint(x: midX, y: curr.y)
            )
        }
        return path
    }

    private func fillPath(points: [CGPoint], size: CGSize) -> Path {
        var path = linePath(points: points)
        if let last = points.last, let first = points.first {
            path.addLine(to: CGPoint(x: last.x, y: size.height))
            path.addLine(to: CGPoint(x: first.x, y: size.height))
            path.closeSubpath()
        }
        return path
    }

    private func formatWithUnit(_ val: Double) -> String {
        if unitSuffix.isEmpty {
            return formatVal(val)
        }
        return "\(formatVal(val)) \(unitSuffix)"
    }

    private func formatVal(_ val: Double) -> String {
        guard Metric.valid(val) != nil else { return "—" }
        if fractional { return String(format: "%.1f", val) }
        if isSpeedUnit {
            return val < 1.0 ? String(format: "%.2f", val) : String(format: "%.1f", val)
        }
        return "\(Metric.rounded(val))"
    }

    private func formatScale(_ val: Double) -> String {
        guard Metric.valid(val) != nil else { return "—" }
        if fractional { return String(format: "%.1f", val) }
        if isSpeedUnit {
            return val < 10.0 ? String(format: "%.1f", val) : "\(Metric.rounded(val))"
        }
        return "\(Metric.rounded(val))"
    }
}
