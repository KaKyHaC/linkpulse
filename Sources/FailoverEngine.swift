import Foundation
import Combine

public struct FailoverDecisionInput {
    public let mode: FailoverMode
    public let channels: [NetworkChannel]
    public let activeInterface: String?
    public let freshlyProbedInterfaces: Set<String>
    public let emergencyBadStreak: Int
    public let betterCandidateStreak: [String: Int]
    public let homeHealthyStreak: Int
    public let lastSwitchAt: Date?
    public let now: Date
    public let settings: AppSettings

    public init(
        mode: FailoverMode,
        channels: [NetworkChannel],
        activeInterface: String?,
        freshlyProbedInterfaces: Set<String>? = nil,
        emergencyBadStreak: Int,
        betterCandidateStreak: [String: Int],
        homeHealthyStreak: Int,
        lastSwitchAt: Date?,
        now: Date,
        settings: AppSettings
    ) {
        self.mode = mode
        self.channels = channels
        self.activeInterface = activeInterface
        self.freshlyProbedInterfaces = freshlyProbedInterfaces ?? Set(channels.map { $0.interfaceName })
        self.emergencyBadStreak = emergencyBadStreak
        self.betterCandidateStreak = betterCandidateStreak
        self.homeHealthyStreak = homeHealthyStreak
        self.lastSwitchAt = lastSwitchAt
        self.now = now
        self.settings = settings
    }
}

public struct FailoverDecisionOutput: Equatable {
    public let targetInterface: String?
    public let reason: String?
    public let isHomeFailback: Bool
    public let nextEmergencyBadStreak: Int
    public let nextBetterCandidateStreak: [String: Int]
    public let nextHomeHealthyStreak: Int
}

@MainActor
public final class FailoverEngine: ObservableObject {
    @Published public private(set) var channels: [NetworkChannel] = []
    @Published public private(set) var mode: FailoverMode = .auto
    @Published public private(set) var isAuthorized: Bool = false
    @Published public private(set) var isProbing: Bool = false
    @Published public private(set) var isRunningSpeedtest: Bool = false
    @Published public private(set) var probingInterfaces: Set<String> = []
    @Published public private(set) var lastBackupMultiplier: Int = 1
    @Published public private(set) var events: [SwitchEvent] = []
    @Published public private(set) var lastError: String?
    @Published public var settings: AppSettings {
        didSet {
            settingsStore.saveSettings(settings)
            applySettingsToChannels()
        }
    }

    public var l10n: L10n {
        L10n(lang: settings.language)
    }

    public var isWiFiLocationAuthorized: Bool {
        discovery.isWiFiLocationAuthorized
    }

    public func requestWiFiLocationAccess() {
        discovery.requestWiFiLocationAccess()
    }

    public var activeChannel: NetworkChannel? {
        channels.first(where: { $0.isActive }) ?? channels.first
    }

    private let settingsStore = SettingsStore()
    private let discovery = NetworkDiscovery()
    private let prober = InterfaceProber()
    private let switcher: RouteSwitcher
    private let notifier = NotificationManager()

    private var enabledServiceNames: [String] = []
    private var monitorTask: Task<Void, Never>?
    private var isCycleInFlight = false
    private var lastHealthProbeAtByIface: [String: Date] = [:]
    private var lastSpeedtestAtByIface: [String: Date] = [:]
    private var lastSwitchAt: Date?
    private var emergencyBadStreak: Int = 0
    private var betterCandidateStreak: [String: Int] = [:]
    private var homeHealthyStreak: Int = 0
    private var hasNotifiedHomeDown = false

    public init() {
        let loaded = settingsStore.loadSettings()
        self.settings = loaded
        self.switcher = RouteSwitcher(settingsStore: settingsStore)
        self.isAuthorized = switcher.isAuthorized()
    }

    public init(
        demoChannels: [NetworkChannel],
        demoEvents: [SwitchEvent] = [],
        mode: FailoverMode = .auto,
        isAuthorized: Bool = true,
        settings: AppSettings = .default
    ) {
        self.settings = settings
        self.switcher = RouteSwitcher(settingsStore: settingsStore)
        self.channels = demoChannels
        self.events = demoEvents
        self.mode = mode
        self.isAuthorized = isAuthorized
    }

    public func start() {
        notifier.requestAuthorizationIfNeeded()
        isAuthorized = switcher.refreshAuthorization()

        discovery.startWatching { [weak self] in
            Task { @MainActor [weak self] in
                await self?.runProbeCycle(forceSpeedtest: false)
            }
        }

        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runProbeCycle(forceSpeedtest: true)
            while !Task.isCancelled {
                let intervalNs = UInt64(max(2, self.settings.pingIntervalSec)) * 1_000_000_000
                try? await Task.sleep(nanoseconds: intervalNs)
                if Task.isCancelled { break }
                await self.runProbeCycle(forceSpeedtest: false)
            }
        }
    }

    public func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        discovery.stopWatching()
    }

    public func shutdownAndRestore() {
        stop()
        switcher.restoreOriginalOrderSync()
    }

    public func setMode(_ newMode: FailoverMode) {
        mode = newMode
    }

    public func applyPreset(_ preset: SettingsPreset) {
        settings = settings.applyingPreset(preset)
    }

    public func resetSettingsToDefault() {
        var fresh = AppSettings.default
        fresh.homeWiFiSSID = settings.homeWiFiSSID
        fresh.customNamesByKey = settings.customNamesByKey
        fresh.manualHomeInterfaces = settings.manualHomeInterfaces
        settings = fresh
    }

    public func authorizeSystemSwitching() async {
        let ok = await switcher.installSudoersRule()
        isAuthorized = ok
        if ok {
            lastError = nil
            notifier.send(title: "LinkPulse", body: l10n.notifAuthGranted)
        } else {
            lastError = l10n.errInstallRule
        }
    }

    public func removeSystemAuthorization() async {
        _ = await switcher.removeSudoersRule()
        isAuthorized = switcher.refreshAuthorization()
    }

    public func runSpeedtestNow() {
        Task { @MainActor [weak self] in
            await self?.runProbeCycle(forceSpeedtest: true)
        }
    }

    public func switchManually(to interfaceName: String) {
        Task { @MainActor [weak self] in
            guard let self = self,
                  let target = self.channels.first(where: { $0.interfaceName == interfaceName }) else { return }
            let prevName = self.activeChannel?.displayName ?? "—"
            let outcome = await self.switcher.switchTo(
                channel: target,
                allChannels: self.channels,
                allEnabledServiceNames: self.enabledServiceNames
            )
            self.handleSwitchOutcome(outcome, fromName: prevName, toChannel: target, reason: self.l10n.reasonManual, isManual: true)
        }
    }

    public func renameChannel(interfaceName: String, newName: String) {
        guard let ch = channels.first(where: { $0.interfaceName == interfaceName }) else { return }
        let key = channelStorageKey(ch)
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            settings.customNamesByKey.removeValue(forKey: key)
        } else {
            settings.customNamesByKey[key] = trimmed
        }
    }

    public func toggleHomeWiFi(interfaceName: String) {
        guard let ch = channels.first(where: { $0.interfaceName == interfaceName }) else { return }
        if let ssid = ch.ssid, !ssid.isEmpty {
            settings.homeWiFiSSID = ssid
        } else {
            if settings.manualHomeInterfaces.contains(interfaceName) {
                settings.manualHomeInterfaces.removeAll { $0 == interfaceName }
            } else {
                settings.manualHomeInterfaces.append(interfaceName)
            }
        }
    }

    // MARK: - Probe & Decision Cycle

    public func runProbeCycle(forceSpeedtest: Bool) async {
        guard !isCycleInFlight else { return }
        isCycleInFlight = true
        isProbing = true
        defer {
            isCycleInFlight = false
            isProbing = false
            isRunningSpeedtest = false
            probingInterfaces = []
        }

        let (discovered, serviceNames) = await discovery.discoverActiveInterfaces()
        self.enabledServiceNames = serviceNames

        if !serviceNames.isEmpty {
            switcher.snapshotOriginalOrderIfNeeded(serviceNames)
        }

        let now = Date()
        let previousByIface = Dictionary(uniqueKeysWithValues: channels.map { ($0.interfaceName, $0) })

        let currentActive = channels.first(where: { $0.isActive }) ?? channels.first
        let multiplier = Self.backupProbeIntervalMultiplier(
            activeScore: currentActive?.score ?? 50,
            activeLossPct: currentActive?.packetLossPct ?? 0,
            adaptiveEnabled: settings.adaptiveBackupProbing
        )
        self.lastBackupMultiplier = multiplier

        let basePingInterval = TimeInterval(max(2, settings.pingIntervalSec))
        let healthTargets = discovered.filter { item in
            if forceSpeedtest || item.isPrimaryDefaultRoute { return true }
            guard let prev = previousByIface[item.interfaceName],
                  let lastHealth = lastHealthProbeAtByIface[item.interfaceName] else {
                return true
            }
            var effectiveInterval = basePingInterval * Double(multiplier)
            if isHomeInterface(item: item) && prev.status == .offline {
                effectiveInterval = min(effectiveInterval, 15.0)
            }
            return now.timeIntervalSince(lastHealth) >= effectiveInterval
        }

        probingInterfaces = Set(healthTargets.map { $0.interfaceName })

        let targetHost = settings.pingTargetHost
        let packetCount = settings.pingPacketCount

        let healthResults: [String: HealthProbeResult] = await withTaskGroup(of: HealthProbeResult.self) { group in
            for item in healthTargets {
                group.addTask { [prober] in
                    await prober.probeHealth(interface: item.interfaceName, targetHost: targetHost, packetCount: packetCount)
                }
            }
            var map: [String: HealthProbeResult] = [:]
            for await res in group {
                map[res.interfaceName] = res
            }
            return map
        }

        for item in healthTargets {
            lastHealthProbeAtByIface[item.interfaceName] = now
        }

        let speedTargets = healthTargets.filter { item in
            if forceSpeedtest { return true }
            let health = healthResults[item.interfaceName]
            let hasLink = (health?.httpOK ?? false) || ((health?.ping.packetLossPct ?? 100.0) < 100.0)
            guard hasLink else { return false }
            guard let prev = previousByIface[item.interfaceName] else { return true }
            if prev.status == .offline { return true }
            if prev.speedMbps == nil && (health?.httpOK ?? false) { return true }

            guard settings.speedtestIntervalSec > 0 else { return false }
            let lastSpeed = lastSpeedtestAtByIface[item.interfaceName] ?? prev.lastSpeedTestAt
            guard let lastSpeed = lastSpeed else { return true }
            let effectiveSpeedInterval: TimeInterval = item.isPrimaryDefaultRoute
                ? TimeInterval(settings.speedtestIntervalSec)
                : TimeInterval(settings.speedtestIntervalSec) * Double(multiplier)
            return now.timeIntervalSince(lastSpeed) >= effectiveSpeedInterval
        }

        var speedResults: [String: SpeedProbeResult] = [:]
        if !speedTargets.isEmpty {
            isRunningSpeedtest = true
            let sizeKB = settings.speedtestSizeKB
            speedResults = await withTaskGroup(of: SpeedProbeResult.self) { group in
                for item in speedTargets {
                    group.addTask { [prober] in
                        await prober.probeSpeed(interface: item.interfaceName, sizeKB: sizeKB)
                    }
                }
                var map: [String: SpeedProbeResult] = [:]
                for await res in group {
                    map[res.interfaceName] = res
                }
                return map
            }
            for item in speedTargets {
                lastSpeedtestAtByIface[item.interfaceName] = now
            }
        }

        var updatedChannels: [NetworkChannel] = []

        for item in discovered {
            let prev = previousByIface[item.interfaceName]
            let key = storageKeyFor(interfaceName: item.interfaceName, serviceName: item.serviceName, ssid: item.ssid)
            let customName = settings.customNamesByKey[key]
            let isHome = isHomeInterface(item: item)

            if let health = healthResults[item.interfaceName] {
                let speedRes = speedResults[item.interfaceName]
                let pingAvg = health.ping.avgMs
                let jitter = health.ping.jitterMs
                let loss = health.ping.packetLossPct
                let httpOK = health.httpOK
                let ttfb = health.ttfbMs

                var speedMbps = speedRes?.speedMbps ?? prev?.speedMbps
                let lastSpeedAt = (speedRes?.speedMbps != nil) ? now : prev?.lastSpeedTestAt
                if !httpOK && loss >= 99.9 {
                    speedMbps = nil
                }

                let score = InterfaceProber.computeHealthScore(
                    avgPingMs: pingAvg,
                    jitterMs: jitter,
                    packetLossPct: loss,
                    httpOK: httpOK,
                    speedMbps: speedMbps
                )
                let status = InterfaceProber.classifyStatus(score: score, httpOK: httpOK, packetLossPct: loss, avgPingMs: pingAvg)

                let sample = ProbeSample(
                    timestamp: now,
                    avgPingMs: pingAvg,
                    jitterMs: jitter,
                    packetLossPct: loss,
                    httpOK: httpOK,
                    ttfbMs: ttfb,
                    speedMbps: speedMbps,
                    score: score
                )

                var history = prev?.history ?? []
                history.append(sample)
                if history.count > 24 {
                    history.removeFirst(history.count - 24)
                }

                updatedChannels.append(
                    NetworkChannel(
                        interfaceName: item.interfaceName,
                        serviceName: item.serviceName,
                        ipAddress: item.ipAddress,
                        gateway: item.gateway,
                        ssid: item.ssid,
                        kind: item.kind,
                        customName: customName,
                        isActive: item.isPrimaryDefaultRoute,
                        isHomeWiFi: isHome,
                        status: status,
                        score: score,
                        avgPingMs: pingAvg,
                        jitterMs: jitter,
                        packetLossPct: loss,
                        httpOK: httpOK,
                        ttfbMs: ttfb,
                        speedMbps: speedMbps,
                        lastSpeedTestAt: lastSpeedAt,
                        lastProbeAt: now,
                        history: history
                    )
                )
            } else if var carried = prev {
                carried.isActive = item.isPrimaryDefaultRoute
                carried.isHomeWiFi = isHome
                carried.customName = customName
                updatedChannels.append(carried)
            }
        }

        // Ensure active channel stays first or clearly marked
        self.channels = updatedChannels

        if let home = updatedChannels.first(where: { $0.isHomeWiFi }) {
            if home.status == .offline {
                hasNotifiedHomeDown = true
            }
        }

        let decision = Self.evaluateFailoverDecision(
            FailoverDecisionInput(
                mode: mode,
                channels: updatedChannels,
                activeInterface: updatedChannels.first(where: { $0.isActive })?.interfaceName,
                freshlyProbedInterfaces: Set(healthResults.keys),
                emergencyBadStreak: emergencyBadStreak,
                betterCandidateStreak: betterCandidateStreak,
                homeHealthyStreak: homeHealthyStreak,
                lastSwitchAt: lastSwitchAt,
                now: now,
                settings: settings
            )
        )

        self.emergencyBadStreak = decision.nextEmergencyBadStreak
        self.betterCandidateStreak = decision.nextBetterCandidateStreak
        self.homeHealthyStreak = decision.nextHomeHealthyStreak

        if let targetIface = decision.targetInterface,
           let targetChannel = updatedChannels.first(where: { $0.interfaceName == targetIface }),
           isAuthorized {
            let prevName = updatedChannels.first(where: { $0.isActive })?.displayName ?? "—"
            let outcome = await switcher.switchTo(
                channel: targetChannel,
                allChannels: updatedChannels,
                allEnabledServiceNames: enabledServiceNames
            )
            handleSwitchOutcome(
                outcome,
                fromName: prevName,
                toChannel: targetChannel,
                reason: decision.reason ?? l10n.reasonAutoSwitch,
                isHomeFailback: decision.isHomeFailback
            )
        }
    }

    private func handleSwitchOutcome(
        _ outcome: SwitchOutcome,
        fromName: String,
        toChannel: NetworkChannel,
        reason: String,
        isHomeFailback: Bool = false,
        isManual: Bool = false
    ) {
        switch outcome {
        case .success:
            lastError = nil
            lastSwitchAt = Date()
            for idx in channels.indices {
                channels[idx].isActive = (channels[idx].interfaceName == toChannel.interfaceName)
            }
            let event = SwitchEvent(
                fromName: fromName,
                toName: toChannel.displayName,
                reason: reason
            )
            events.insert(event, at: 0)
            if events.count > 20 {
                events.removeLast(events.count - 20)
            }
            if isHomeFailback || hasNotifiedHomeDown && toChannel.isHomeWiFi {
                hasNotifiedHomeDown = false
                notifier.send(
                    title: l10n.notifHomeTitle,
                    body: l10n.notifHomeBody(toChannel.displayName)
                )
            } else if !isManual {
                notifier.send(
                    title: l10n.notifSwitchedTitle(toChannel.displayName),
                    body: reason
                )
            }
        case .needsAuthorization:
            isAuthorized = false
            lastError = l10n.errAuthRequired
        case .failed(let msg):
            lastError = msg
        }
    }

    private func applySettingsToChannels() {
        for idx in channels.indices {
            let ch = channels[idx]
            let key = channelStorageKey(ch)
            channels[idx].customName = settings.customNamesByKey[key]
            channels[idx].isHomeWiFi = (ch.kind == .wifi && ch.ssid == settings.homeWiFiSSID) ||
                settings.manualHomeInterfaces.contains(ch.interfaceName)
        }
    }

    private func isHomeInterface(item: DiscoveredInterface) -> Bool {
        if item.kind == .wifi, let ssid = item.ssid, !settings.homeWiFiSSID.isEmpty {
            return ssid.caseInsensitiveCompare(settings.homeWiFiSSID) == .orderedSame
        }
        return settings.manualHomeInterfaces.contains(item.interfaceName)
    }

    private func channelStorageKey(_ ch: NetworkChannel) -> String {
        storageKeyFor(interfaceName: ch.interfaceName, serviceName: ch.serviceName, ssid: ch.ssid)
    }

    private func storageKeyFor(interfaceName: String, serviceName: String?, ssid: String?) -> String {
        if let ssid = ssid, !ssid.isEmpty { return "ssid:\(ssid)" }
        if let svc = serviceName, !svc.isEmpty { return "svc:\(svc)" }
        return "if:\(interfaceName)"
    }

    // MARK: - Pure Failover Decision Engine (Unit-Testable)

    nonisolated public static func backupProbeIntervalMultiplier(
        activeScore: Int,
        activeLossPct: Double,
        adaptiveEnabled: Bool
    ) -> Int {
        guard adaptiveEnabled else { return 1 }
        if activeScore >= 70 && activeLossPct < 5.0 { return 4 }
        if activeScore >= 40 && activeLossPct < 10.0 { return 2 }
        return 1
    }

    nonisolated public static func evaluateFailoverDecision(_ input: FailoverDecisionInput) -> FailoverDecisionOutput {
        guard input.mode == .auto else {
            return FailoverDecisionOutput(
                targetInterface: nil,
                reason: nil,
                isHomeFailback: false,
                nextEmergencyBadStreak: 0,
                nextBetterCandidateStreak: [:],
                nextHomeHealthyStreak: 0
            )
        }

        let switchable = input.channels.filter { $0.isSwitchable }
        guard switchable.count >= 2 else {
            return FailoverDecisionOutput(
                targetInterface: nil,
                reason: nil,
                isHomeFailback: false,
                nextEmergencyBadStreak: 0,
                nextBetterCandidateStreak: [:],
                nextHomeHealthyStreak: 0
            )
        }

        let active = switchable.first(where: { $0.interfaceName == input.activeInterface }) ?? switchable.first!
        let backups = switchable.filter { $0.interfaceName != active.interfaceName }

        // 1. Home Wi-Fi Priority Failback
        var nextHomeStreak = input.homeHealthyStreak
        if !active.isHomeWiFi, let home = backups.first(where: { $0.isHomeWiFi }) {
            if input.freshlyProbedInterfaces.contains(home.interfaceName) {
                let speedOK = (home.speedMbps ?? 0) >= 3.0 || (home.httpOK && (home.avgPingMs ?? 999) < 80)
                let isHomeStable = home.httpOK && home.packetLossPct <= 2.0 && (home.avgPingMs ?? 999) < 150 && speedOK
                if isHomeStable {
                    nextHomeStreak += 1
                    if nextHomeStreak >= 3 {
                        let l = L10n(lang: input.settings.language)
                        return FailoverDecisionOutput(
                            targetInterface: home.interfaceName,
                            reason: l.reasonHomeRecovered,
                            isHomeFailback: true,
                            nextEmergencyBadStreak: 0,
                            nextBetterCandidateStreak: [:],
                            nextHomeHealthyStreak: 0
                        )
                    }
                } else {
                    nextHomeStreak = 0
                }
            }
        } else {
            nextHomeStreak = 0
        }

        // 2. Emergency Failover (active channel down or high packet loss, with 15s anti-ping-pong cooldown)
        let inEmergencyCooldown: Bool = {
            guard let last = input.lastSwitchAt else { return false }
            return input.now.timeIntervalSince(last) < 15.0
        }()
        let isActiveEmergency = !active.httpOK || active.packetLossPct >= input.settings.emergencyLossThresholdPct || active.status == .offline
        var nextEmergencyStreak = input.emergencyBadStreak
        if input.freshlyProbedInterfaces.contains(active.interfaceName) {
            if isActiveEmergency {
                nextEmergencyStreak += 1
                if nextEmergencyStreak >= 2 && !inEmergencyCooldown {
                    if let bestBackup = backups
                        .filter({ candidate in
                            candidate.status != .offline &&
                            candidate.score >= active.score + 15 &&
                            (candidate.httpOK || candidate.packetLossPct <= active.packetLossPct - 20.0)
                        })
                        .sorted(by: { $0.score > $1.score })
                        .first {
                        let l = L10n(lang: input.settings.language)
                        return FailoverDecisionOutput(
                            targetInterface: bestBackup.interfaceName,
                            reason: !active.httpOK ? l.reasonLinkLost : l.reasonPacketLoss(Int(active.packetLossPct)),
                            isHomeFailback: bestBackup.isHomeWiFi,
                            nextEmergencyBadStreak: 0,
                            nextBetterCandidateStreak: [:],
                            nextHomeHealthyStreak: nextHomeStreak
                        )
                    }
                }
            } else {
                nextEmergencyStreak = 0
            }
        }

        // 3. Smart Upgrade (anti-flap cooldown + consistent superiority over 4 cycles)
        let inCooldown: Bool = {
            guard let last = input.lastSwitchAt else { return false }
            return input.now.timeIntervalSince(last) < input.settings.antiFlapCooldownSec
        }()

        var nextBetter = input.betterCandidateStreak
        if inCooldown {
            return FailoverDecisionOutput(
                targetInterface: nil,
                reason: nil,
                isHomeFailback: false,
                nextEmergencyBadStreak: nextEmergencyStreak,
                nextBetterCandidateStreak: [:],
                nextHomeHealthyStreak: nextHomeStreak
            )
        }

        var chosenUpgrade: NetworkChannel?
        for candidate in backups {
            guard input.freshlyProbedInterfaces.contains(candidate.interfaceName) else {
                continue
            }

            let scoreDiff = candidate.score - active.score
            let speedAdvantageOK: Bool = {
                if let cSpeed = candidate.speedMbps, let aSpeed = active.speedMbps, aSpeed > 0.05 {
                    return cSpeed >= aSpeed * 1.8
                }
                return true
            }()

            if candidate.status == .healthy && scoreDiff >= input.settings.smartUpgradeScoreDelta && speedAdvantageOK {
                let count = (nextBetter[candidate.interfaceName] ?? 0) + 1
                nextBetter[candidate.interfaceName] = count
                if count >= 4 {
                    if chosenUpgrade == nil || candidate.score > chosenUpgrade!.score {
                        chosenUpgrade = candidate
                    }
                }
            } else {
                nextBetter[candidate.interfaceName] = 0
            }
        }

        if let upgrade = chosenUpgrade {
            let l = L10n(lang: input.settings.language)
            return FailoverDecisionOutput(
                targetInterface: upgrade.interfaceName,
                reason: l.reasonFaster(newScore: upgrade.score, oldScore: active.score),
                isHomeFailback: upgrade.isHomeWiFi,
                nextEmergencyBadStreak: 0,
                nextBetterCandidateStreak: [:],
                nextHomeHealthyStreak: 0
            )
        }

        return FailoverDecisionOutput(
            targetInterface: nil,
            reason: nil,
            isHomeFailback: false,
            nextEmergencyBadStreak: nextEmergencyStreak,
            nextBetterCandidateStreak: nextBetter,
            nextHomeHealthyStreak: nextHomeStreak
        )
    }
}
