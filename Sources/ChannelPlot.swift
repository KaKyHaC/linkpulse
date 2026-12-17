import SwiftUI

struct ElapsedAttemptTime: View {
    let date: Date
    let l: L10n
    @ObservedObject var engine: FailoverEngine

    var body: some View {
        Group {
            if engine.panelVisible {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    label(now: context.date)
                }
            } else {
                label(now: Date())
            }
        }
    }

    private func label(now: Date) -> some View {
        Text(ElapsedTime.format(since: date, now: now) + " " + l.t("ago", "тому"))
            .monospacedDigit()
            .help(date.formatted(date: .abbreviated, time: .standard))
    }
}

extension ScoreConfidence {
    func label(_ l: L10n) -> String {
        switch self {
        case .measured: return l.t("Measured", "Виміряно")
        case .estimated: return l.t("Estimated", "Оцінка")
        case .stale: return l.t("Stale", "Застаріло")
        case .unavailable: return l.t("Unavailable", "Недоступно")
        }
    }
}

struct ScoreDetails: View {
    let ch: NetworkChannel
    let settings: AppSettings
    let l: L10n

    var body: some View {
        let parts = InterfaceProber.breakdown(avgPingMs: ch.avgPingMs, jitterMs: ch.jitterMs,
            packetLossPct: ch.packetLossPct, httpOK: ch.httpOK, speedMbps: ch.speedMbps, ttfbMs: ch.ttfbMs)
        VStack(alignment: .leading, spacing: 4) {
            Text(l.t("Base", "База") + String(format: " %.1f   ·   ", parts.base) +
                l.metricLoss + String(format: " −%.1f   ·   ", parts.loss) +
                l.metricPing + String(format: " −%.1f", parts.delay))
            Text(l.t("Jitter", "Джитер") + String(format: " −%.1f   ·   HTTPS −%.1f", parts.jitter, parts.https))
            Text(ch.freshSpeed(at: Date(), settings: settings) == nil
                ? l.t("Estimated from connectivity, delay and loss", "Оцінка за доступністю, затримкою та втратами")
                : l.t("Download score adjusted for delay, jitter and loss", "Оцінка швидкості з урахуванням затримки, джитера та втрат"))
            Text("HTTPS \(ch.httpOK ? "✓" : "×")   ·   TTFB \(ms(ch.ttfbMs))   ·   \(l.t("Jitter", "Джитер")) \(ms(ch.jitterMs))")
            if let date = ch.lastSpeedTestAt {
                HStack {
                    Text(l.t("Last speed test", "Останній тест швидкості"))
                    Text(date, style: .relative)
                }
            }
        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ms(_ value: Double?) -> String {
        Metric.valid(value).map { String(format: "%.1f ", $0) + l.unitMs } ?? "—"
    }
}

extension SpeedTestState {
    var scheduledDate: Date? {
        switch phase {
        case .scheduled, .failed: return next
        default: return nil
        }
    }

    func label(_ l: L10n) -> String {
        switch phase {
        case .running: return l.speedTestRunning
        case .manual: return l.t("Manual tests only", "Лише ручні тести")
        case .power: return l.t("Low Power Mode", "Енергозбереження")
        case .budget: return l.t("Daily limit reached", "Денний ліміт вичерпано")
        case .busy: return l.t("Deferred during network activity", "Відкладено через активність мережі")
        case .offline: return l.t("HTTPS unavailable", "HTTPS недоступний")
        case .waiting: return l.t("Waiting for connectivity check", "Очікування перевірки мережі")
        case .scheduled: return l.t("Next test", "Наступний тест")
        case .failed(let failure):
            switch failure {
            case .timeout: return l.t("Timed out", "Час вичерпано")
            case .http(let code): return "HTTP \(code)"
            case .transport(let code): return l.t("Connection error", "Помилка з’єднання") + " \(code)"
            case .invalid: return l.t("Invalid measurement", "Некоректний вимір")
            }
        }
    }
}

struct ChannelPlot: View {
    @ObservedObject var engine: FailoverEngine
    let ch: NetworkChannel
    @Binding var metric: ChartMetric
    @State private var period = 900
    @State private var archive = PlotHistory()
    private var l: L10n { engine.l10n }
    @State private var loadedSince: Date?
    @State private var refreshedAt: Date?

    private func points(since start: Date) -> [ChartPoint] {
        if metric == .speed {
            let boundary = ch.speedHistory.first?.timestamp ?? .distantFuture
            return archive.speeds.filter { $0.timestamp >= start && $0.timestamp < boundary }
                + ch.speedHistory.filter { $0.timestamp >= start }
        }
        let boundary = ch.history.first?.timestamp ?? .distantFuture
        var result = [ChartPoint]()
        result.reserveCapacity(archive.probes.count + ch.history.count)
        func append(_ sample: ProbeSample) {
            let value: Double?
            switch metric {
            case .score: value = Double(sample.score)
            case .ping: value = sample.avgPingMs
            case .jitter: value = sample.jitterMs
            case .loss: value = sample.avgPingMs == nil && sample.httpOK ? nil : sample.packetLossPct
            case .speed: return
            }
            if let value = value {
                result.append(ChartPoint(id: sample.id, timestamp: sample.timestamp, value: value))
            }
        }
        for sample in archive.probes where sample.timestamp >= start && sample.timestamp < boundary { append(sample) }
        for sample in ch.history where sample.timestamp >= start { append(sample) }
        return result
    }

    private var unit: String {
        switch metric {
        case .score: return ""
        case .speed: return l.unitMbps
        case .loss: return "%"
        default: return l.unitMs
        }
    }

    var body: some View {
        let now = Date()
        let cutoff = now.addingTimeInterval(-Double(period))
        let samples = points(since: cutoff)
        let interval = metric == .speed ? engine.settings.speedtestIntervalSec : engine.settings.pingIntervalSec
        let state = engine.speedStates[ch.historyID] ?? SpeedTestState()
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Picker("", selection: $period) {
                    ForEach([300,900,3600,86400], id: \.self) { seconds in
                        Text(seconds < 3600 ? "\(seconds/60)" + l.t("m", " хв") : "\(seconds/3600)" + l.t("h", " год")).tag(seconds)
                    }
                }.labelsHidden().frame(width: 60).controlSize(.small)
                Picker("", selection: $metric) {
                    ForEach(ChartMetric.allCases) { m in Text(m.title(l)).tag(m) }
                }.pickerStyle(.segmented).labelsHidden().controlSize(.small)
            }
            SparklineView(points: samples, isLowerBetter: [.ping, .loss, .jitter].contains(metric),
                unitSuffix: unit, isSpeedUnit: metric == .speed,
                fallbackColor: HealthColor.swiftUIColor(score: ch.score, status: ch.status),
                fixedBounds: metric == .score ? (0, 100) : nil, l10n: l, fractional: metric == .jitter,
                emptyLabel: metric == .speed ? l.t("No speed tests in this period", "За цей час немає тестів швидкості") : nil,
                period: period, end: now, sampleInterval: Double(interval))
                .id(metric.rawValue + String(period))
            if metric == .speed {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(state.label(l))
                            if let next = state.scheduledDate {
                                if state.error != nil { Text(l.t("Next", "Далі")) }
                                Text(next.formatted(date: .omitted, time: .standard))
                            }
                        }
                        if let error = state.error, state.phase != .failed(error), state.phase != .running {
                            Text(SpeedTestState(phase: .failed(error)).label(l)).foregroundColor(.orange)
                        }
                        if let attempt = state.lastAttempt {
                            HStack { Text(l.t("Last attempt", "Остання спроба")); ElapsedAttemptTime(date: attempt, l: l, engine: engine) }
                        }
                    }
                    Spacer()
                    Button(l.t("Test now", "Перевірити")) { engine.testSpeed(ch) }
                        .controlSize(.small).disabled(engine.isRunningSpeedtest || engine.isSwitching)
                }
            }
            HStack {
                if ch.icmpUnavailable { Text(l.t("ICMP unavailable", "ICMP недоступний")) }
                Spacer()
                if let date = ch.lastSpeedTestAt ?? archive.speeds.last?.timestamp {
                    Text(l.t("Speed tested", "Тест швидкості"))
                    Text(date, style: .time)
                }
            }.foregroundColor(.secondary)
        }
        .font(.system(size: 10.5))
        .task(id: "\(period)-\(Int(now.timeIntervalSince1970 / 300))") {
            // Reload the full range only when expanding beyond cached history.
            let since = (loadedSince ?? .distantFuture) <= cutoff ? max(cutoff, refreshedAt ?? cutoff) : cutoff
            let result = await engine.past(ch.historyID, since: since)
            guard !Task.isCancelled else { return }
            archive = PlotHistory(
                probes: archive.probes.filter { $0.timestamp >= cutoff && $0.timestamp < since } + result.probes,
                speeds: archive.speeds.filter { $0.timestamp >= cutoff && $0.timestamp < since } + result.speeds)
            loadedSince = cutoff
            refreshedAt = now
        }
        .onChange(of: metric) { selection in
            Diagnostics.shared.log("chart \(selection.rawValue) points \(samples.count)")
        }
    }
}
