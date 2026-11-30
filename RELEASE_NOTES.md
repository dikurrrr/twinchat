First release of TwinChat: WhatsApp, WhatsApp Business, and Telegram in one window.

### macOS
- Universal app (Apple Silicon + Intel), ad-hoc signed, macOS 14+.
- Three live tabs, separate sessions, unread badges, notifications, zoom, themes,
  privacy blur, PIN/Touch ID lock, settings window.

### Windows (experimental)
- Go + WebView2, no Electron. x86-64 and ARM64 executables included.
- Needs the WebView2 Runtime installed. If SmartScreen warns, choose
  More info → Run anyway.
- Nearly feature-parity with macOS; Windows Hello and taskbar overlay icons
  are not included yet.

### Assets
- `TwinChat-macOS-universal.zip` — contains `TwinChat.app`
- `TwinChat-Windows-x64.exe` — Intel/AMD
- `TwinChat-Windows-arm64.exe` — Snapdragon
- `TwinChat-Windows.zip` — both Windows executables plus a short guide
- `checksums.txt` — SHA-256 hashes

The Windows build could not be runtime-tested from macOS. Reports are welcome.
