TwinChat v0.5.0 — in-app release notes.

### What's New
- **"Apa yang baru" sheet.** After an update, TwinChat shows a short native
  sheet with the highlights of the new version. It appears once per version and
  can be reopened from **TwinChat → Apa yang Baru…** or
  **Settings → Updates → Apa yang baru**.
- **Memory warning tuning.** On macOS, a memory warning only unloads hidden
  tabs when **Hemat memori** is enabled. Critical memory pressure still unloads
  hidden tabs to avoid swapping.
- Includes all battery and memory improvements from v0.4.x: throttled hidden
  tabs and optional memory saver.

### macOS
- Universal app (Apple Silicon + Intel), ad-hoc signed, macOS 14+, ~1.9 MB.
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
