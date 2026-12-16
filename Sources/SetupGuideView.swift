import SwiftUI
import AppKit

public struct SetupGuideView: View {
    public let onBack: () -> Void
    @State private var copiedCommand = false

    private let androidInstallCommand = "curl -fsSL https://github.com/s4wbvnny/BetterTether/releases/download/v0.9.3/bettertether-darwin-$(uname -m | sed 's/x86_64/x64/').tar.gz | tar -xz -C /tmp && sudo mkdir -p /usr/local/bin && sudo mv /tmp/bettertether-darwin-* /usr/local/bin/bettertether && sudo bettertether"

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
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
                Text("Справка и советы")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    // 1. iPhone USB
                    guideCard(
                        icon: "iphone",
                        title: "1. Подключение iPhone по USB (Intel и Apple Silicon)",
                        color: .blue,
                        steps: [
                            "Подключи iPhone кабелем к Mac и нажми «Доверять» на экране смартфона.",
                            "Выключи Wi-Fi на iPhone (чтобы раздавал мобильный интернет, а не роутер).",
                            "На iPhone: Настройки → Режим модема → «Разрешать другим» (при запросе выбери «Только USB»).",
                            "Важно на macOS: Системные настройки → Сеть → iPhone USB → сними галочку «Отключить, если не используется», иначе Mac будет гасить USB-сеть при активном Wi-Fi."
                        ]
                    )

                    // 2. Android USB + Bluetooth
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "cable.connector")
                                .foregroundColor(.green)
                            Text("2. Подключение Android (USB и Bluetooth)")
                                .font(.system(size: 12.5, weight: .semibold))
                        }

                        Text("Некоторые Android-смартфоны работают через CDC-NCM из коробки, но большинство используют RNDIS. Для них ставится бесплатный готовый бинарник BetterTether (работает на Intel и Apple Silicon без Xcode, Homebrew и отключения SIP):")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Text(androidInstallCommand)
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.18))
                                .cornerRadius(6)

                            Button(action: copyCommand) {
                                HStack(spacing: 3) {
                                    Image(systemName: copiedCommand ? "checkmark.circle.fill" : "doc.on.doc")
                                    Text(copiedCommand ? "Скопировано" : "Копировать")
                                }
                                .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                        }

                        Text("После первого запуска достаточно включать на Android «USB-модем» и запускать: sudo bettertether. Альтернатива без установки: «Bluetooth-модем» или Wi-Fi-точка доступа.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // 3. LinkPulse features
                    guideCard(
                        icon: "waveform.path.ecg",
                        title: "3. Функции LinkPulse",
                        color: .teal,
                        steps: [
                            "Авто — мониторит все подключённые каналы параллельно без разрывов. Меняет маршрут при обрыве (~10 сек) или когда другой канал стабильно быстрее (~20 сек, пауза от дёргания 45 сек).",
                            "Фикс (🔒) — замораживает текущий канал на время важного созвона (Zoom / Meet), при этом мониторинг других каналов продолжается.",
                            "Домашний Wi-Fi (🏠) — отметь домашнюю сеть иконкой домика. Как только на ней вернётся стабильный интернет, LinkPulse вернёт трафик обратно и пришлёт уведомление.",
                            "Балл комфорта (0–100) — считается от скорости загрузки (логарифмическая шкала) минус штрафы за потери пакетов (−2.5 за каждый %), высокий пинг (>60 мс) и джиттер (>20 мс).",
                            "Выключить и вернуть как было — восстанавливает исходный порядок сетей macOS за долю секунды."
                        ]
                    )

                    // 4. FAQ
                    guideCard(
                        icon: "questionmark.circle",
                        title: "4. Частые проблемы (FAQ)",
                        color: .orange,
                        steps: [
                            "iPhone USB в статусе «Не подключено»: открой «Режим модема» на экране iPhone на 5 секунд, проверь что в Системных настройках снята галочка «Отключить, если не используется», а в Настройки → Сотовая связь → Сотовая сеть передачи данных → Режим модема указан APN internet.",
                            "Вместо скорости прочерк «—»: канал только подключился или ещё идёт замер. Нажми кнопку ⚡ сверху для внеочередного теста.",
                            "Во время блэкаута мобильный интернет еле грузит (0.2 Мбит/с): на смартфоне попробуй временно переключить сеть с 4G/LTE на 3G или выбрать другого оператора в нацроуминге."
                        ]
                    )
                }
            }
        }
        .padding(14)
    }

    private func guideCard(icon: String, title: String, color: Color, steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                HStack(alignment: .top, spacing: 6) {
                    Text("\(idx + 1).")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(step)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05))
        .cornerRadius(10)
    }

    private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(androidInstallCommand, forType: .string)
        copiedCommand = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedCommand = false
        }
    }
}
