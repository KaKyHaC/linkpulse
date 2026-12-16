import SwiftUI
import AppKit

public struct SetupGuideView: View {
    public let l10n: L10n
    public let onBack: () -> Void
    @State private var copiedId: String?

    private let androidInstallCommand = "curl -fsSL https://github.com/s4wbvnny/BetterTether/releases/download/v0.9.3/bettertether-darwin-$(uname -m | sed 's/x86_64/x64/').tar.gz | tar -xz -C /tmp && sudo mkdir -p /usr/local/bin && sudo mv /tmp/bettertether-darwin-* /usr/local/bin/bettertether && sudo chmod +x /usr/local/bin/bettertether && sudo xattr -cr /usr/local/bin/bettertether"
    private let androidStartCommand = "sudo nohup bettertether >/tmp/bettertether.log 2>&1 &"
    private let androidStopCommand = "sudo pkill bettertether"

    public init(l10n: L10n = L10n(lang: .en), onBack: @escaping () -> Void) {
        self.l10n = l10n
        self.onBack = onBack
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Text(l10n.guideTitle)
                    .font(.system(size: 13, weight: .semibold))

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text(l10n.backButton)
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    // 1. iPhone USB
                    guideCard(
                        icon: "iphone",
                        title: l10n.guideIPhoneTitle,
                        color: .blue,
                        steps: l10n.guideIPhoneSteps
                    )

                    // 2. Android USB (step-by-step with copyable BetterTether commands)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "cable.connector")
                                .foregroundColor(.green)
                            Text(l10n.guideAndroidTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                        }

                        stepLine(num: 1, text: l10n.guideAndroidStep1)
                        copyableCommandRow(id: "install", command: androidInstallCommand)

                        stepLine(num: 2, text: l10n.guideAndroidStep2)

                        stepLine(num: 3, text: l10n.guideAndroidStep3)
                        copyableCommandRow(id: "start", command: androidStartCommand)

                        stepLine(num: 4, text: l10n.guideAndroidStep4)
                        copyableCommandRow(id: "stop", command: androidStopCommand)

                        stepLine(num: 5, text: l10n.guideAndroidStep5)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(10)

                    // 3. Recommended combinations
                    guideCard(
                        icon: "network",
                        title: l10n.guideCombosTitle,
                        color: .purple,
                        steps: l10n.guideCombosSteps
                    )

                    // 4. LinkPulse features
                    guideCard(
                        icon: "waveform.path.ecg",
                        title: l10n.guideFeaturesTitle,
                        color: .teal,
                        steps: l10n.guideFeaturesSteps
                    )

                    // 5. FAQ
                    guideCard(
                        icon: "questionmark.circle",
                        title: l10n.guideFaqTitle,
                        color: .orange,
                        steps: l10n.guideFaqSteps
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
                    Text(isCopied ? l10n.copiedButton : l10n.copyButton)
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
