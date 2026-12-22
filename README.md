# TwinChat

One window for WhatsApp, WhatsApp Business, and Telegram. The main build is
native macOS (Swift + AppKit + WKWebView). There's also an experimental Windows
build using Go + WebView2.

## Features

- Three tabs at the top. Every WebView stays alive even when its tab is hidden.
- Personal WhatsApp and WhatsApp Business can **stay logged in at the same time**
  because each one gets its own session.
- Unread badges on the tabs, a count in the Dock (macOS) / window title
  (Windows), and desktop notifications.
- Per-service zoom, light/dark/system theme, and Telegram Web A or K.
- An eye button to blur messages, previews, names, photos, and media until you
  hover over them.
- Battery and memory savings: hidden tabs are throttled in the background, and
  the optional **Hemat memori** setting unloads hidden services after 5 minutes
  (also under memory pressure on macOS).
- An in-app **Apa yang baru** sheet shows release highlights once per version and
  can be reopened from the app menu or Settings.
- App lock with a PIN (PBKDF2, 210,000 rounds). Touch ID on macOS; no Windows
  Hello support yet.
- Downloads go to your Downloads folder, camera/mic access is allowed for the
  service domains, and external links open in your default browser.
- A Settings window for all of the above, plus reload-all and logout-all.
- Auto-update from GitHub Releases: checks on launch, or run **Check for
  Updates** (`⌘U` / `Ctrl+U`). You approve the download and install.

## Install

### macOS

The easiest way is to download `TwinChat-macOS-universal.dmg` from the
[latest release](https://github.com/dikurrrr/twinchat/releases/latest), open it,
and drag TwinChat to Applications. A plain `.zip` with `TwinChat.app` is also
available there.

To build from source, you need macOS **14+** and Xcode command line tools
(`xcode-select --install`).

```bash
./build.sh
open build/mac/TwinChat.app
```

The result is a universal binary (Apple Silicon + Intel), ad-hoc signed, about
1.9 MB. If macOS says the app is damaged after you move it:

```bash
xattr -dr com.apple.quarantine /Applications/TwinChat.app
```

### Windows

Requires Go. No Visual Studio, Wine, or cgo — it cross-compiles straight from
macOS:

```bash
./build-windows.sh
```

Output in `build/win/`: `TwinChat.exe` (Intel/AMD, ~8.9 MB) and
`TwinChat-arm64.exe` (Snapdragon, ~8.1 MB). Just copy it to Windows and run it,
no installer needed.

Windows needs the **WebView2 Runtime** installed (it ships with Windows 11 and
most Windows 10 installs). If it's missing, grab it from
[Microsoft](https://developer.microsoft.com/en-us/microsoft-edge/webview2/).
The runtime is ~180 MB and isn't bundled. If SmartScreen complains, click
**More info → Run anyway**.

## Screenshot

![TwinChat with three tabs](docs/screenshot.png)

## Shortcuts

| Action | macOS | Windows |
| --- | --- | --- |
| WhatsApp | `⌘1` | `Ctrl+1` |
| WhatsApp Business | `⌘2` | `Ctrl+2` |
| Telegram | `⌘3` | `Ctrl+3` |
| Settings | `⌘,` | `Ctrl+,` |
| Reload | `⌘R` | `Ctrl+R` |
| Zoom in / out / reset | `⌘=` / `⌘-` / `⌘0` | `Ctrl+` / `Ctrl-` / `Ctrl+0` |
| Lock now | "Lock now" button in Settings | `Ctrl+L` |
| Check for updates | `⌘U` | `Ctrl+U` |
| Quit | `⌘Q` | `Alt+F4` |

On macOS, the red close button only hides the window — TwinChat keeps running
in the background with its sessions alive. Click the Dock icon to bring it
back, or use `⌘Q` to actually quit.

Zoom, theme, Telegram variant, notifications, badge, privacy blur, memory saver,
PIN, and the updater are all in the Settings window. Updates come from the public
GitHub Releases page — the app never stores a token.

## Data and sessions

- macOS: `~/Library/Application Support/TwinChat/config.json`
- Windows: `%LOCALAPPDATA%\TwinChat\config.json`
- Logins survive app restarts. Each service has its own data store, which is
  why WA and WA Business can use different numbers side by side.
- If you're coming from an older macOS build made before the session split,
  you'll need to **log in once more** — the old session lived in the default
  data store.
- "Log out of all services" clears all three sessions. On Windows, if a file is
  still locked, the cleanup finishes on the next launch.

## Things to keep in mind

- The Windows build is still experimental and can't be run from macOS, so it
  hasn't been runtime-tested here.
- No Windows Hello yet. The Windows taskbar badge uses the window title count
  instead of an overlay icon.
- Some web features (calls, certain Reels) still push you toward the official
  WhatsApp/Telegram apps.
- No Linux support. No start-at-login or tray icon.
- Not affiliated with WhatsApp, Meta, or Telegram. Use it within their terms
  of service.
- There's no `LICENSE` file yet. Add one before sharing the code publicly.

## Credits

The Windows build uses [jchv/go-webview2](https://github.com/jchv/go-webview2)
for its WebView2 bindings. Thanks to the project and its contributors.

## Project layout

```text
build.sh / build-windows.sh   build scripts for macOS & Windows
VERSION                       app version
macos/Sources/                App, TopBar, SettingsWindow, Lock, etc.
windows/                      Go + WebView2 port (main, inject, settings, lock, notify)
tools/genicon.swift           icon generator
docs/screenshot.png           screenshot above
```
