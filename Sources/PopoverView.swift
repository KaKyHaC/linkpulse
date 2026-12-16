import SwiftUI

private enum PopoverTab {
    case dashboard
    case guide
    case settings
}

private enum ChartMetric: String, CaseIterable, Identifiable {
    case score = "Балл"
    case ping = "Пинг"
    case speed = "Скорость"
    var id: String { rawValue }
}

private struct PulsingStatusDot: View {
    let color: Color
    let isProbing: Bool
    let size: CGFloat

    @State private var animateRing = false

    var body: some View {
        ZStack {
            if isProbing {
                Circle()
                    .stroke(color.opacity(animateRing ? 0.0 : 0.75), lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .scaleEffect(animateRing ? 2.15 : 1.0)
                    .animation(
                        .easeOut(duration: 1.05).repeatForever(autoreverses: false),
                        value: animateRing
                    )
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear {
            animateRing = isProbing
        }
        .onChange(of: isProbing) { probing in
            animateRing = probing
        }
    }
}

public struct PopoverView: View {
    @ObservedObject public var engine: FailoverEngine
    public let onQuitAndRestore: () -> Void

    @State private var tab: PopoverTab = .dashboard
    @State private var chartMetric: ChartMetric = .score
    @State private var renamingInterface: String?
    @State private var renameDraft: String = ""

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    public init(engine: FailoverEngine, onQuitAndRestore: @escaping () -> Void) {
        self.engine = engine
        self.onQuitAndRestore = onQuitAndRestore
    }

    public var body: some View {
        Group {
            switch tab {
            case .dashboard:
                dashboardView
            case .guide:
                SetupGuideView(onBack: { tab = .dashboard })
            case .settings:
                SettingsView(engine: engine, onBack: { tab = .dashboard })
            }
        }
        .frame(width: 404, height: 610)
    }

    private var backupChannels: [NetworkChannel] {
        guard let active = engine.activeChannel else { return engine.channels }
        return engine.channels.filter { $0.interfaceName != active.interfaceName }
    }

    private var dashboardView: some View {
        VStack(spacing: 10) {
            headerBar

            if !engine.isAuthorized {
                authorizationBanner
            }

            if let err = engine.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(err)
                        .font(.system(size: 11))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(8)
                .background(Color.orange.opacity(0.14))
                .cornerRadius(8)
            }

            ScrollView {
                VStack(spacing: 10) {
                    if let active = engine.activeChannel {
                        heroCard(active)
                    } else {
                        emptyStateCard
                    }

                    backupChannelsSection

                    if !engine.events.isEmpty {
                        eventsSection
                    }
                }
            }

            footerBar
        }
        .padding(14)
    }

    // MARK: - Header

    private var headerBar: some View {
        ZStack {
            // Centered 3-mode pill
            HStack(spacing: 2) {
                modeIconButton(
                    targetMode: .auto,
                    icon: "arrow.triangle.2.circlepath",
                    tooltip: "Auto — автоматическое переключение на лучший канал"
                )
                modeIconButton(
                    targetMode: .locked,
                    icon: "lock.fill",
                    tooltip: "Lock — зафиксировать текущий канал (удобно для звонков)"
                )
                modeIconButton(
                    targetMode: .paused,
                    icon: "pause.fill",
                    tooltip: "Pause — остановить автопереключение, только мониторинг"
                )
            }
            .padding(2)
            .background(Color.primary.opacity(0.08))
            .cornerRadius(7)

            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    let activeScore = engine.activeChannel?.score ?? 0
                    let activeStatus = engine.activeChannel?.status ?? .probing
                    PulsingStatusDot(
                        color: HealthColor.swiftUIColor(score: activeScore, status: activeStatus),
                        isProbing: engine.isProbing,
                        size: 8
                    )
                    Text("LinkPulse")
                        .font(.system(size: 14, weight: .bold))
                }

                Spacer()

                HStack(spacing: 6) {
                    Button(action: { engine.runSpeedtestNow() }) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(engine.isRunningSpeedtest ? .yellow : .primary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Замерить скорость всех каналов сейчас")

                    Button(action: { tab = .guide }) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Справка и советы по подключению")

                    Button(action: { tab = .settings }) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Настройки")
                }
            }
        }
    }

    private func modeIconButton(targetMode: FailoverMode, icon: String, tooltip: String) -> some View {
        let isSelected = (engine.mode == targetMode)
        return Button(action: { engine.setMode(targetMode) }) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                .foregroundColor(isSelected ? .white : .secondary)
                .frame(width: 28, height: 22)
                .background(isSelected ? Color.accentColor : Color.clear)
                .cornerRadius(5)
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    // MARK: - Auth Banner

    private var authorizationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 16))
                .foregroundColor(.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("Нужно разрешение на смену сетей")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("1 раз подтверди паролем — дальше всё само")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button("Разрешить") {
                Task { await engine.authorizeSystemSwitching() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(9)
        .background(Color.accentColor.opacity(0.12))
        .cornerRadius(10)
    }

    // MARK: - Hero Active Card

    private func heroCard(_ ch: NetworkChannel) -> some View {
        let color = HealthColor.swiftUIColor(score: ch.score, status: ch.status)
        let chartPoints: [ChartPoint] = ch.history.compactMap { sample in
            switch chartMetric {
            case .score:
                return ChartPoint(timestamp: sample.timestamp, value: Double(sample.score))
            case .ping:
                guard let v = sample.avgPingMs else { return nil }
                return ChartPoint(timestamp: sample.timestamp, value: v)
            case .speed:
                guard let v = sample.speedMbps else { return nil }
                return ChartPoint(timestamp: sample.timestamp, value: v)
            }
        }
        let chartUnit: String = {
            switch chartMetric {
            case .score: return ""
            case .ping: return "мс"
            case .speed: return "Мбит/с"
            }
        }()

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color.opacity(0.18))
                        .frame(width: 34, height: 34)
                    Image(systemName: ch.kind.systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(ch.displayName)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)

                        Text("АКТИВНЫЙ")
                            .font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.2))
                            .foregroundColor(.accentColor)
                            .cornerRadius(4)

                        if engine.mode == .locked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.orange)
                        }
                    }

                    Text("\(ch.interfaceName) • \(ch.ipAddress) • \(ch.status.label)")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    if ch.kind == .wifi {
                        Button(action: { engine.toggleHomeWiFi(interfaceName: ch.interfaceName) }) {
                            Image(systemName: "house.fill")
                                .font(.system(size: 11))
                                .foregroundColor(ch.isHomeWiFi ? .blue : .secondary.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .help("Отметить как домашний Wi-Fi (приоритетный возврат)")
                    }

                    Button(action: { toggleRename(for: ch) }) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Переименовать канал")

                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(ch.score)")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(color)
                        Text("балл")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                }
            }

            if renamingInterface == ch.interfaceName {
                renameBar(interfaceName: ch.interfaceName)
            }

            // Continuous gradient Health Score bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(HealthColor.barGradient(score: ch.score, status: ch.status))
                        .frame(width: max(4, geo.size.width * CGFloat(ch.score) / 100.0))
                }
            }
            .frame(height: 4.5)

            HStack(spacing: 8) {
                metricBox(
                    title: "Скорость",
                    value: formatSpeed(ch.speedMbps),
                    icon: "speedometer"
                )
                metricBox(
                    title: "Пинг",
                    value: ch.avgPingMs.map { "\(Int($0.rounded())) мс" } ?? "—",
                    icon: "timer"
                )
                metricBox(
                    title: "Потери",
                    value: "\(Int(ch.packetLossPct.rounded()))%",
                    icon: "exclamationmark.triangle"
                )
            }

            HStack {
                Text("График")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Picker("", selection: $chartMetric) {
                    ForEach(ChartMetric.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 188)
                .labelsHidden()
            }

            SparklineView(
                points: chartPoints,
                isLowerBetter: chartMetric == .ping,
                unitSuffix: chartUnit,
                fallbackColor: color,
                fixedBounds: chartMetric == .score ? (0.0, 100.0) : nil
            )
        }
        .padding(12)
        .background(Color.primary.opacity(0.06))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
        .cornerRadius(12)
    }

    private func metricBox(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5))
                    .foregroundColor(.secondary)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.05))
        .cornerRadius(8)
    }

    // MARK: - Backup Channels

    private var backupChannelsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Резервные каналы (\(backupChannels.count))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.secondary)

                if engine.lastBackupMultiplier > 1 && !backupChannels.isEmpty {
                    Text("×\(engine.lastBackupMultiplier) эконом")
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08))
                        .foregroundColor(.secondary)
                        .cornerRadius(4)
                        .help("Резервы проверяются реже, так как основной канал стабилен")
                }

                Spacer()
                if engine.isProbing {
                    Text(engine.isRunningSpeedtest ? "Тест скорости..." : "Проверка...")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
            }

            if backupChannels.isEmpty {
                noBackupHint
            } else {
                ForEach(backupChannels) { ch in
                    backupChannelRow(ch)
                }
            }
        }
    }

    private func backupChannelRow(_ ch: NetworkChannel) -> some View {
        let color = HealthColor.swiftUIColor(score: ch.score, status: ch.status)
        let probingThis = engine.probingInterfaces.contains(ch.interfaceName)

        return VStack(spacing: 6) {
            HStack(spacing: 7) {
                PulsingStatusDot(color: color, isProbing: probingThis, size: 7)

                Image(systemName: ch.kind.systemImage)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(ch.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)

                        Text("\(ch.score)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(color.opacity(0.18))
                            .foregroundColor(color)
                            .cornerRadius(4)
                    }

                    Text("\(formatSpeed(ch.speedMbps))  •  \(ch.avgPingMs.map { "\(Int($0.rounded())) мс" } ?? "—")  •  потери \(Int(ch.packetLossPct.rounded()))%")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if ch.kind == .wifi {
                    Button(action: { engine.toggleHomeWiFi(interfaceName: ch.interfaceName) }) {
                        Image(systemName: "house.fill")
                            .font(.system(size: 11))
                            .foregroundColor(ch.isHomeWiFi ? .blue : .secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                    .help("Отметить как домашний Wi-Fi (приоритетный возврат)")
                }

                Button(action: { toggleRename(for: ch) }) {
                    Image(systemName: "pencil")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Переименовать канал")

                if ch.isSwitchable {
                    Button("Выбрать") {
                        engine.switchManually(to: ch.interfaceName)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if renamingInterface == ch.interfaceName {
                renameBar(interfaceName: ch.interfaceName)
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.045))
        .cornerRadius(9)
    }

    private func toggleRename(for ch: NetworkChannel) {
        if renamingInterface == ch.interfaceName {
            renamingInterface = nil
        } else {
            renameDraft = ch.customName ?? ch.displayName
            renamingInterface = ch.interfaceName
        }
    }

    private func renameBar(interfaceName: String) -> some View {
        HStack(spacing: 6) {
            TextField("Например: Телефон 1 или Роутер", text: $renameDraft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
            Button("ОК") {
                engine.renameChannel(interfaceName: interfaceName, newName: renameDraft)
                renamingInterface = nil
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            Button(action: { renamingInterface = nil }) {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
            }
            .buttonStyle(.plain)
        }
    }

    private var noBackupHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "cable.connector")
                .font(.system(size: 15))
                .foregroundColor(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("Нет резервных каналов")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("Подключи смартфон по USB или открой «Справку», чтобы настроить 2-й канал без разрывов.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Справка") {
                tab = .guide
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(10)
        .background(Color.blue.opacity(0.1))
        .cornerRadius(10)
    }

    // MARK: - Events

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Последние переключения")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)

            ForEach(engine.events.prefix(4)) { ev in
                HStack(spacing: 6) {
                    Text(Self.timeFormatter.string(from: ev.timestamp))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text("\(ev.fromName) → \(ev.toName)")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                    Text(ev.reason)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.035))
        .cornerRadius(8)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi")
                .font(.system(size: 24))
                .foregroundColor(.secondary)
            Text("Поиск сетевых интерфейсов...")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Color.primary.opacity(0.05))
        .cornerRadius(12)
    }

    // MARK: - Footer

    private var footerBar: some View {
        Button(action: onQuitAndRestore) {
            HStack(spacing: 6) {
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .semibold))
                Text("Выключить и вернуть как было")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(.red)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.red.opacity(0.15))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.red.opacity(0.45), lineWidth: 1)
            )
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func formatSpeed(_ speedMbps: Double?) -> String {
        guard let speed = speedMbps else { return "—" }
        if speed < 1.0 {
            return String(format: "%.2f Мбит/с", speed)
        }
        return String(format: "%.1f Мбит/с", speed)
    }
}
