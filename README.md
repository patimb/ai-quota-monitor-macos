# AI Quota Monitor for macOS

A native macOS app (Swift, AppKit + SwiftUI) that shows the remaining usage quotas of your AI coding agents in two places:

- **Floating LED bar**: a draggable, pinnable strip on your desktop.
- **Touch Bar**: one card per agent on MacBook Pro models with a Touch Bar.

Supported agents: **Claude Code**, **Codex**, **Antigravity**, and **Grok** (simulated, see below).

![Floating bar](docs/captures/floating-bar.png)

## Features

- 5-hour session and weekly quotas, with reset countdowns.
- Active (working) agent highlighted with a 1 px luminous outline and a soft halo.
- Alert levels on remaining quota, for both session and weekly windows:
  - **0–10 %**: red
  - **>10–20 %**: orange
  - **>20 %**: the agent's normal color

  The card shows the most critical of the two levels. A value that is unavailable is never treated as 0 %.
- Badges: `LIVE` (real quota), `SIM` (simulated), `OFF` / `ERR` (unavailable).
- Detected model and reasoning level for each agent, read from local session files.

![Alert levels and active card](docs/captures/alert-levels-and-active-card.png)

*Preview rendered with forced values to show every alert state.*

## How quotas are read

Quotas come only from the official CLIs and local sessions you are already signed in to. The app makes **no direct API calls**, needs **no extra API key**, and uses **no inference tokens**.

| Agent | Source |
|---|---|
| Claude Code | Local `claude` CLI, `/usage` screen (read in a pseudo-terminal) |
| Codex | Local `codex` CLI (`app-server`, existing ChatGPT login) |
| Antigravity | Local `agy` CLI |
| Grok | **Simulated only.** No account, no network. Always shown with the `SIM` badge. |

If a CLI is missing or you are not signed in, the agent shows `OFF` or `ERR` instead of a made-up value.

## Requirements

- macOS 13 Ventura or later.
- The CLIs of the agents you want to monitor, installed and signed in: `claude`, `codex`, `agy`.
- A Touch Bar is optional. The floating bar works on any Mac.

## Installation

1. Download `AI-Quota-Monitor-macOS.zip` from the [latest release](../../releases/latest).
2. Unzip it and move **AI Quota Monitor.app** to `/Applications`.
3. The app is not notarized. The first time, **right-click the app → Open → Open**.
   If macOS still blocks it, run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/AI Quota Monitor.app"
   ```

## Build from source

```bash
git clone https://github.com/patimb/ai-quota-monitor-macos.git
cd AI-Quota-Monitor
xcodebuild -project AIQuotaMonitor.xcodeproj -scheme AIQuotaMonitor -configuration Release -derivedDataPath build build
open "build/Build/Products/Release/AI Quota Monitor.app"
```

Requires Xcode 15 or later.

## Limitations

- Quotas refresh only while the corresponding CLI is installed and signed in.
- Grok has no real quota source: its counter is a simulation, clearly labeled `SIM`.
- The app is ad-hoc signed and not notarized by Apple (see Installation).
- The Touch Bar view requires a MacBook Pro with a Touch Bar.

## License

[MIT](LICENSE) © 2026 Patrick Imbault
