import SwiftUI

public struct SettingsView: View {
    @ObservedObject public var engine: FailoverEngine
    public let onBack: () -> Void
    @State private var homeSSIDInput: String = ""
    @State private var pingHostInput: String = ""

    public init(engine: FailoverEngine, onBack: @escaping () -> Void) {
        self.engine = engine
        self.onBack = onBack
        self._homeSSIDInput = State(initialValue: engine.settings.homeWiFiSSID)
        self._pingHostInput = State(initialValue: engine.settings.pingTargetHost)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Text("Настройки")
                    .font(.system(size: 13, weight: .semibold))

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Назад")
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Presets
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Профили (1 клик)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        HStack(spacing: 6) {
                            presetButton(.eco, subtitle: "10с / 256КБ")
                            presetButton(.balanced, subtitle: "5с / 512КБ")
                            presetButton(.max, subtitle: "3с / 1МБ")
                        }
                    }

                    // Basic settings
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Основные")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        // Home Wi-Fi SSID
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Домашний Wi-Fi (приоритетный возврат)")
                                .font(.system(size: 12, weight: .semibold))

                            HStack(spacing: 6) {
                                TextField("Например: Home_WiFi", text: $homeSSIDInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))

                                Button("Сохранить") {
                                    engine.settings.homeWiFiSSID = homeSSIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            if let currentWiFiSSID = engine.channels.first(where: { $0.kind == .wifi })?.ssid,
                               !currentWiFiSSID.isEmpty,
                               currentWiFiSSID != engine.settings.homeWiFiSSID {
                                Button("Взять текущий Wi-Fi: \(currentWiFiSSID)") {
                                    homeSSIDInput = currentWiFiSSID
                                    engine.settings.homeWiFiSSID = currentWiFiSSID
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        Divider()

                        // Speedtest interval
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Частота замера скорости")
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.speedtestIntervalSec },
                                set: { engine.settings.speedtestIntervalSec = $0 }
                            )) {
                                ForEach(SpeedtestIntervalOption.allCases) { opt in
                                    Text(opt.title).tag(opt.rawValue)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        // Test payload size
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Размер тестового пакета")
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.speedtestSizeKB },
                                set: { engine.settings.speedtestSizeKB = $0 }
                            )) {
                                Text("256 КБ").tag(256)
                                Text("512 КБ").tag(512)
                                Text("1 МБ").tag(1024)
                                Text("2 МБ").tag(2048)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        Toggle("Компактный вид в Menu Bar (только точка и Мбит)", isOn: Binding(
                            get: { engine.settings.compactMenuBar },
                            set: { engine.settings.compactMenuBar = $0 }
                        ))
                        .font(.system(size: 11.5))
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // Advanced settings
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Продвинутые")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Интервал проверки основного канала")
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.pingIntervalSec },
                                set: { engine.settings.pingIntervalSec = $0 }
                            )) {
                                Text("3 сек").tag(3)
                                Text("5 сек").tag(5)
                                Text("10 сек").tag(10)
                                Text("15 сек").tag(15)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Toggle("Адаптивный опрос резервов", isOn: Binding(
                                get: { engine.settings.adaptiveBackupProbing },
                                set: { engine.settings.adaptiveBackupProbing = $0 }
                            ))
                            .font(.system(size: 11.5, weight: .medium))

                            Text("Реже проверяет резервные каналы, когда основной стабилен (≥70 баллов), экономя батарею и трафик.")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Пакетов в одном пинге")
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.pingPacketCount },
                                set: { engine.settings.pingPacketCount = $0 }
                            )) {
                                Text("2 пакета").tag(2)
                                Text("4 пакета").tag(4)
                                Text("6 пакетов").tag(6)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Хост для проверки пинга")
                                .font(.system(size: 12, weight: .semibold))

                            HStack(spacing: 6) {
                                Button("1.1.1.1") {
                                    pingHostInput = "1.1.1.1"
                                    engine.settings.pingTargetHost = "1.1.1.1"
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button("8.8.8.8") {
                                    pingHostInput = "8.8.8.8"
                                    engine.settings.pingTargetHost = "8.8.8.8"
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                TextField("1.1.1.1", text: $pingHostInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))

                                Button("ОК") {
                                    let trimmed = pingHostInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    engine.settings.pingTargetHost = trimmed.isEmpty ? "1.1.1.1" : trimmed
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Порог потерь для аварийного перехода:")
                                    .font(.system(size: 11.5))
                                Spacer()
                                Text("\(Int(engine.settings.emergencyLossThresholdPct))%")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            }

                            Slider(
                                value: Binding(
                                    get: { engine.settings.emergencyLossThresholdPct },
                                    set: { engine.settings.emergencyLossThresholdPct = $0 }
                                ),
                                in: 10...50,
                                step: 5
                            )
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Пауза от дёргания (Cooldown)")
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { Int(engine.settings.antiFlapCooldownSec) },
                                set: { engine.settings.antiFlapCooldownSec = TimeInterval($0) }
                            )) {
                                Text("15с").tag(15)
                                Text("30с").tag(30)
                                Text("45с").tag(45)
                                Text("60с").tag(60)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        Button("Сбросить настройки по умолчанию") {
                            engine.resetSettingsToDefault()
                            pingHostInput = engine.settings.pingTargetHost
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // System permissions
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: engine.isAuthorized ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                                .foregroundColor(engine.isAuthorized ? .green : .orange)
                            Text(engine.isAuthorized ? "Системное правило установлено" : "Разрешение не выдано")
                                .font(.system(size: 12, weight: .semibold))
                        }

                        Text("Файл /etc/sudoers.d/linkpulse даёт право менять только порядок сетей без постоянного ввода пароля.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)

                        HStack {
                            if engine.isAuthorized {
                                Button("Удалить системное правило") {
                                    Task { await engine.removeSystemAuthorization() }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Button("Разрешить автопереключение (1 раз)") {
                                    Task { await engine.authorizeSystemSwitching() }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)
                }
            }
        }
        .padding(14)
    }

    private func presetButton(_ preset: SettingsPreset, subtitle: String) -> some View {
        let isMatch = (engine.settings == engine.settings.applyingPreset(preset))
        return Button(action: { engine.applyPreset(preset) }) {
            VStack(spacing: 2) {
                Text(preset.rawValue)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundColor(isMatch ? .white.opacity(0.85) : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(isMatch ? Color.accentColor : Color.primary.opacity(0.06))
            .foregroundColor(isMatch ? .white : .primary)
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}
