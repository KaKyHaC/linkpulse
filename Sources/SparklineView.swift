import SwiftUI

public struct SparklineView: View {
    public let values: [Double]
    public let accentColor: Color
    public let unitSuffix: String

    public init(values: [Double], accentColor: Color, unitSuffix: String = "мс") {
        self.values = values
        self.accentColor = accentColor
        self.unitSuffix = unitSuffix
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let pts = normalizedPoints(in: geo.size)
                if pts.count >= 2 {
                    ZStack {
                        fillPath(points: pts, size: geo.size)
                            .fill(
                                LinearGradient(
                                    gradient: Gradient(colors: [
                                        accentColor.opacity(0.28),
                                        accentColor.opacity(0.02)
                                    ]),
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                        linePath(points: pts)
                            .stroke(
                                accentColor,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                            )

                        if let last = pts.last {
                            Circle()
                                .fill(accentColor)
                                .frame(width: 6, height: 6)
                                .position(last)
                        }
                    }
                } else {
                    HStack {
                        Spacer()
                        Text("Сбор замеров...")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: 44)

            if let minVal = values.min(), let maxVal = values.max(), values.count >= 2 {
                HStack {
                    Text("Мин: \(formatVal(minVal)) \(unitSuffix)")
                    Spacer()
                    Text("Макс: \(formatVal(maxVal)) \(unitSuffix)")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
            }
        }
    }

    private func formatVal(_ val: Double) -> String {
        if unitSuffix == "Мбит/с" {
            return val < 1.0 ? String(format: "%.2f", val) : String(format: "%.1f", val)
        }
        return "\(Int(val.rounded()))"
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard values.count >= 2, size.width > 0, size.height > 0 else { return [] }
        let minV = values.min() ?? 0
        let maxV = values.max() ?? 1
        let span = max(maxV - minV, 1.0)
        let padY: CGFloat = 4

        return values.enumerated().map { idx, val in
            let x = size.width * CGFloat(idx) / CGFloat(max(values.count - 1, 1))
            let normY = (val - minV) / span
            let y = (size.height - padY) - CGFloat(normY) * (size.height - padY * 2)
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
}
