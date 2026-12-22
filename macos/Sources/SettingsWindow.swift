// Jendela Pengaturan. Semua perubahan langsung disimpan ke config.json.

import AppKit

final class SettingsWindow: NSObject, NSWindowDelegate {
  private let cfg = Config.shared
  private weak var app: AppDelegate?
  private let window: NSWindow
  var onClose: (() -> Void)?

  private var theme: NSSegmentedControl!
  private var zoomWa: NSSlider!
  private var zoomWaValue: NSTextField!
  private var zoomWb: NSSlider!
  private var zoomWbValue: NSTextField!
  private var zoomTg: NSSlider!
  private var zoomTgValue: NSTextField!
  private var variant: NSSegmentedControl!
  private var closeBehavior: NSSegmentedControl!
  private var autoCheck: NSSwitch!
  private var memorySaver: NSSwitch!
  private var notifyWa: NSSwitch!
  private var notifyWb: NSSwitch!
  private var notifyTg: NSSwitch!
  private var badge: NSSwitch!
  private var blurSwitches: [String: NSSwitch] = [:]
  private var lockEnabled: NSSwitch!
  private var pinButton: NSButton!
  private var lockAfter: NSPopUpButton!
  private var lockBio: NSSwitch!
  private var updateButton: NSButton!
  private var installButton: NSButton!
  private var updateStatus: NSTextField!
  private var pendingRelease: ReleaseInfo?

  var isVisible: Bool { window.isVisible }

  init(app: AppDelegate) {
    self.app = app
    self.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 720),
                           styleMask: [.titled, .closable],
                           backing: .buffered, defer: false)
    super.init()
    window.title = "Pengaturan TwinChat"
    window.isReleasedWhenClosed = false
    window.delegate = self
    build()
  }

  func show() {
    refresh()
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func hide() {
    window.orderOut(nil)
  }

  func windowWillClose(_ notification: Notification) {
    onClose?()
  }

  // MARK: - Membangun tampilan

  private func build() {
    theme = NSSegmentedControl(labels: ["Terang", "Gelap", "Sistem"], trackingMode: .selectOne,
                               target: self, action: #selector(themeChanged(_:)))

    zoomWa = NSSlider(value: Double(cfg.zoomWa), minValue: 50, maxValue: 200,
                      target: self, action: #selector(zoomChanged(_:)))
    zoomWa.setAccessibilityLabel("Zoom WhatsApp")
    zoomWa.tag = 0
    zoomWa.isContinuous = true
    zoomWb = NSSlider(value: Double(cfg.zoomWb), minValue: 50, maxValue: 200,
                      target: self, action: #selector(zoomChanged(_:)))
    zoomWb.setAccessibilityLabel("Zoom Bisnis")
    zoomWb.tag = 1
    zoomWb.isContinuous = true
    zoomTg = NSSlider(value: Double(cfg.zoomTg), minValue: 50, maxValue: 200,
                      target: self, action: #selector(zoomChanged(_:)))
    zoomTg.setAccessibilityLabel("Zoom Telegram")
    zoomTg.tag = 2
    zoomTg.isContinuous = true
    zoomWaValue = valueLabel()
    zoomWbValue = valueLabel()
    zoomTgValue = valueLabel()

    variant = NSSegmentedControl(labels: ["A", "K"], trackingMode: .selectOne,
                                 target: self, action: #selector(variantChanged(_:)))
    closeBehavior = NSSegmentedControl(labels: ["Tetap jalan", "Keluar"], trackingMode: .selectOne,
                                       target: self, action: #selector(closeBehaviorChanged(_:)))
    autoCheck = toggle(true, #selector(autoCheckChanged(_:)), "Periksa otomatis saat dibuka")
    memorySaver = toggle(cfg.memorySaver, #selector(memorySaverChanged(_:)), "Hemat memori")

    notifyWa = toggle(cfg.notifyWa, #selector(notifyChanged(_:)), "Notifikasi WhatsApp")
    notifyWb = toggle(cfg.notifyWb, #selector(notifyChanged(_:)), "Notifikasi Bisnis")
    notifyTg = toggle(cfg.notifyTg, #selector(notifyChanged(_:)), "Notifikasi Telegram")
    notifyWa.tag = 0
    notifyWb.tag = 1
    notifyTg.tag = 2
    badge = toggle(cfg.badge, #selector(badgeChanged(_:)), "Angka di ikon Dock")

    let reload = flatButton("Muat ulang semua", #selector(reloadTapped))
    let logout = flatButton("Keluar dari semua…", #selector(logoutTapped))

    var privacyRows: [[NSView]] = []
    let blurNames = [
      ("blurMessages", "Pesan", "message"),
      ("blurPreviews", "Pratinjau chat", "list.bullet"),
      ("blurNames", "Nama", "person.crop.circle"),
      ("blurPhotos", "Foto profil", "person.circle"),
      ("blurMedia", "Media", "photo")
    ]
    for (index, item) in blurNames.enumerated() {
      let sw = toggle(cfg.blur[item.0] ?? false, #selector(blurChanged(_:)), item.1)
      sw.tag = index
      blurSwitches[item.0] = sw
      privacyRows.append([iconLabel(item.2, item.1), sw])
    }

    lockEnabled = toggle(cfg.lockEnabled, #selector(lockToggled(_:)), "Minta PIN saat dibuka")
    pinButton = flatButton("Buat PIN…", #selector(pinTapped))

    lockAfter = NSPopUpButton(frame: .zero, pullsDown: false)
    lockAfter.addItems(withTitles: ["Hanya saat mulai", "Setelah 1 menit", "Setelah 5 menit", "Setelah 15 menit"])
    lockAfter.target = self
    lockAfter.action = #selector(lockAfterChanged(_:))

    lockBio = toggle(cfg.lockBiometric, #selector(lockBioChanged(_:)), "Sentuh ID")
    let lockNow = flatButton("Kunci sekarang", #selector(lockNowTapped))

    updateButton = flatButton("Periksa Pembaruan", #selector(updateTapped))
    let whatsNewButton = flatButton("Lihat", #selector(whatsNewTapped))
    installButton = flatButton("Pasang Sekarang", #selector(installTapped))
    installButton.isHidden = true
    updateStatus = label("")
    updateStatus.lineBreakMode = .byWordWrapping
    updateStatus.cell?.wraps = true
    updateStatus.cell?.isScrollable = false

    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = true
    scroll.backgroundColor = .windowBackgroundColor
    scroll.autohidesScrollers = true

    let host = FlippedView()
    host.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = host

    let sections = NSStackView(views: [
      section("Tampilan", [
        [iconLabel("circle.lefthalf.filled", "Tema"), theme]
      ]),
      section("Layanan", [
        [iconLabel("message.circle.fill", "Zoom WhatsApp", tint: .systemGreen), sliderRow(zoomWa, zoomWaValue)],
        [iconLabel("briefcase.fill", "Zoom Bisnis", tint: .systemGreen), sliderRow(zoomWb, zoomWbValue)],
        [iconLabel("paperplane.fill", "Zoom Telegram", tint: .systemBlue), sliderRow(zoomTg, zoomTgValue)],
        [iconLabel("paperplane", "Versi Telegram", tint: .systemBlue), variant],
        [label(""), row(reload, logout)]
      ]),
      section("Umum", [
        [iconLabel("xmark.circle", "Saat ditutup"), closeBehavior],
        [iconLabel("arrow.triangle.2.circlepath", "Periksa otomatis"), autoCheck],
        [iconLabel("memorychip", "Hemat memori"), memorySaver],
        [note("Tab tersembunyi ditutup setelah 5 menit. Notifikasi dan badge layanan itu berhenti sampai tabnya dibuka lagi.")]
      ]),
      section("Notifikasi", [
        [iconLabel("message.circle.fill", "Notifikasi WhatsApp", tint: .systemGreen), notifyWa],
        [iconLabel("briefcase.fill", "Notifikasi Bisnis", tint: .systemGreen), notifyWb],
        [iconLabel("paperplane.fill", "Notifikasi Telegram", tint: .systemBlue), notifyTg],
        [iconLabel("app.badge", "Angka di ikon Dock", tint: .controlAccentColor), badge]
      ]),
      section("Privasi", privacyRows + [[note("Kabur sampai kursor diarahkan.")]]),
      section("Kunci aplikasi", [
        [iconLabel("lock", "Minta PIN saat dibuka"), lockEnabled],
        [label(""), row(pinButton, lockNow)],
        [iconLabel("timer", "Kunci setelah"), lockAfter],
        [iconLabel("touchid", "Sentuh ID"), lockBio]
      ]),
      section("Pembaruan", [
        [label(""), row(updateButton, installButton)],
        [iconLabel("sparkles", "Apa yang baru"), whatsNewButton],
        [iconLabel("clock", "Status"), updateStatus],
        [note("Versi \(version). Pembaruan diunduh dari GitHub Releases.")]
      ])
    ])
    sections.orientation = .vertical
    sections.alignment = .leading
    sections.spacing = 16
    sections.translatesAutoresizingMaskIntoConstraints = false

    let footer = NSTextField(labelWithString: "TwinChat \(version) · pengaturan tersimpan otomatis")
    footer.font = .systemFont(ofSize: 11)
    footer.textColor = .tertiaryLabelColor

    let stack = NSStackView(views: [sections, footer])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(stack)

    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      host.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
      host.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      host.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),

      stack.topAnchor.constraint(equalTo: host.topAnchor, constant: 22),
      stack.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 22),
      stack.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -22),
      stack.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -22)
    ])

    window.contentView = scroll
    refresh()
  }

  private var version: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
  }

  private func label(_ text: String) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.alignment = .left
    l.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    return l
  }

  private func iconLabel(_ icon: String, _ text: String, tint: NSColor? = nil) -> NSView {
    let img = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? NSImage()
    let iv = NSImageView(image: img)
    iv.contentTintColor = tint ?? .secondaryLabelColor
    iv.imageScaling = .scaleProportionallyDown
    iv.setContentHuggingPriority(.required, for: .horizontal)
    iv.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
    let s = NSStackView(views: [iv, label(text)])
    s.orientation = .horizontal
    s.spacing = 10
    s.alignment = .centerY
    return s
  }

  private func note(_ text: String) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = .systemFont(ofSize: 11)
    l.textColor = .secondaryLabelColor
    l.lineBreakMode = .byWordWrapping
    l.maximumNumberOfLines = 0
    l.preferredMaxLayoutWidth = 540
    return l
  }

  private func toggle(_ on: Bool, _ action: Selector, _ accessibility: String? = nil) -> NSSwitch {
    let s = NSSwitch()
    s.state = on ? .on : .off
    s.target = self
    s.action = action
    s.setAccessibilityLabel(accessibility)
    return s
  }

  private func flatButton(_ title: String, _ action: Selector) -> NSButton {
    let b = NSButton(title: title, target: self, action: action)
    b.bezelStyle = .rounded
    b.font = .systemFont(ofSize: 12)
    b.contentTintColor = .labelColor
    b.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    b.setAccessibilityLabel(title)
    return b
  }

  private func sliderRow(_ slider: NSSlider, _ value: NSTextField) -> NSView {
    slider.widthAnchor.constraint(equalToConstant: 300).isActive = true
    value.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    let s = NSStackView(views: [slider, value])
    s.orientation = .horizontal
    s.spacing = 12
    s.distribution = .fill
    return s
  }

  private func announce(_ text: String) {
    NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                         userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: text])
  }

  private func setUpdateStatus(_ text: String) {
    updateStatus.stringValue = text
    announce(text)
  }

  private func valueLabel() -> NSTextField {
    let l = NSTextField(labelWithString: "100%")
    l.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    l.textColor = .secondaryLabelColor
    l.widthAnchor.constraint(equalToConstant: 38).isActive = true
    return l
  }

  private func row(_ views: NSView...) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = .horizontal
    s.spacing = 12
    return s
  }

  private func section(_ title: String, _ rows: [[NSView]]) -> NSView {
    let header = NSTextField(labelWithString: title)
    header.font = .systemFont(ofSize: 12, weight: .semibold)
    header.textColor = .secondaryLabelColor

    let inner = NSStackView()
    inner.orientation = .vertical
    inner.alignment = .leading
    inner.spacing = 0
    for (i, cells) in rows.enumerated() {
      var views = cells
      if cells.count >= 2 {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        views = [cells[0], spacer] + Array(cells.dropFirst())
      }
      let r = NSStackView(views: views)
      r.orientation = .horizontal
      r.spacing = 14
      r.alignment = .centerY
      r.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
      r.widthAnchor.constraint(equalToConstant: 568).isActive = true
      inner.addArrangedSubview(r)
      if i < rows.count - 1 {
        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 568).isActive = true
        inner.addArrangedSubview(separator)
      }
    }

    let box = NSBox()
    box.boxType = .custom
    box.fillColor = .controlBackgroundColor
    box.borderColor = .separatorColor
    box.borderWidth = 1
    box.cornerRadius = 10
    box.contentViewMargins = NSSize(width: 0, height: 0)
    box.contentView = inner

    let stack = NSStackView(views: [header, box])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    return stack
  }

  // MARK: - Menyegarkan kontrol dari config

  func refresh() {
    let themes = ["light", "dark", "system"]
    theme.selectedSegment = themes.firstIndex(of: cfg.theme) ?? 2

    zoomWa.doubleValue = Double(cfg.zoomWa)
    zoomWb.doubleValue = Double(cfg.zoomWb)
    zoomTg.doubleValue = Double(cfg.zoomTg)
    zoomWaValue.stringValue = "\(cfg.zoomWa)%"
    zoomWbValue.stringValue = "\(cfg.zoomWb)%"
    zoomTgValue.stringValue = "\(cfg.zoomTg)%"

    variant.selectedSegment = cfg.telegram == "k" ? 1 : 0
    closeBehavior.selectedSegment = cfg.closeBehavior == "quit" ? 1 : 0
    autoCheck.state = cfg.autoCheckUpdates ? .on : .off
    memorySaver.state = cfg.memorySaver ? .on : .off
    notifyWa.state = cfg.notifyWa ? .on : .off
    notifyWb.state = cfg.notifyWb ? .on : .off
    notifyTg.state = cfg.notifyTg ? .on : .off
    badge.state = cfg.badge ? .on : .off

    for (key, sw) in blurSwitches {
      sw.state = (cfg.blur[key] ?? false) ? .on : .off
    }

    let appLocked = app?.isLocked ?? false
    lockEnabled.state = cfg.lockEnabled ? .on : .off
    pinButton.title = cfg.lockHash.isEmpty ? "Buat PIN…" : "Ganti PIN…"
    lockAfter.selectItem(at: [0, 1, 5, 15].firstIndex(of: cfg.lockAfter) ?? 2)
    lockBio.state = cfg.lockBiometric ? .on : .off
    lockEnabled.isEnabled = !appLocked
    pinButton.isEnabled = !appLocked
    lockBio.isEnabled = Pin.biometricAvailable() && cfg.lockEnabled && !appLocked
    lockAfter.isEnabled = cfg.lockEnabled && !appLocked

    if let release = app?.updateAvailableRelease {
      pendingRelease = release
      setUpdateStatus("Versi \(release.tag) tersedia.")
      installButton.isHidden = false
    }
  }

  // MARK: - Aksi

  @objc private func themeChanged(_ sender: NSSegmentedControl) {
    cfg.theme = ["light", "dark", "system"][max(0, min(2, sender.selectedSegment))]
    cfg.save()
    app?.applyTheme()
  }

  @objc private func zoomChanged(_ sender: NSSlider) {
    let value = Int(sender.doubleValue.rounded())
    let ids = ["wa", "wb", "tg"]
    let index = max(0, min(2, sender.tag))
    let id = ids[index]
    cfg.setZoom(value, for: id)
    cfg.save()
    let labels = [zoomWaValue, zoomWbValue, zoomTgValue]
    labels[index]!.stringValue = "\(cfg.zoom(for: id))%"
    app?.applyZoom()
  }

  @objc private func variantChanged(_ sender: NSSegmentedControl) {
    app?.changeTelegram(sender.selectedSegment == 1 ? "k" : "a")
  }

  @objc private func closeBehaviorChanged(_ sender: NSSegmentedControl) {
    cfg.closeBehavior = sender.selectedSegment == 1 ? "quit" : "keep"
    cfg.save()
  }

  @objc private func autoCheckChanged(_ sender: NSSwitch) {
    cfg.autoCheckUpdates = sender.state == .on
    cfg.save()
  }

  @objc private func memorySaverChanged(_ sender: NSSwitch) {
    cfg.memorySaver = sender.state == .on
    cfg.save()
    app?.memorySaverChanged()
  }

  @objc private func notifyChanged(_ sender: NSSwitch) {
    let ids = ["wa", "wb", "tg"]
    let index = max(0, min(2, sender.tag))
    cfg.setNotifications(sender.state == .on, for: ids[index])
    cfg.save()
  }

  @objc private func badgeChanged(_ sender: NSSwitch) {
    cfg.badge = sender.state == .on
    cfg.save()
    app?.refreshDockBadge()
  }

  @objc private func blurChanged(_ sender: NSSwitch) {
    let keys = ["blurMessages", "blurPreviews", "blurNames", "blurPhotos", "blurMedia"]
    guard sender.tag >= 0, sender.tag < keys.count else { return }
    cfg.blur[keys[sender.tag]] = sender.state == .on
    cfg.save()
    app?.applyPrivacy()
  }

  @objc private func lockToggled(_ sender: NSSwitch) {
    guard !(app?.isLocked ?? false) else { refresh(); return }
    cfg.lockEnabled = sender.state == .on
    cfg.save()
    app?.lockConfigurationChanged()
  }

  @objc private func pinTapped() {
    guard !(app?.isLocked ?? false) else { return }
    app?.setNewPin()
  }

  @objc private func lockAfterChanged(_ sender: NSPopUpButton) {
    guard !(app?.isLocked ?? false) else { refresh(); return }
    let values = [0, 1, 5, 15]
    let index = sender.indexOfSelectedItem
    guard index >= 0, index < values.count else { return }
    cfg.lockAfter = values[index]
    cfg.save()
  }

  @objc private func lockBioChanged(_ sender: NSSwitch) {
    guard !(app?.isLocked ?? false) else { refresh(); return }
    cfg.lockBiometric = sender.state == .on
    cfg.save()
  }

  @objc private func lockNowTapped() {
    app?.lockNow()
  }

  @objc private func reloadTapped() {
    app?.reloadAll()
  }

  @objc private func logoutTapped() {
    let alert = NSAlert()
    alert.messageText = "Keluar dari semua layanan?"
    alert.informativeText = "Sesi WhatsApp, WhatsApp Business, dan Telegram akan dihapus. Kamu perlu login lagi."
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Keluar")
    alert.addButton(withTitle: "Batal")
    if alert.runModal() == .alertFirstButtonReturn { app?.logoutAll() }
  }

  func checkForUpdates() {
    setUpdateStatus("Memeriksa…")
    installButton.isHidden = true
    Updater.check { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        switch result {
        case .success(let release):
          guard let release, Updater.isNewer(release.tag) else {
            self.setUpdateStatus("Sudah versi terbaru.")
            return
          }
          self.pendingRelease = release
          self.setUpdateStatus("Versi \(release.tag) tersedia.")
          self.installButton.isHidden = false
        case .failure(let error):
          self.setUpdateStatus("Gagal cek: \(error.localizedDescription). Periksa koneksi lalu coba lagi.")
        }
      }
    }
  }

  @objc private func updateTapped() {
    checkForUpdates()
  }

  @objc private func whatsNewTapped() {
    app?.showWhatsNew()
  }

  @objc private func installTapped() {
    guard let release = pendingRelease else { return }
    setUpdateStatus("Mengunduh dan memasang…")
    updateButton.isEnabled = false
    installButton.isEnabled = false
    Updater.downloadAndInstall(release) { [weak self] error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.updateButton.isEnabled = true
        self.installButton.isEnabled = true
        if let error {
          self.setUpdateStatus("Gagal: \(error.localizedDescription). Coba lagi dari Pengaturan.")
        }
      }
    }
  }
}

// NSScrollView butuh dokumen yang koordinatnya dari atas.
final class FlippedView: NSView {
  override var isFlipped: Bool { true }
}
