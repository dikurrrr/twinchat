TwinChat v0.3.2 — more hardening for the lock, local config, and updates.

### What's New
- **Verified updates.** macOS and Windows now download the published SHA-256
  manifest and refuse to install an update whose checksum does not match. The
  macOS updater also aborts if re-signing the new app fails.
- **Safer config file.** On macOS, `config.json` is written with `0600` and its
  folder with `0700`, so the PIN hash and salt are not readable by other local
  users.
- **Windows PIN rules.** PINs must be 4–8 digits, and five wrong attempts now
  trigger a 30-second wait, matching macOS.
- **Cleaner locking.** On macOS the Settings window is hidden when the app locks,
  and the Dock-reopen path already respects the idle timeout.
- **Small UI fix.** The Windows PIN field now communicates the 4–8 digit rule.

### macOS
- Universal app (Apple Silicon + Intel), ad-hoc signed, macOS 14+, ~1.8 MB.
- Three live tabs, separate sessions, unread badges, notifications, zoom, themes,
  privacy blur, PIN/Touch ID lock, settings window.
- The app stays in the background when the window is closed; use `⌘Q` to quit.

### Windows (experimental)
- Go + WebView2, no Electron. x86-64 and ARM64 executables included.
- Needs the WebView2 Runtime installed. If SmartScreen warns, choose
  More info → Run anyway.
- Feature parity with macOS except Windows Hello and taskbar overlay icons.
- The updater uses a small PowerShell helper to replace the running executable.

### Assets
- `TwinChat-macOS-universal.dmg` — drag-install disk image
- `TwinChat-macOS-universal.zip` — contains `TwinChat.app`
- `TwinChat-Windows-x64.exe` — Intel/AMD
- `TwinChat-Windows-arm64.exe` — Snapdragon
- `TwinChat-Windows.zip` — both Windows executables plus a short guide
- `checksums.txt` — SHA-256 hashes

The Windows build could not be runtime-tested from macOS. Reports are welcome.
