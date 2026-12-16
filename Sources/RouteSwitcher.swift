import Foundation

public enum SwitchOutcome {
    case success
    case needsAuthorization
    case failed(String)
}

public final class RouteSwitcher {
    public static let sudoersPath = "/etc/sudoers.d/linkpulse"
    private let settingsStore: SettingsStore
    private let authLock = NSLock()
    private var cachedAuthorized: Bool?

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public func isAuthorized() -> Bool {
        authLock.lock()
        let cached = cachedAuthorized
        authLock.unlock()
        if let cached = cached {
            return cached
        }
        return refreshAuthorization()
    }

    @discardableResult
    public func refreshAuthorization() -> Bool {
        let res = ShellRunner.runSync(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "-l", "/usr/sbin/networksetup"],
            timeout: 2.0
        )
        let ok = res.exitCode == 0
        authLock.lock()
        cachedAuthorized = ok
        authLock.unlock()
        return ok
    }

    public func invalidateAuthorizationCache() {
        authLock.lock()
        cachedAuthorized = nil
        authLock.unlock()
    }

    public func installSudoersRule() async -> Bool {
        let username = NSUserName()
        let ruleLine = "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -ordernetworkservices *, /sbin/route -n change default *, /sbin/route -n add default *, /sbin/route -n delete default *"
        let script = """
        set -e
        TMP_FILE="$(mktemp /tmp/linkpulse_sudoers.XXXXXX)"
        trap 'rm -f "$TMP_FILE"' EXIT
        cat << 'EOF' > "$TMP_FILE"
        \(ruleLine)
        EOF
        /usr/sbin/visudo -cf "$TMP_FILE"
        /usr/bin/install -m 0440 -o root -g wheel "$TMP_FILE" '\(Self.sudoersPath)'
        """

        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")

        let osa = await ShellRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", "do shell script \"\(escaped)\" with administrator privileges"],
            timeout: 60.0
        )

        if osa.exitCode != 0 {
            return false
        }
        return refreshAuthorization()
    }

    public func removeSudoersRule() async -> Bool {
        let cmd = "rm -f '\(Self.sudoersPath)'"
        let osa = await ShellRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", "do shell script \"\(cmd)\" with administrator privileges"],
            timeout: 60.0
        )
        _ = refreshAuthorization()
        return osa.exitCode == 0
    }

    public func snapshotOriginalOrderIfNeeded(_ currentOrder: [String]) {
        if settingsStore.loadOriginalServiceOrder() == nil, !currentOrder.isEmpty {
            settingsStore.saveOriginalServiceOrder(currentOrder)
        }
    }

    public func switchTo(
        channel: NetworkChannel,
        allChannels: [NetworkChannel],
        allEnabledServiceNames: [String]
    ) async -> SwitchOutcome {
        guard isAuthorized() else {
            return .needsAuthorization
        }

        snapshotOriginalOrderIfNeeded(allEnabledServiceNames)

        if let targetService = channel.serviceName {
            var newOrder = [targetService]
            for svc in allEnabledServiceNames where svc != targetService {
                newOrder.append(svc)
            }
            let res = await ShellRunner.run(
                executable: "/usr/bin/sudo",
                arguments: ["-n", "/usr/sbin/networksetup", "-ordernetworkservices"] + newOrder,
                timeout: 6.0
            )
            if res.exitCode == 0 {
                if settingsStore.loadDidOverrideDefaultRoute() {
                    if let gw = channel.gateway {
                        _ = await ShellRunner.run(
                            executable: "/usr/bin/sudo",
                            arguments: ["-n", "/sbin/route", "-n", "change", "default", gw],
                            timeout: 3.0
                        )
                    }
                    settingsStore.saveDidOverrideDefaultRoute(false)
                }
                return .success
            }
            if Self.isSudoAuthFailure(res.stderr) {
                invalidateAuthorizationCache()
                return .needsAuthorization
            }
            return .failed(res.stderr.isEmpty ? "networksetup exit \(res.exitCode)" : res.stderr)
        }

        // Unmanaged user-space interface (e.g., TetherKit / androidtether feth*)
        guard let targetGateway = channel.gateway else {
            return .failed("No gateway for \(channel.interfaceName)")
        }

        if settingsStore.loadOriginalDefaultGateway() == nil {
            let fallbackGateway = allChannels
                .first(where: { $0.isActive && $0.serviceName != nil && $0.gateway != nil })?.gateway
                ?? allChannels.first(where: { $0.serviceName != nil && $0.gateway != nil })?.gateway
            if let gw = fallbackGateway {
                settingsStore.saveOriginalDefaultGateway(gw)
            }
        }
        settingsStore.saveDidOverrideDefaultRoute(true)

        // Ensure other interfaces keep scoped default routes so parallel probing continues uninterrupted
        for other in allChannels where other.interfaceName != channel.interfaceName {
            if let gw = other.gateway {
                _ = await ShellRunner.run(
                    executable: "/usr/bin/sudo",
                    arguments: ["-n", "/sbin/route", "-n", "add", "default", gw, "-ifscope", other.interfaceName],
                    timeout: 3.0
                )
            }
        }

        let changeRes = await ShellRunner.run(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "/sbin/route", "-n", "change", "default", targetGateway],
            timeout: 3.0
        )
        if changeRes.exitCode == 0 {
            return .success
        }
        if Self.isSudoAuthFailure(changeRes.stderr) {
            invalidateAuthorizationCache()
            return .needsAuthorization
        }

        _ = await ShellRunner.run(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "/sbin/route", "-n", "delete", "default"],
            timeout: 3.0
        )
        let addRes = await ShellRunner.run(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "/sbin/route", "-n", "add", "default", targetGateway],
            timeout: 3.0
        )
        if addRes.exitCode == 0 {
            return .success
        }
        if Self.isSudoAuthFailure(addRes.stderr) {
            invalidateAuthorizationCache()
            return .needsAuthorization
        }
        return .failed(addRes.stderr)
    }

    private static func isSudoAuthFailure(_ stderr: String) -> Bool {
        let lower = stderr.lowercased()
        return lower.contains("password is required") || lower.contains("not allowed")
    }

    public func restoreOriginalOrderSync() {
        let original = settingsStore.loadOriginalServiceOrder()
        let didOverrideRoute = settingsStore.loadDidOverrideDefaultRoute()
        guard (original != nil && !original!.isEmpty) || didOverrideRoute else {
            return
        }
        guard isAuthorized() else { return }

        let listRes = ShellRunner.runSync(
            executable: "/usr/sbin/networksetup",
            arguments: ["-listnetworkserviceorder"],
            timeout: 3.0
        )
        let parsedServices = NetworkDiscovery.parseNetworkServiceOrder(listRes.stdout)
            .filter { $0.isEnabled }
        let currentEnabled = Set(parsedServices.map { $0.name })

        var restored: [String] = []
        if let original = original, !original.isEmpty {
            restored = original.filter { currentEnabled.contains($0) }
            for svc in currentEnabled where !restored.contains(svc) {
                restored.append(svc)
            }
            if !restored.isEmpty {
                _ = ShellRunner.runSync(
                    executable: "/usr/bin/sudo",
                    arguments: ["-n", "/usr/sbin/networksetup", "-ordernetworkservices"] + restored,
                    timeout: 5.0
                )
            }
        }

        if didOverrideRoute {
            let netstatRes = ShellRunner.runSync(
                executable: "/usr/sbin/netstat",
                arguments: ["-rn", "-f", "inet"],
                timeout: 3.0
            )
            let routing = NetworkDiscovery.parseRoutingGateways(netstatRes.stdout)
            let deviceByServiceName = Dictionary(
                parsedServices.map { ($0.name, $0.device) },
                uniquingKeysWith: { first, _ in first }
            )
            let restoredGateway: String? = restored.lazy
                .compactMap { deviceByServiceName[$0] }
                .compactMap { routing.gatewaysByInterface[$0] }
                .first ?? settingsStore.loadOriginalDefaultGateway()

            if let gw = restoredGateway, !gw.isEmpty {
                _ = ShellRunner.runSync(
                    executable: "/usr/bin/sudo",
                    arguments: ["-n", "/sbin/route", "-n", "change", "default", gw],
                    timeout: 3.0
                )
            }
        }

        settingsStore.saveOriginalServiceOrder(nil)
        settingsStore.saveDidOverrideDefaultRoute(false)
        settingsStore.saveOriginalDefaultGateway(nil)
    }
}
