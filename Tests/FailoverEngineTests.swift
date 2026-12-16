import Foundation

@main
struct TestRunner {
    static func main() {
        runAllTests()
    }
}

var failures = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() {
        failures += 1
        fputs("FAIL [line \(line)]: \(message)\n", stderr)
    } else {
        print("PASS: \(message)")
    }
}

func makeChannel(
    iface: String,
    service: String?,
    kind: ChannelKind,
    isActive: Bool,
    isHome: Bool = false,
    status: ChannelStatus = .healthy,
    score: Int = 80,
    ping: Double? = 35,
    loss: Double = 0,
    httpOK: Bool = true,
    speed: Double? = 10.0,
    gateway: String? = "10.0.0.1"
) -> NetworkChannel {
    NetworkChannel(
        interfaceName: iface,
        serviceName: service,
        ipAddress: "10.0.0.2",
        gateway: gateway,
        ssid: kind == .wifi ? "TP-Link_AFAC" : nil,
        kind: kind,
        customName: nil,
        isActive: isActive,
        isHomeWiFi: isHome,
        status: status,
        score: score,
        avgPingMs: ping,
        jitterMs: 5,
        packetLossPct: loss,
        httpOK: httpOK,
        ttfbMs: 120,
        speedMbps: speed,
        lastSpeedTestAt: Date(),
        lastProbeAt: Date(),
        history: []
    )
}

func runAllTests() {

// 1. Test parseNetworkServiceOrder
let serviceOutput = """
An asterisk (*) denotes that a network service is disabled.
(1) iPhone USB
(Hardware Port: iPhone USB, Device: en5)

(2) Wi-Fi
(Hardware Port: Wi-Fi, Device: en0)

(*) Bluetooth PAN
(Hardware Port: Bluetooth PAN, Device: en3)

(3) Thunderbolt Bridge
(Hardware Port: Thunderbolt Bridge, Device: bridge0)
"""
let parsedServices = NetworkDiscovery.parseNetworkServiceOrder(serviceOutput)
expect(parsedServices.count == 4, "parseNetworkServiceOrder parses all 4 entries")
expect(parsedServices[0].name == "iPhone USB" && parsedServices[0].device == "en5" && parsedServices[0].isEnabled, "parses service with spaces (iPhone USB)")
expect(parsedServices[2].name == "Bluetooth PAN" && !parsedServices[2].isEnabled, "marks (*) service as disabled")

// 2. Test parseRoutingGateways
let netstatOutput = """
Routing tables

Internet:
Destination        Gateway            Flags               Netif Expire
default            10.129.136.41      UGScg                 en0
default            172.20.10.1        UGScIg                en5
10.129.136/24      link#11            UCS                   en0
"""
let parsedRoutes = NetworkDiscovery.parseRoutingGateways(netstatOutput)
expect(parsedRoutes.defaultInterface == "en0", "detects unscoped default interface en0")
expect(parsedRoutes.gatewaysByInterface["en5"] == "172.20.10.1", "extracts scoped gateway for en5")

// 3. Test parsePingOutput (healthy, partial loss, 100% loss)
let pingHealthy = """
PING 1.1.1.1 (1.1.1.1): 56 data bytes
--- 1.1.1.1 ping statistics ---
4 packets transmitted, 4 packets received, 0.0% packet loss
round-trip min/avg/max/stddev = 28.551/57.895/241.717/61.756 ms
"""
let p1 = InterfaceProber.parsePingOutput(pingHealthy)
expect(p1.packetLossPct == 0.0 && p1.avgMs == 57.895 && p1.jitterMs == 61.756, "parses healthy ping stats")

let pingLoss = """
4 packets transmitted, 3 packets received, 25.0% packet loss
round-trip min/avg/max/stddev = 30.0/40.0/50.0/8.0 ms
"""
let p2 = InterfaceProber.parsePingOutput(pingLoss)
expect(p2.packetLossPct == 25.0 && p2.received == 3, "parses 25% packet loss")

let pingDead = """
4 packets transmitted, 0 packets received, 100.0% packet loss
"""
let p3 = InterfaceProber.parsePingOutput(pingDead)
expect(p3.packetLossPct == 100.0 && p3.avgMs == nil, "parses 100% packet loss")

// 4. Test computeHealthScore
let goodScore = InterfaceProber.computeHealthScore(avgPingMs: 35, jitterMs: 5, packetLossPct: 0, httpOK: true, speedMbps: 15.0)
let badScore = InterfaceProber.computeHealthScore(avgPingMs: 140, jitterMs: 70, packetLossPct: 20, httpOK: true, speedMbps: 0.25)
let deadScore = InterfaceProber.computeHealthScore(avgPingMs: nil, jitterMs: nil, packetLossPct: 100, httpOK: false, speedMbps: 0)
expect(goodScore > 80, "high speed + low ping gives high score (\(goodScore))")
expect(badScore < 30, "0.25 Mbps + 20% loss gives low score (\(badScore))")
expect(deadScore == 0, "dead link gives score 0")

// 5. Test Emergency Failover (2 consecutive bad cycles)
let wifiDead = makeChannel(iface: "en0", service: "Wi-Fi", kind: .wifi, isActive: true, isHome: true, status: .offline, score: 0, ping: nil, loss: 100, httpOK: false, speed: 0)
let iphoneGood = makeChannel(iface: "en5", service: "iPhone USB", kind: .iphoneUSB, isActive: false, status: .healthy, score: 85, ping: 35, loss: 0, httpOK: true, speed: 12.0)

let em1 = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [wifiDead, iphoneGood],
    activeInterface: "en0",
    emergencyBadStreak: 0,
    betterCandidateStreak: [:],
    homeHealthyStreak: 0,
    lastSwitchAt: nil,
    now: Date(),
    settings: .default
))
expect(em1.targetInterface == nil && em1.nextEmergencyBadStreak == 1, "emergency waits for 2nd bad cycle before switching")

let em2 = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [wifiDead, iphoneGood],
    activeInterface: "en0",
    emergencyBadStreak: em1.nextEmergencyBadStreak,
    betterCandidateStreak: [:],
    homeHealthyStreak: 0,
    lastSwitchAt: nil,
    now: Date(),
    settings: .default
))
expect(em2.targetInterface == "en5", "emergency switches to iPhone USB on 2nd bad cycle")

// 6. Test Lock mode suppresses switching
let lockedOut = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .locked,
    channels: [wifiDead, iphoneGood],
    activeInterface: "en0",
    emergencyBadStreak: 5,
    betterCandidateStreak: [:],
    homeHealthyStreak: 0,
    lastSwitchAt: nil,
    now: Date(),
    settings: .default
))
expect(lockedOut.targetInterface == nil, "locked mode suppresses auto failover")

// 7. Test Smart Upgrade anti-flap cooldown & 4-cycle streak
let s24Slow = makeChannel(iface: "feth0", service: nil, kind: .androidUSB, isActive: true, status: .degraded, score: 40, ping: 90, loss: 5, httpOK: true, speed: 0.8)
let now = Date()
let cooldownBlocked = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [s24Slow, iphoneGood],
    activeInterface: "feth0",
    emergencyBadStreak: 0,
    betterCandidateStreak: ["en5": 3],
    homeHealthyStreak: 0,
    lastSwitchAt: now.addingTimeInterval(-15),
    now: now,
    settings: .default
))
expect(cooldownBlocked.targetInterface == nil, "anti-flap cooldown blocks switch within 45s")

let upgradeAllowed = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [s24Slow, iphoneGood],
    activeInterface: "feth0",
    emergencyBadStreak: 0,
    betterCandidateStreak: ["en5": 3],
    homeHealthyStreak: 0,
    lastSwitchAt: now.addingTimeInterval(-60),
    now: now,
    settings: .default
))
expect(upgradeAllowed.targetInterface == "en5", "smart upgrade triggers on 4th better cycle after cooldown")

// 8. Test Home Wi-Fi Priority Failback (3 stable cycles)
let wifiRecovered = makeChannel(iface: "en0", service: "Wi-Fi", kind: .wifi, isActive: false, isHome: true, status: .healthy, score: 90, ping: 20, loss: 0, httpOK: true, speed: 35.0)
let iphoneActive = makeChannel(iface: "en5", service: "iPhone USB", kind: .iphoneUSB, isActive: true, status: .healthy, score: 85, ping: 35, loss: 0, httpOK: true, speed: 12.0)

let fb = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [wifiRecovered, iphoneActive],
    activeInterface: "en5",
    emergencyBadStreak: 0,
    betterCandidateStreak: [:],
    homeHealthyStreak: 2,
    lastSwitchAt: now.addingTimeInterval(-10),
    now: now,
    settings: .default
))
expect(fb.targetInterface == "en0" && fb.isHomeFailback, "home Wi-Fi failback triggers on 3rd healthy cycle")

// 9. Test Emergency anti-ping-pong cooldown (15s) & refusing equally broken backup
let emCooldownBlocked = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [wifiDead, iphoneGood],
    activeInterface: "en0",
    emergencyBadStreak: 1,
    betterCandidateStreak: [:],
    homeHealthyStreak: 0,
    lastSwitchAt: now.addingTimeInterval(-8),
    now: now,
    settings: .default
))
expect(emCooldownBlocked.targetInterface == nil, "emergency cooldown blocks switch within 15s")

let iphoneAlsoBad = makeChannel(iface: "en5", service: "iPhone USB", kind: .iphoneUSB, isActive: false, status: .degraded, score: 10, ping: 900, loss: 50, httpOK: false, speed: nil)
let wifiDegraded = makeChannel(iface: "en0", service: "Wi-Fi", kind: .wifi, isActive: true, isHome: true, status: .degraded, score: 15, ping: 100, loss: 30, httpOK: false, speed: 0.2)
let noEqualBadSwitch = FailoverEngine.evaluateFailoverDecision(FailoverDecisionInput(
    mode: .auto,
    channels: [wifiDegraded, iphoneAlsoBad],
    activeInterface: "en0",
    emergencyBadStreak: 1,
    betterCandidateStreak: [:],
    homeHealthyStreak: 0,
    lastSwitchAt: now.addingTimeInterval(-30),
    now: now,
    settings: .default
))
expect(noEqualBadSwitch.targetInterface == nil, "refuses to emergency-switch to equally broken backup")

// 10. Test non-zero degraded score on 0%-loss ping when HTTP transiently times out
let transientHttpTimeoutScore = InterfaceProber.computeHealthScore(avgPingMs: 45, jitterMs: 10, packetLossPct: 0, httpOK: false, speedMbps: nil)
expect(transientHttpTimeoutScore >= 10, "0%-loss ping with transient HTTP timeout stays non-zero (\(transientHttpTimeoutScore))")

// 11. Test depersonalized default settings
expect(AppSettings.default.homeWiFiSSID == "", "default homeWiFiSSID is depersonalized (empty)")

if failures > 0 {
    fputs("Total failures: \(failures)\n", stderr)
    exit(1)
}
print("ALL TESTS PASSED!")
}
