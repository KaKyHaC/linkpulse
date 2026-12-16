import SwiftUI
import AppKit

public struct SetupGuideView: View {
    public let onBack: () -> Void
    @State private var copiedId: String?

    private let androidInstallCommand = "curl -fsSL https://github.com/s4wbvnny/BetterTether/releases/download/v0.9.3/bettertether-darwin-$(uname -m | sed 's/x86_64/x64/').tar.gz | tar -xz -C /tmp && sudo mkdir -p /usr/local/bin && sudo mv /tmp/bettertether-darwin-* /usr/local/bin/bettertether && sudo chmod +x /usr/local/bin/bettertether && sudo xattr -cr /usr/local/bin/bettertether"
    private let androidStartCommand = "sudo nohup bettertether >/tmp/bettertether.log 2>&1 &"
    private let androidStopCommand = "sudo pkill bettertether"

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

                    // 2. Android USB + Bluetooth (step-by-step with copyable commands)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "cable.connector")
                                .foregroundColor(.green)
                            Text("2. Подключение Android по USB")
                                .font(.system(size: 12.5, weight: .semibold))
                        }

                        stepLine(
                            num: 1,
                            text: "Один раз установи BetterTether (готовый бинарник для Intel и Apple Silicon — без Xcode, Homebrew и отключения SIP):"
                        )
                        copyableCommandRow(id: "install", command: androidInstallCommand)

                        stepLine(
                            num: 2,
                            text: "Подключи Android кабелем к Mac и включи на смартфоне: Настройки → Точка доступа и модем → «USB-модем»."
                        )

                        stepLine(
                            num: 3,
                            text: "Запускай каждый раз при подключении (в фоне — окно Терминала можно закрывать):"
                        )
                        copyableCommandRow(id: "start", command: androidStartCommand)

                        stepLine(
                            num: 4,
                            text: "Когда закончил работу — останови процесс:"
                        )
                        copyableCommandRow(id: "stop", command: androidStopCommand)

                        stepLine(
                            num: 5,
                            text: "Альтернатива без терминала: скачай готовый BetterTether.dmg (живёт в трее) или используй подключение по Bluetooth ниже."
                        )
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // 3. Bluetooth PAN
                    guideCard(
                        icon: "antenna.radiowaves.left.and.right",
                        title: "3. Подключение по Bluetooth (без кабеля и программ — Android / iPhone)",
                        color: .purple,
                        steps: [
                            "Создай пару Mac ↔ смартфон через Системные настройки → Bluetooth.",
                            "На Android: Настройки → Точка доступа и модем → включи «Bluetooth-модем». На iPhone: Настройки → Режим модема → «Разрешать другим» (выключи Wi-Fi на смартфоне).",
                            "На Mac: Системные настройки → Сеть → Bluetooth PAN (если его нет в списке — нажми «···» → Добавить службу → Bluetooth PAN) и нажми «Подключить» (либо в меню Bluetooth выбери «Подключиться к сети» рядом со смартфоном).",
                            "Ограничения Bluetooth PAN: скорость около 1.5–3 Мбит/с (хватает для работы, чатов и звонков, но USB быстрее), и одновременно по Bluetooth PAN к Mac подключается 1 смартфон.",
                            "Удобная связка на 3 канала без доп. программ: домашний Wi-Fi + iPhone по USB + Android по Bluetooth PAN — все 3 работают параллельно без разрывов."
                        ]
                    )

                    // 4. LinkPulse features
                    guideCard(
                        icon: "waveform.path.ecg",
                        title: "4. Функции LinkPulse",
                        color: .teal,
                        steps: [
                            "Auto (↻) — мониторит все подключённые каналы параллельно без разрывов. Меняет маршрут при обрыве (~10 сек) или когда другой канал стабильно быстрее (~20 сек, пауза от дёргания 45 сек).",
                            "Lock (🔒) — замораживает текущий канал на время важного созвона (Zoom / Meet), при этом мониторинг других каналов продолжается.",
                            "Pause (⏸) — отключает автопереключение, оставляя только мониторинг и ручной выбор.",
                            "Домашний Wi-Fi (🏠) — отметь домашнюю сеть иконкой домика. Как только на ней вернётся стабильный интернет, LinkPulse вернёт трафик обратно и пришлёт уведомление.",
                            "Балл комфорта (0–100) — считается от скорости загрузки (логарифмическая шкала) минус штрафы за потери пакетов (−2.5 за каждый %), высокий пинг (>60 мс) и джиттер (>20 мс).",
                            "Выключить и вернуть как было — восстанавливает исходный порядок сетей macOS за долю секунды."
                        ]
                    )

                    // 5. FAQ
                    guideCard(
                        icon: "questionmark.circle",
                        title: "5. Частые проблемы (FAQ)",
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

    private func stepLine(num: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("\(num).")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copyableCommandRow(id: String, command: String) -> some View {
        let isCopied = (copiedId == id)
        return HStack(spacing: 6) {
            Text(command)
                .font(.system(size: 10.5, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.18))
                .cornerRadius(6)

            Button(action: { copyCommand(id: id, command: command) }) {
                HStack(spacing: 3) {
                    Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    Text(isCopied ? "Скопировано" : "Копировать")
                }
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
        }
        .padding(.leading, 16)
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
                stepLine(num: idx + 1, text: step)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05))
        .cornerRadius(10)
    }

    private func copyCommand(id: String, command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedId = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if copiedId == id {
                copiedId = nil
            }
        }
    }
}
