TwinChat v0.3.0 — a cleaner Settings window on both platforms, plus a macOS disk image.

### What's New
- **Redesigned Settings.** Both macOS and Windows now use clean white cards with
  per-row icons, thin separators, and controls aligned in one column. Headings are
  title-case and the layout no longer looks like a wall of links.
- **New macOS options.** Choose what the red close button does (keep TwinChat
  running or quit), and turn automatic update checks on or off.
- **Accessibility.** Control labels for sliders, switches and inputs, live status
  announcements for update checks and PIN errors, visible keyboard focus, and
  confirmation before logging out of every service.
- **Clearer errors.** Update failures now tell you what to try next.
- **Security hardening.** The macOS PIN lock can no longer be bypassed through
  Settings, native bridges are bound to their trusted origins, notifications are
  redacted while locked, and external links are limited to http(s) URLs.
- **macOS disk image.** This release adds `TwinChat-macOS-universal.dmg` — open it
  and drag TwinChat to Applications. The plain `.zip` is still provided.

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
- `TwinChat-macOS-universal.dmg` — drag-install disk image (new)
- `TwinChat-macOS-universal.zip` — contains `TwinChat.app`
- `TwinChat-Windows-x64.exe` — Intel/AMD
- `TwinChat-Windows-arm64.exe` — Snapdragon
- `TwinChat-Windows.zip` — both Windows executables plus a short guide
- `checksums.txt` — SHA-256 hashes

The Windows build could not be runtime-tested from macOS. Reports are welcome.
