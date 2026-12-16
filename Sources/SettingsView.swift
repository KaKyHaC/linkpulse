import SwiftUI

public struct SettingsView: View {
    @ObservedObject public var engine: FailoverEngine
    public let onBack: () -> Void
    @State private var homeSSIDInput: String = ""

    public init(engine: FailoverEngine, onBack: @escaping () -> Void) {
        self.engine = engine
        self.onBack = onBack
        self._homeSSIDInput = State(initialValue: engine.settings.homeWiFiSSID)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                Text("Настройки")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                        Text("Когда на этом Wi-Fi появится стабильный интернет, LinkPulse вернёт трафик обратно и пришлёт уведомление.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // Speedtest Interval
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Частота замера скорости (Мбит/с)")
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

                        Text("Один замер качает ~500 КБ на канал. При 2 мин это ~15 МБ/час на телефон.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // Display & Anti-flap
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Компактный вид в Menu Bar (только точка и Мбит)", isOn: Binding(
                            get: { engine.settings.compactMenuBar },
                            set: { engine.settings.compactMenuBar = $0 }
                        ))
                        .font(.system(size: 11.5))

                        HStack {
                            Text("Порог потерь для аварийного перехода:")
                                .font(.system(size: 11.5))
                            Spacer()
                            Text("\(Int(engine.settings.emergencyLossThresholdPct))%")
                                .font(.system(size: 11.5, weight: .semibold))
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
}
