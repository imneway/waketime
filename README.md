# NoSleep

A macOS menu-bar sleep controller. Keeps your Mac awake — even with the lid
closed — and gives you a daily auto-sleep/auto-wake schedule.

Uses `pmset -a disablesleep` under the hood (not `caffeinate`), so it blocks
clamshell sleep, idle sleep, and display-off sleep uniformly. A tiny
LaunchDaemon watches and restores the setting if anything else clobbers it,
and it automatically restores sleep capability on exit — so you can never
accidentally leave your Mac in a state where it refuses to sleep.

Menu bar, toggles, and schedule editor use native AppKit components inside
[SwiftBar](https://swiftbar.app).

---

## Features

- **Clamshell-safe**: blocks lid-close sleep, not just idle sleep.
- **Menu-bar controls**
  - Prevent Sleep (master)
  - Only When On AC (optional)
  - Scheduled Sleep (auto-sleep at time X, auto-wake at time Y)
- **Native time picker** (NSDatePicker) in a translucent popover — i18n auto
  switches between English and 简体中文 based on system language.
- **Auto-wake via `pmset schedule wake`** — your Mac actually wakes itself up,
  it's not just "stay awake".
- **Safe by design**: daemon restores `disablesleep=0` on stop, verifies state
  every 5 s, never touches your user settings.
- **Observable**: `status.json` for current state, rotating log at 1 MB.

## Requirements

- macOS 11 Big Sur or newer (for SF Symbols + SwiftBar)
- [SwiftBar](https://swiftbar.app) (installer can fetch it via Homebrew)
- Administrator privileges for the LaunchDaemon

## Install

### One-liner

```bash
curl -fsSL https://raw.githubusercontent.com/IMNEWAY/NoSleep/main/install.sh | bash
```

### Homebrew (via a tap)

```bash
brew tap IMNEWAY/nosleep
brew install --cask swiftbar   # if not already installed
brew install nosleep
sudo brew services start nosleep
```

See [`Formula/nosleep.rb`](./Formula/nosleep.rb) for the formula source; it
belongs in a separate `homebrew-nosleep` tap repository.

### Manual

```bash
git clone https://github.com/IMNEWAY/NoSleep.git
cd NoSleep
bash install.sh
```

## Usage

Once installed, a sun icon (`sun.max`) appears in the menu bar:

| Icon | Meaning |
| --- | --- |
| `sun.max` (yellow) | Sleep prevention is active |
| `moon.zzz.fill` (grey) | Daemon running, prevention off |
| `exclamationmark.triangle` | Daemon not running |

The dropdown has three sections:

1. **Prevent Sleep** / **Only When On AC** — master toggles.
2. **Scheduled Sleep** — optional auto-sleep window. Click *Sleep At* /
   *Wake At* to pick a time; the checkbox in the popover disables just that
   field without touching the master schedule switch.
3. **Power / Method / Active for** — live status (read-only).

## Configuration

`/usr/local/etc/nosleep/config.conf`

```ini
enabled=true          # master switch for sleep prevention
ac_only=false         # if true, only prevent sleep while on AC
schedule_enabled=true # master switch for the schedule
sleep_time=01:00      # daily auto-sleep; empty = off
wake_time=07:00       # daily auto-wake; empty = off
```

The daemon re-reads this file every 5 seconds, so edits take effect almost
immediately — no restart needed.

## Uninstall

```bash
bash uninstall.sh
```

Or manually:

```bash
sudo launchctl bootout system /Library/LaunchDaemons/io.github.imneway.nosleep.plist
sudo pmset -a disablesleep 0
sudo rm -f /Library/LaunchDaemons/io.github.imneway.nosleep.plist \
           /usr/local/bin/nosleep-daemon.sh
rm -f "$HOME/Library/Application Support/SwiftBar/Plugins/nosleep.5s.sh"
# Optional: sudo rm -rf /usr/local/etc/nosleep
```

## How it works

```
┌──────────────────────────────┐       ┌───────────────────────────────┐
│ SwiftBar plugin (nosleep.5s) │──────▶│ ~/…/SwiftBar/Plugins          │
│  menu, toggles, picker call  │       └───────────────────────────────┘
└──────────┬───────────────────┘
           │ writes config.conf
           ▼
┌──────────────────────────────┐       ┌───────────────────────────────┐
│ LaunchDaemon (root)          │──────▶│ pmset -a disablesleep 0/1     │
│  nosleep-daemon.sh           │       │ pmset schedule wake <ts>      │
│  – reads config every 5 s    │       └───────────────────────────────┘
│  – writes status.json + log  │
└──────────────────────────────┘
```

- The plugin is a 5-second-refresh shell script that renders the menu from
  `status.json` and writes user intent to `config.conf`.
- The daemon owns the system state. It diffs `config.conf` against the
  current `pmset` state and reconciles every tick.
- Scheduled sleep uses `pmset sleepnow` (enter sleep) paired with
  `pmset schedule wake` (scheduled wake) — exact second, confirmed by macOS.

## Security notes for re-distributors

- The daemon runs as **root** (`pmset -a` requires it). It does exactly two
  system writes: `pmset -a disablesleep 0/1` and `pmset schedule wake …`.
  No network, no arbitrary exec.
- `config.conf` is user-writable (group `admin` on most Macs). The daemon
  validates `HH:MM` format before acting and ignores unknown keys.
- The installer is the only part that requires `sudo`. Review it before piping
  to `bash`.

## Development

```bash
# Edit files in the repo, then redeploy:
cp nosleep.5s.sh ~/Library/Application\ Support/SwiftBar/Plugins/
sudo cp nosleep-daemon.sh /usr/local/bin/
sudo cp nosleep-timepicker.js /usr/local/etc/nosleep/timepicker.js
sudo launchctl kickstart -k system/io.github.imneway.nosleep
```

## Changelog

- **v2.5** — Popover-style time picker (NSVisualEffectView), English + 简体中文.
- **v2.4** — Native `NSDatePicker` replacing the 49-item list.
- **v2.2 – v2.3** — Scheduled sleep toggle, submenu pickers.
- **v2.1** — Auto sleep/wake schedule.
- **v2.0** — Switched from `caffeinate` to `pmset -a disablesleep`.
- **v1.0** — Initial `caffeinate` version.

## License

MIT — see [LICENSE](./LICENSE).
