import Foundation

public enum SwitchOutcome {
    case success
    case needsAuthorization
    case failed(String)
}

public final class RouteSwitcher {
    public static let sudoersPath = "/etc/sudoers.d/linkpulse"
    private let settingsStore: SettingsStore

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public func isAuthorized() -> Bool {
        let res = ShellRunner.runSync(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "-l", "/usr/sbin/networksetup"],
            timeout: 2.0
        )
        return res.exitCode == 0
    }

    public func installSudoersRule() async -> Bool {
        let username = NSUserName()
        let ruleLine = "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -ordernetworkservices *, /sbin/route -n change default *, /sbin/route -n add default *, /sbin/route -n delete default *"
        let tmpPath = "/tmp/linkpulse_sudoers_\(ProcessInfo.processInfo.processIdentifier)"
        let script = """
        set -e
        cat << 'EOF' > '\(tmpPath)'
        \(ruleLine)
        EOF
        /usr/sbin/visudo -cf '\(tmpPath)'
        mv '\(tmpPath)' '\(Self.sudoersPath)'
        chown root:wheel '\(Self.sudoersPath)'
        chmod 0440 '\(Self.sudoersPath)'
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
            try? FileManager.default.removeItem(atPath: tmpPath)
            return false
        }
        return isAuthorized()
    }

    public func removeSudoersRule() async -> Bool {
        let cmd = "rm -f '\(Self.sudoersPath)'"
        let osa = await ShellRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", "do shell script \"\(cmd)\" with administrator privileges"],
            timeout: 60.0
        )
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
                return .success
            }
            return .failed(res.stderr.isEmpty ? "networksetup exit \(res.exitCode)" : res.stderr)
        }

        // Unmanaged user-space interface (e.g., TetherKit / androidtether feth*)
        guard let targetGateway = channel.gateway else {
            return .failed("No gateway for \(channel.interfaceName)")
        }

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
        return addRes.exitCode == 0 ? .success : .failed(addRes.stderr)
    }

    public func restoreOriginalOrderSync() {
        guard let original = settingsStore.loadOriginalServiceOrder(), !original.isEmpty else {
            return
        }
        guard isAuthorized() else { return }

        let listRes = ShellRunner.runSync(
            executable: "/usr/sbin/networksetup",
            arguments: ["-listnetworkserviceorder"],
            timeout: 3.0
        )
        let currentEnabled = Set(
            NetworkDiscovery.parseNetworkServiceOrder(listRes.stdout)
                .filter { $0.isEnabled }
                .map { $0.name }
        )

        var restored = original.filter { currentEnabled.contains($0) }
        for svc in currentEnabled where !restored.contains(svc) {
            restored.append(svc)
        }

        guard !restored.isEmpty else { return }
        _ = ShellRunner.runSync(
            executable: "/usr/bin/sudo",
            arguments: ["-n", "/usr/sbin/networksetup", "-ordernetworkservices"] + restored,
            timeout: 5.0
        )
        settingsStore.saveOriginalServiceOrder(nil)
    }
}
