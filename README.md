<div align="center">

# ⚡ PrettyPing for Windows

**A modern, colorful, real-time ICMP network monitor built natively for PowerShell 7+.**

Inspired by Linux `prettyping` — engineered for Windows Terminal with accurate ICMP error classification, Unicode latency sparklines, concurrent multi-target monitoring, and append-only millisecond error logging.

<p>
  <img src="https://img.shields.io/badge/PowerShell-7.0%2B-5391FE?style=flat-square&logo=powershell&logoColor=white" alt="PowerShell 7+">
  <img src="https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-0078D6?style=flat-square&logo=windows&logoColor=white" alt="Windows 10/11">
  <img src="https://img.shields.io/badge/Admin-Not%20Required-22C55E?style=flat-square" alt="No Admin Required">
  <img src="https://img.shields.io/badge/Dependencies-Zero-0EA5E9?style=flat-square" alt="Zero Dependencies">
  <img src="https://img.shields.io/badge/Tests-Pester%20v5-A855F7?style=flat-square" alt="Pester v5">
  <img src="https://img.shields.io/badge/License-MIT-F59E0B?style=flat-square" alt="MIT License">
</p>

[Features](#-features) •
[Preview](#-preview) •
[Installation](#-installation) •
[Usage](#-usage) •
[Error Classification](#-error-classification) •
[Limitations](#-known-windows-limitations) •
[Testing](#-testing)

</div>

---

## ✨ Features

- **Native PowerShell 7+ & .NET** — Calls Windows `IcmpSendEcho2` / `Icmp6SendEcho2` through `System.Net.NetworkInformation.Ping`. Zero Python, Node.js, WSL, Cygwin, or `ping.exe` text-parsing hacks.
- **No Administrator Privileges** — Uses standard user-space Windows ICMP APIs.
- **True Asynchronous Multi-Target Monitoring** — Single-threaded IOCP event loop lets you monitor dozens of hosts simultaneously. One unreachable host timing out will never block healthy targets.
- **Accurate Network Error Classification** — Separates `Destination Host Unreachable`, `Destination Network Unreachable`, `Request Timed Out`, `TTL Expired in Transit`, `DNS Resolution Failure`, `General Failure`, and more using numeric `IP_STATUS`, `SocketErrorCode`, and Win32 codes.
- **Flicker-Free Terminal UI** — In-place ANSI rendering with 24-bit TrueColor (automatic 16-color fallback), UTF-8 Unicode sparklines, live statistics, and smooth resize handling.
- **Timestamped Append-Only Error Logging** — Records every failure with millisecond precision, sequence number, consecutive failure streak, outage duration, responder router IP (when provided by Windows), and diagnostic details. Immediately flushed so `Ctrl+C` never loses logs.
- **Configurable Thresholds & CLI Flags** — Intuitive PowerShell parameters with short aliases (`-i`, `-w`, `-n`, `-l`, `-q`, `-h`, `-ver`).
- **Deterministic Unit Tests** — Includes Pester v5 test suite using mocked async tasks and network status codes.

---

## 🖥 Preview

```text
 PrettyPing v1.0.0  2026-12-22 20:45:15  Target: 2 targets  Up: 00:01:24  [RUNNING]
 TARGET               STATE       LAST    MIN     AVG      MAX     JIT      SENT  RECV  LOSS% FAIL LAST OK
 192.168.1.1          OK          12ms    10ms    12.4ms   18ms    1.8ms      84    82   2.4%    0 20:45:15
  192.168.1.1     [▁▁▂▁▁▃▁▂▁▁▂▁▁▁▁·!▁▁▁▁▂▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁]
 8.8.8.8              HOST UNREACH FAIL   21ms    24.1ms   41ms    2.9ms      84    81   3.6%    3 20:45:12
  8.8.8.8         [▃▃▄▃▃▆▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃▃!!!]
──────────────────────────────────────────────────────────────────────────────────────────────────────────
 Errors: 8.8.8.8: DESTINATION HOST UNREACHABLE x3 (last 20:45:15.130, outage 3.0s)  [Log: 5 err]
──────────────────────────────────────────────────────────────────────────────────────────────────────────
 [20:45:12.125] 192.168.1.1        seq=82    12ms    TTL=64   OK
 [20:45:12.130] 8.8.8.8            seq=82    23ms    TTL=117  OK
 [20:45:13.126] 192.168.1.1        seq=83    15ms    TTL=64   OK
 [20:45:13.132] 8.8.8.8            seq=83    ---    ---       REQUEST TIMED OUT
 [20:45:14.130] 8.8.8.8            seq=84    ---    ---       DESTINATION HOST UNREACHABLE (from 192.168.1.1)
 [20:45:15.130] 8.8.8.8            seq=85    ---    ---       DESTINATION HOST UNREACHABLE (from 192.168.1.1)
──────────────────────────────────────────────────────────────────────────────────────────────────────────
 Ctrl+C Quit  |  R Reset  |  C Clear  |  <30ms <80ms <150ms >=150ms  │ !=Unreach ·=Timeout ×=Err
```

> **Note:** Example output is illustrative. In a real terminal, latency values, sparklines, and error categories are color-coded with 24-bit ANSI colors (or 16-color fallback).

---

## 🤔 Why Not Just Wrap `ping.exe`?

| Capability | `ping.exe` Wrapper | PrettyPing for Windows |
|---|---|---|
| Locale-independent error detection | ❌ Fragile text regex | ✅ Numeric `IP_STATUS` / `SocketError` codes |
| Concurrent multi-target monitoring | ❌ Serial or heavy jobs | ✅ Non-blocking async IOCP event loop |
| Separate DNS vs ICMP failure handling | ❌ Mixed/ambiguous | ✅ Dedicated `Dns.GetHostAddressesAsync` |
| Live sparkline & statistics | ❌ Scroll-only text | ✅ In-place sparklines, jitter, loss%, outage timer |
| Append-only ms-precision error log | ❌ Manual redirection | ✅ Auto-flushing, midnight-rotating UTF-8 log |
| Admin privileges required | No | **No** |

---

## 📦 Installation

### Prerequisites
- **Windows 10 / 11** (recommended: [Windows Terminal](https://aka.ms/terminal))
- **PowerShell 7.0+** (`pwsh`)

### Quick Install

Clone the repository and run the installer script:

```powershell
git clone https://github.com/<your-username>/PrettyPing-Windows.git
cd PrettyPing-Windows
pwsh -File .\Install.ps1
```

Reload your PowerShell profile (or open a new terminal):

```powershell
. $PROFILE.CurrentUserAllHosts
```

This installs PrettyPing to `$HOME\.local\share\PrettyPing` and registers both `pping` and the `PrettyPing` alias in your profile so you can run it from anywhere.

### Run Without Installing

```powershell
.\PrettyPing.ps1 8.8.8.8
```

### Uninstall

```powershell
.\Uninstall.ps1
```

---

## 🚀 Usage

### Common Examples

```powershell
# Basic continuous ping
pping 8.8.8.8

# Monitor a hostname with custom interval and timeout
pping google.com -Interval 500 -Timeout 1500

# Monitor multiple targets concurrently with error logging
pping 192.168.1.1,8.8.8.8,1.1.1.1 -Log

# Send exactly 100 probes per target
pping 8.8.8.8 -Count 100

# Save error logs to a custom directory or file path
pping 8.8.8.8 -Continuous -LogPath C:\NetLogs

# Custom latency color thresholds (ms): <20 Green, <60 Cyan, <120 Yellow, >=120 Red
pping 1.1.1.1 -Thresholds 20,60,120

# Disable ANSI colors or use ASCII sparklines
pping 8.8.8.8 -NoColor
pping 8.8.8.8 -AsciiOnly

# Force IPv4 or IPv6
pping google.com -IPv4 -Count 10

# Test TTL Expired in Transit
pping 8.8.8.8 -Ttl 1 -Count 5

# Quiet mode (summary + log only)
pping 1.1.1.1 -Quiet -Count 20 -Log

# Pipeline input
'192.168.1.1', '8.8.8.8', '1.1.1.1' | pping -Count 10
```

### CLI Options

| Parameter | Alias | Default | Description |
|---|---|---|---|
| `-Target <string[]>` | *(pos 0)* | — | One or more hostnames/IPs (supports comma-separated lists & pipeline) |
| `-Interval <ms>` | `-i` | `1000` | Probe interval per target in ms (`100`–`60000`) |
| `-Timeout <ms>` | `-w` | `2000` | Per-probe ICMP timeout in ms (`100`–`30000`) |
| `-Count <int>` | `-n` | `0` | Probes per target (`0` = continuous) |
| `-Continuous` | — | `false` | Force continuous monitoring (overrides `-Count`) |
| `-Log` | — | `false` | Enable append-only log at `logs/network-errors-YYYY-MM-DD.log` |
| `-LogPath <path>` | `-l` | `""` | Custom log directory or file path (implicitly enables logging) |
| `-NoColor` | — | `false` | Disable ANSI colors (also respects `NO_COLOR` env var & redirected stdout) |
| `-Quiet` | `-q` | `false` | Suppress live per-ping output (show final summary only) |
| `-Thresholds <a,b,c>` | — | `30,80,150` | Three strictly ascending ms latency thresholds |
| `-PacketSize <bytes>` | — | `32` | ICMP payload size in bytes (`0`–`65500`) |
| `-Ttl <int>` | — | `128` | IP Time-To-Live / hop limit (`1`–`255`) |
| `-DontFragment` | — | `false` | Set IP Don't Fragment flag (useful for path MTU diagnostics) |
| `-AsciiOnly` | — | `false` | Use ASCII symbols instead of Unicode block sparklines |
| `-IPv4` / `-IPv6` | — | `false` | Force IPv4 or IPv6 address family |
| `-Help` | `-h` | — | Show help message and exit |
| `-Version` | `-ver` | — | Show version information and exit |

### Interactive Controls

| Key | Action |
|---|---|
| `Ctrl+C` | Stop cleanly, flush error logs, dispose clients, print final summary |
| `R` | Reset live statistics (does not modify the log file) |
| `C` | Clear the live output window |
| `Q` | Quit cleanly (same as `Ctrl+C`) |

---

## 🎨 Color Scheme & Sparkline Legend

| Color | Meaning |
|---|---|
| 🟢 **Green** | Excellent latency (`< Thresholds[0]`, default `< 30ms`) |
| 🔵 **Cyan** | Normal latency (`< Thresholds[1]`, default `< 80ms`) |
| 🟡 **Yellow** | Elevated latency (`< Thresholds[2]`, default `< 150ms`) |
| 🔴 **Red** | High latency (`>= Thresholds[2]`), DNS failures, TTL expired, and general/network errors |
| 🟣 **Magenta** | Destination Unreachable errors (Host, Network, Protocol, Port, Prohibited, Scope) |
| ⚪ **Gray** | Request timeouts and informational text |
| ⬜ **White** | General interface text |

**Sparkline symbols:** `▁ ▂ ▃ ▄ ▅ ▆ ▇ █` (latency height) · `·` (timeout) · `!` (destination unreachable) · `×` (other error)  
With `-AsciiOnly`: `. _ - = + * # ^` (latency) · `t` (timeout) · `!` (unreachable) · `x` (other error)

---

## 🔍 Error Classification

PrettyPing strictly separates **ICMP reply classification** from **socket/DNS exception classification** (preventing the Windows collision where codes `11002`/`11003` mean `WSATRY_AGAIN`/`WSANO_RECOVERY` in `SocketException`, but `DestinationNetworkUnreachable`/`DestinationHostUnreachable` in `IP_STATUS`).

| Classified Error | Source / Code |
|---|---|
| `OK` | `IPStatus.Success` (`0`) |
| `REQUEST TIMED OUT` | `IPStatus.TimedOut` (`11010`), `WSAETIMEDOUT` (`10060`) |
| `DESTINATION HOST UNREACHABLE` | `IPStatus.DestinationHostUnreachable` (`11003`), `WSAEHOSTUNREACH` (`10065`), Win32 `1232` |
| `DESTINATION NETWORK UNREACHABLE` | `IPStatus.DestinationNetworkUnreachable` (`11002`), `WSAENETUNREACH` (`10051`), Win32 `1231` |
| `DESTINATION PROTOCOL UNREACHABLE` | `IP_STATUS` `11004` on IPv4 |
| `DESTINATION ADMINISTRATIVELY PROHIBITED` | `IP_STATUS` `11004` on IPv6 *(shared integer value in .NET)* |
| `DESTINATION PORT UNREACHABLE` | `IPStatus.DestinationPortUnreachable` (`11005`), Win32 `1234` |
| `DESTINATION SCOPE MISMATCH` | `IPStatus.DestinationScopeMismatch` (`11045`) |
| `DESTINATION UNREACHABLE` | `IPStatus.DestinationUnreachable` (`11040`) |
| `BAD ROUTE` / `BAD DESTINATION` | `IPStatus.BadRoute` (`11012`), `IPStatus.BadDestination` (`11018`) |
| `TTL EXPIRED IN TRANSIT` | `IPStatus.TtlExpired` (`11013`) |
| `TTL REASSEMBLY TIME EXCEEDED` | `IPStatus.TtlReassemblyTimeExceeded` (`11014`) |
| `PACKET TOO BIG (FRAGMENTATION NEEDED)` | `IPStatus.PacketTooBig` (`11009`) |
| `DNS RESOLUTION FAILURE` | `Dns.GetHostAddressesAsync` (`HostNotFound` `11001`, `TryAgain` `11002`, `NoRecovery` `11003`, `NoData` `11004`) |
| `GENERAL FAILURE` | `IP_GENERAL_FAILURE` (`11050`), unmapped fatal errors |
| `NETWORK DOWN` | `WSAENETDOWN` (`10050`) |
| `ACCESS DENIED (FIREWALL/POLICY)` | `WSAEACCES` (`10013`), Win32 `5` |
| Other ICMP Errors | `ParameterProblem`, `SourceQuench`, `HardwareError`, `NoResources`, `BadHeader`, `IcmpError`, etc. |

When a hostname experiences repeated consecutive failures (3+), PrettyPing automatically re-resolves DNS to recover from dynamic IP / CDN changes.

---

## ⚠️ Known Windows Limitations

Accurate diagnostics mean being transparent about what the OS API exposes:

1. **Local ARP Failures**: On some Windows builds and NIC drivers, pinging a non-existent host on the *same local subnet* returns `11010` (`REQUEST TIMED OUT`) rather than `11003` (`DESTINATION HOST UNREACHABLE`).
2. **No Raw ICMP Type/Code Bytes Without Elevation**: Because `IcmpSendEcho2` returns mapped `IP_STATUS` integers instead of raw ICMP packet headers, certain subcodes (such as ICMPv4 Type 3 Code 13 — *Communication Administratively Prohibited*) are normalized by Windows to `11003` or `11050`.
3. **Router Responder Address**: When Windows populates `PingReply.Address` with the reporting router's IP, PrettyPing displays `(from <router-ip>)`. On some failure paths Windows zeroes this field (`0.0.0.0` / `::`), in which case it is omitted.
4. **Sub-Second Timeouts**: Windows `IcmpSendEcho2` may occasionally complete slightly past very short timeouts (e.g., `< 500ms`).

---

## 📝 Error Log Format

When `-Log` or `-LogPath` is enabled, PrettyPing creates a UTF-8 (no BOM) **append-only** log file that preserves all previous monitoring sessions, flushes every event immediately, and seamlessly rotates at midnight when using default date-named logs (`network-errors-YYYY-MM-DD.log`):

```text
================================================================================
SESSION START  [2026-12-22 20:45:10.012]  ID=a1b2c3d4  PrettyPing v1.0.0
Targets: 192.168.1.99, 8.8.8.8 | Interval: 1000ms | Timeout: 2000ms | Count: Continuous
--------------------------------------------------------------------------------
[2026-12-22 20:45:14.128] DESTINATION HOST UNREACHABLE | Target=192.168.1.99 | Seq=4 | ConsecFail=1 | Source=ICMP | Code=11003 | Session=a1b2c3d4 | Detail=IPStatus=DestinationHostUnreachable(11003); Responder=192.168.1.1; ICMP Dest Unreachable (Host)
[2026-12-22 20:45:15.132] REQUEST TIMED OUT | Target=192.168.1.99 | Seq=5 | ConsecFail=2 | Outage=1.004s | Source=ICMP | Code=11010 | Session=a1b2c3d4 | Detail=IPStatus=TimedOut(11010); No ICMP echo reply before timeout (note: local ARP failure on Windows may also surface as 11010)
--------------------------------------------------------------------------------
SESSION END    [2026-12-22 20:45:20.415]  ID=a1b2c3d4  Duration=00:00:10  Reason=Interrupted (Ctrl+C)  ErrorsLogged=2
  SUMMARY 192.168.1.99: Sent=5 Recv=3 Failed=2 Loss=40% Min=1ms Avg=2ms Max=3ms Jitter=1ms LongestOutage=1.004s
    ERROR DESTINATION HOST UNREACHABLE: Count=1 First=2026-12-22 20:45:14.128 Last=2026-12-22 20:45:14.128
    ERROR REQUEST TIMED OUT: Count=1 First=2026-12-22 20:45:15.132 Last=2026-12-22 20:45:15.132
================================================================================
```

---

## 🏗 Architecture

```text
PrettyPing/
├── PrettyPing.ps1              # Main CLI entry point, parameter binding & event loop
├── src/
│   ├── Configuration.ps1       # Defaults, validation, target normalization, ANSI/TrueColor palette
│   ├── ErrorClassifier.ps1     # IP_STATUS / SocketError / Win32 / DNS classification
│   ├── PingEngine.ps1          # Non-blocking async DNS & System.Net.NetworkInformation.Ping engine
│   ├── Statistics.ps1          # Min/Max/Avg, jitter (mean |ΔRTT|), streak & outage tracking
│   ├── Logger.ps1              # Append-only, auto-flushing, midnight-safe error logger
│   └── Renderer.ps1            # Flicker-free TUI, Unicode sparklines, resize handling & summary
├── tests/
│   └── PrettyPing.Tests.ps1    # Pester v5 unit & integration tests (mocked async providers)
├── Install.ps1                 # User-scope installer + PowerShell profile integration
├── Uninstall.ps1               # Clean uninstaller
└── README.md
```

**Jitter formula:** Mean absolute difference between consecutive successful round-trip times: `avg(|RTTᵢ - RTTᵢ₋₁|)`.

---

## 🧪 Testing

### Automated Tests (Pester v5)

```powershell
Install-Module Pester -MinimumVersion 5.0.0 -Scope CurrentUser
Invoke-Pester .\tests\PrettyPing.Tests.ps1 -Output Detailed
```

Covered scenarios: target normalization, color thresholds, `-NoColor`, ICMP `Success` / `TimedOut` / `HostUnreachable` / `NetworkUnreachable` / `TtlExpired` / `GeneralFailure`, IPv4 vs IPv6 `11004` disambiguation, DNS vs ICMP `11002`/`11003` separation, Win32 `1231`/`1232`, `0ms` latency handling, jitter & outage tracking, concurrent non-blocking execution, append-only logging, and ANSI width calculation.

### Manual Windows Verification Checklist

- [ ] **Colors & Sparkline:** `pping 127.0.0.1,8.8.8.8 -Thresholds 10,40,100`
- [ ] **TTL Expired in Transit:** `pping 8.8.8.8 -Ttl 1 -Count 5`
- [ ] **DNS Failure:** `pping does-not-exist.invalid -Count 3 -Log`
- [ ] **Host Unreachable:** Ping an unused address routed via a gateway returning ICMP Type 3 Code 1
- [ ] **Network Unreachable:** Ping a subnet with no route (or temporarily disconnect interface on a test VM)
- [ ] **Non-Blocking Concurrency:** `pping 192.0.2.1,1.1.1.1 -Timeout 3000 -Interval 1000` (verify `1.1.1.1` updates smoothly every second while `192.0.2.1` times out)
- [ ] **Ctrl+C & Append-Only Logs:** Run twice with `-Log`, interrupt with `Ctrl+C`, verify both sessions remain in `logs\network-errors-<date>.log`
- [ ] **Resize Reflow:** Resize Windows Terminal while running and confirm clean layout redraw

---

## 🤝 Contributing

Contributions, bug reports, and Windows networking edge-case reports are welcome! Please open an issue or submit a pull request with corresponding Pester tests in `tests/PrettyPing.Tests.ps1`.

## 📄 License

Distributed under the **MIT License**. See `LICENSE` for more information.