<p align="center">
  <img src="docs/screenshots/app-icon.png" width="96" height="96" alt="LinkPulse Icon" />
</p>

<h1 align="center">LinkPulse</h1>

<p align="center">
  <strong>Zero-drop multi-link internet failover &amp; live telemetry for macOS Menu Bar.</strong><br/>
  Built for blackouts, overloaded cell towers, and unstable ISPs — keeps your calls and work online by monitoring Wi-Fi, iPhone USB, and Android USB in parallel.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-12.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="macOS 12.0+" />
  <img src="https://img.shields.io/badge/Architecture-Universal%20(Intel%20%2B%20Apple%20Silicon)-34C759?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Swift-5.7%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
  <img src="https://img.shields.io/badge/Languages-English%20%7C%20%D0%A3%D0%BA%D1%80%D0%B0%D1%97%D0%BD%D1%81%D1%8C%D0%BA%D0%B0-5856D6?style=flat-square" alt="EN | UK" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-lightgrey?style=flat-square" alt="MIT License" /></a>
</p>

---

## Screenshots

<table>
  <tr>
    <td align="center"><strong>Dashboard</strong></td>
    <td align="center"><strong>Settings (EN / UK)</strong></td>
    <td align="center"><strong>USB Setup Guide &amp; FAQ</strong></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/dashboard.png" alt="LinkPulse Dashboard" /></td>
    <td><img src="docs/screenshots/settings.png" alt="LinkPulse Settings" /></td>
    <td><img src="docs/screenshots/guide.png" alt="LinkPulse Setup Guide" /></td>
  </tr>
</table>

---

## Why LinkPulse?

A single Wi-Fi chip on a MacBook cannot test another Wi-Fi network without disconnecting you for 10–15 seconds. However, when you plug in a smartphone over USB alongside Wi-Fi (or two smartphones simultaneously), macOS creates **independent network interfaces** (`en0`, `en5`, `feth0`).

**LinkPulse** binds lightweight probes directly to each interface (`ping -b <iface>` and `curl --interface <iface>` via DNS-over-HTTPS) so it measures real latency, packet loss, and download throughput **in parallel without ever dropping your active connection** — even if your router's ISP or DNS is completely dead.

When your active link degrades or drops, LinkPulse switches macOS system-wide routing (`networksetup -ordernetworkservices` / `route`) in under a second so **all apps** — browsers, Zoom/Meet, Telegram, terminals, and IDEs — stay online. When power returns and your Home Wi-Fi recovers, it fails back automatically and restores your original network order cleanly on quit.

---

## Key Features

- **Zero-Disconnect Parallel Probing:** Tests every active IPv4 interface simultaneously without interrupting your active calls or downloads.
- **0–100 Comfort Score:** Combines logarithmic download speed (`45 + 38 × log10(Mbps)`) with penalties for packet loss (`−2.5` per `%`), high ping (`> 60 ms`), jitter (`> 20 ms`), and HTTPS timeouts.
- **Continuous Health Gradient & Animated Radar:** Smooth RGB color interpolation from red (`0`) through amber (`60`) to emerald-cyan (`100`), with an animated radar ring in the Menu Bar and channel cards while probing.
- **Interactive Telemetry Chart:** Switch between **Score** (0–100 default), **Ping** (ms), and **Speed** (Mbps) with dashed gridlines, Y-axis scale, average line, multi-color curve, and a live hover crosshair.
- **Adaptive Backup Polling:** Automatically polls backup links **4× less often** while the primary channel is healthy (`≥ 70` score, `< 5%` loss) to save battery and mobile data, ramping back up immediately if quality dips.
- **Anti-Flap & 3 Modes:**
  - **Auto (`↻`):** Emergency failover (~10s, 15s anti-ping-pong cooldown) + smooth upgrade (4 consistent cycles + 45s cooldown).
  - **Lock (`🔒`):** Freezes the current link during important calls while continuing background monitoring.
  - **Pause (`⏸`):** Monitoring and manual 1-click switching only.
- **Home Wi-Fi Priority Failback (`🏠`):** Automatically switches back to your starred Home Wi-Fi and sends a macOS notification as soon as stable internet returns.
- **Clean Restore on Quit:** Snapshots your original macOS service order and restores it synchronously when clicking **Quit & Restore Wi-Fi**.
- **Bilingual UI:** Instant live switching between **English** (default) and **Українська** in Settings.
- **Flexible Settings & 1-Click Presets:** Choose **Eco**, **Balanced**, or **Max**, or customize speedtest interval, payload size (`256 KB – 2 MB`), ping interval (`3s – 15s`), packet count, target host, loss threshold, and cooldown.

---

## Installation

### Option 1: Download Prebuilt App (Intel & Apple Silicon)
1. Download `LinkPulse-Universal.zip` from the [Releases](../../releases) page.
2. Unzip and move `LinkPulse.app` into `/Applications`.
3. Launch `LinkPulse.app` (if macOS Gatekeeper asks on an ad-hoc signed app, right-click → **Open**, or run `xattr -cr /Applications/LinkPulse.app`).

### Option 2: Build from Source
Requires Xcode Command Line Tools (or Xcode) on macOS:

```bash
git clone https://github.com/KaKyHaC/linkpulse.git
cd linkpulse
./scripts/build.sh --install
```

This compiles a **Universal Binary (`x86_64` + `arm64`, macOS 12.0+)**, generates the app icon, signs the bundle ad-hoc, packages `build/LinkPulse-Universal.zip`, and installs `/Applications/LinkPulse.app`.

---

## Connecting Smartphones over USB (Intel & Apple Silicon)

### 1. iPhone over USB (Works Natively)
1. Connect your iPhone via USB cable and tap **Trust** on the iPhone screen.
2. Turn **off** Wi-Fi on the iPhone so it shares cellular data rather than a dead router.
3. On iPhone: **Settings → Personal Hotspot → Allow Others to Join** (choose **USB Only** if prompted).
4. **Important macOS setting:** Open **System Settings → Network → iPhone USB** and uncheck **"Disable unless needed"** — otherwise macOS keeps `iPhone USB` inactive while Wi-Fi is connected.

### 2. Android over USB (via BetterTether)
Modern macOS versions no longer include native RNDIS kernel drivers for most Android phones. You can enable Android USB tethering on both **Intel** and **Apple Silicon** Macs **without disabling SIP** using the open-source user-space bridge [BetterTether](https://github.com/s4wbvnny/BetterTether):

```bash
./scripts/setup-android-usb.sh
```

Then enable **USB tethering** on your Android phone and start the bridge:
```bash
sudo nohup bettertether >/tmp/bettertether.log 2>&1 &
```
LinkPulse will automatically discover the new interface (`feth0`) and monitor it in parallel.

> **Note:** Starting with macOS 12 Monterey, Apple removed Bluetooth PAN tethering, so USB and Wi-Fi are the recommended backup transports.

---

## Security & Permissions

To switch macOS network priority silently without prompting for your password on every failover, LinkPulse offers a one-time **Allow** button that installs a tightly scoped `/etc/sudoers.d/linkpulse` rule (validated with `visudo -cf` before installation):

```text
<username> ALL=(root) NOPASSWD: /usr/sbin/networksetup -ordernetworkservices *, /sbin/route -n change default *, /sbin/route -n add default *, /sbin/route -n delete default *
```

You can remove this rule in 1 click anytime from **Settings → Remove system rule**.

> **Trade-off note:** Because LinkPulse is distributed as an ad-hoc signed app (without an Apple Developer ID / `SMAppService` privileged XPC helper), this `sudoers` rule allows your local user account to run `networksetup -ordernetworkservices` and `route -n ... default` without a password prompt. On a single-user Mac this is a practical trade-off; on shared machines, remove the rule when not needed.

---

## Running Tests

```bash
./scripts/test.sh
```

---

## License

Released under the [MIT License](LICENSE).
