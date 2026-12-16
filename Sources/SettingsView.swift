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
        let l = engine.l10n
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Text(l.settingsTitle)
                    .font(.system(size: 13, weight: .semibold))

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text(l.backButton)
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Language selector (instant live switch)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l.languageLabel)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        Picker("", selection: Binding(
                            get: { engine.settings.language },
                            set: { engine.settings.language = $0 }
                        )) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    // Presets
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l.presetsHeader)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        HStack(spacing: 6) {
                            presetButton(.eco, title: l.presetTitle(.eco), subtitle: l.presetEcoSub)
                            presetButton(.balanced, title: l.presetTitle(.balanced), subtitle: l.presetBalancedSub)
                            presetButton(.max, title: l.presetTitle(.max), subtitle: l.presetMaxSub)
                        }
                    }

                    // Basic settings
                    VStack(alignment: .leading, spacing: 10) {
                        Text(l.basicHeader)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        // Home Wi-Fi SSID
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l.homeWiFiLabel)
                                .font(.system(size: 12, weight: .semibold))

                            HStack(spacing: 6) {
                                TextField(l.homeWiFiPlaceholder, text: $homeSSIDInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))

                                Button(l.saveButton) {
                                    engine.settings.homeWiFiSSID = homeSSIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            if let currentWiFiSSID = engine.channels.first(where: { $0.kind == .wifi })?.ssid,
                               !currentWiFiSSID.isEmpty,
                               currentWiFiSSID != engine.settings.homeWiFiSSID {
                                Button(l.useCurrentWiFi(currentWiFiSSID)) {
                                    homeSSIDInput = currentWiFiSSID
                                    engine.settings.homeWiFiSSID = currentWiFiSSID
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            } else if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14,
                                      !engine.isWiFiLocationAuthorized,
                                      engine.channels.first(where: { $0.kind == .wifi })?.ssid == nil {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(l.wifiLocationHint)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Button(l.allowWiFiLocationButton) {
                                        engine.requestWiFiLocationAccess()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }

                        Divider()

                        // Speedtest interval
                        VStack(alignment: .leading, spacing: 5) {
                            Text(l.speedtestFreqLabel)
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.speedtestIntervalSec },
                                set: { engine.settings.speedtestIntervalSec = $0 }
                            )) {
                                ForEach(SpeedtestIntervalOption.allCases) { opt in
                                    Text(l.speedtestIntervalTitle(opt)).tag(opt.rawValue)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        // Test payload size
                        VStack(alignment: .leading, spacing: 5) {
                            Text(l.payloadSizeLabel)
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.speedtestSizeKB },
                                set: { engine.settings.speedtestSizeKB = $0 }
                            )) {
                                Text(l.sizeKB(256)).tag(256)
                                Text(l.sizeKB(512)).tag(512)
                                Text(l.sizeKB(1024)).tag(1024)
                                Text(l.sizeKB(2048)).tag(2048)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        Toggle(l.compactMenuBarLabel, isOn: Binding(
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
                        Text(l.advancedHeader)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(l.primaryCheckIntervalLabel)
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.pingIntervalSec },
                                set: { engine.settings.pingIntervalSec = $0 }
                            )) {
                                Text(l.secFull(3)).tag(3)
                                Text(l.secFull(5)).tag(5)
                                Text(l.secFull(10)).tag(10)
                                Text(l.secFull(15)).tag(15)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Toggle(l.adaptiveBackupLabel, isOn: Binding(
                                get: { engine.settings.adaptiveBackupProbing },
                                set: { engine.settings.adaptiveBackupProbing = $0 }
                            ))
                            .font(.system(size: 11.5, weight: .medium))

                            Text(l.adaptiveBackupDesc)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text(l.packetsPerPingLabel)
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { engine.settings.pingPacketCount },
                                set: { engine.settings.pingPacketCount = $0 }
                            )) {
                                Text(l.packetsShort(2)).tag(2)
                                Text(l.packetsShort(4)).tag(4)
                                Text(l.packetsShort(6)).tag(6)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text(l.pingHostLabel)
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

                                Button(l.okButton) {
                                    let trimmed = pingHostInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    engine.settings.pingTargetHost = trimmed.isEmpty ? "1.1.1.1" : trimmed
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(l.lossThresholdLabel)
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
                            Text(l.cooldownLabel)
                                .font(.system(size: 12, weight: .semibold))

                            Picker("", selection: Binding(
                                get: { Int(engine.settings.antiFlapCooldownSec) },
                                set: { engine.settings.antiFlapCooldownSec = TimeInterval($0) }
                            )) {
                                Text(l.secShort(15)).tag(15)
                                Text(l.secShort(30)).tag(30)
                                Text(l.secShort(45)).tag(45)
                                Text(l.secShort(60)).tag(60)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        Button(l.resetDefaultsButton) {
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
                            Text(engine.isAuthorized ? l.ruleInstalled : l.ruleMissing)
                                .font(.system(size: 12, weight: .semibold))
                        }

                        Text(l.ruleExplanation)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)

                        HStack {
                            if engine.isAuthorized {
                                Button(l.removeRuleButton) {
                                    Task { await engine.removeSystemAuthorization() }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Button(l.allowRuleButton) {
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

    private func presetButton(_ preset: SettingsPreset, title: String, subtitle: String) -> some View {
        let isMatch = (engine.settings == engine.settings.applyingPreset(preset))
        return Button(action: { engine.applyPreset(preset) }) {
            VStack(spacing: 2) {
                Text(title)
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
