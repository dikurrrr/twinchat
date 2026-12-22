// TwinChat: WhatsApp Web dan Telegram Web dalam satu jendela.
// Berkas ini memegang jendela, menu, dan semua delegate WebKit.

import AppKit
import AVFoundation
import UserNotifications
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
                         WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate,
                         WKScriptMessageHandler, UNUserNotificationCenterDelegate {

  let cfg = Config.shared

  private(set) var window: NSWindow!
  private(set) var topBar: TopBarView!
  private var pane: NSView!
  private var services: [String: Service] = [:]
  private var settingsWindow: SettingsWindow?
  private var whatsNewSheet: WhatsNewSheet?

  private var lockView: LockView?
  private var locked = false
  var isLocked: Bool { locked }
  private var leftAt: Date?
  private var wrongPins = 0
  private var blockedUntil: Date?

  private var downloads: [ObjectIdentifier: URL] = [:]
  private var popups: [ObjectIdentifier: PopupWindow] = [:]
  private var notificationsReady = false
  private var unloadWork: [String: DispatchWorkItem] = [:]
  private var memoryPressure: DispatchSourceMemoryPressure?
  private let unloadDelay: TimeInterval =
    Double(env["TWINCHAT_UNLOAD_DELAY"] ?? "") ?? (5 * 60)

  private let unreadPattern = try! NSRegularExpression(pattern: "\\((\\d+)\\)")
  var updateAvailableRelease: ReleaseInfo?

  // MARK: - Peluncuran

  func applicationDidFinishLaunching(_ notification: Notification) {
    buildMenu()
    buildWindow()
    NotificationCenter.default.addObserver(
      self, selector: #selector(appVisibilityChanged(_:)),
      name: NSApplication.didHideNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(appVisibilityChanged(_:)),
      name: NSApplication.didUnhideNotification, object: nil)
    setupNotifications()
    beginUpdateCheckOnLaunch()
    startMemoryPressureMonitor()
    if cfg.lockEnabled { lock() }
    updateServiceActivity()
    presentWhatsNewIfNeeded()
    debugSnapshotIfRequested()
  }

  // Hanya untuk pengembangan: TWINCHAT_SNAPSHOT=/path.png menyimpan gambar
  // jendela aktif setelah beberapa detik.
  private func debugSnapshotIfRequested() {
    guard let path = env["TWINCHAT_SNAPSHOT"], !path.isEmpty else { return }
    if env["TWINCHAT_OPEN_SETTINGS"] != nil {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.openSettings() }
    }
    if env["TWINCHAT_OPEN_WHATSNEW"] != nil {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.showWhatsNew() }
    }
    let delay = Double(env["TWINCHAT_SNAPSHOT_DELAY"] ?? "6") ?? 6
    if let pin = env["TWINCHAT_TEST_PIN"] {
      DispatchQueue.main.asyncAfter(deadline: .now() + max(1, delay - 2)) {
        if self.locked {
          let problem = self.attemptUnlock(pin)
          dlog("uji PIN \(pin): \(problem ?? "terbuka")")
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      let finish = { if env["TWINCHAT_SNAPSHOT_EXIT"] != nil { exit(0) } }
      guard let target = self.whatsNewSheet?.window ?? NSApp.keyWindow ?? self.window,
            let view = target.contentView else {
        finish()
        return
      }
      if let unread = env["TWINCHAT_TEST_UNREAD"].flatMap({ Int($0) }) {
        self.topBar.setBadge(unread, for: .whatsapp)
        self.topBar.setBadge(unread, for: .whatsappBusiness)
      }
      target.displayIfNeeded()
      if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
          try? data.write(to: URL(fileURLWithPath: path))
          dlog("snapshot: \(path)")
        }
      }
      guard target === self.window, let service = self.services[self.cfg.active] else {
        finish()
        return
      }
      service.view.takeSnapshot(with: nil) { image, error in
        defer { finish() }
        if let error = error { dlog("snapshot halaman: \(error.localizedDescription)") }
        guard let image = image, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path + ".page.png"))
      }
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // Tombol merah hanya menyembunyikan jendela; app tetap jalan di background.
    false
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      if cfg.lockEnabled, cfg.lockAfter > 0, let left = leftAt,
         Date().timeIntervalSince(left) >= Double(cfg.lockAfter * 60) {
        leftAt = nil
        lock()
      }
      window?.makeKeyAndOrderFront(nil)
      updateServiceActivity()
    }
    return true
  }

  // MARK: - Jendela

  private func buildWindow() {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                     styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                     backing: .buffered, defer: false)
    w.title = "TwinChat"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.titlebarSeparatorStyle = .none
    w.isReleasedWhenClosed = false
    w.minSize = NSSize(width: 780, height: 540)
    w.isOpaque = false
    w.backgroundColor = .clear
    w.delegate = self

    let root = NSView()
    w.contentView = root

    let topBar = TopBarView()
    topBar.translatesAutoresizingMaskIntoConstraints = false
    topBar.onSelect = { [weak self] kind in self?.select(kind) }
    topBar.onPrivacy = { [weak self] in self?.togglePrivacy() }
    topBar.onSettings = { [weak self] in self?.openSettings() }
    root.addSubview(topBar)

    let pane = NSView()
    pane.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(pane)

    NSLayoutConstraint.activate([
      topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      topBar.topAnchor.constraint(equalTo: root.topAnchor),
      topBar.heightAnchor.constraint(equalToConstant: 46),

      pane.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      pane.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      pane.topAnchor.constraint(equalTo: topBar.bottomAnchor),
      pane.bottomAnchor.constraint(equalTo: root.bottomAnchor)
    ])

    self.topBar = topBar
    self.pane = pane
    self.window = w

    w.setFrameAutosaveName("TwinChat.Jendela")
    if w.frame.width < 400 {
      w.setContentSize(NSSize(width: 1240, height: 800))
      w.center()
    }

    for kind in ServiceKind.allCases {
      services[kind.rawValue] = makeService(kind)
    }

    topBar.setActive(currentKind ?? .whatsapp)
    topBar.setPrivacy(cfg.anyBlur)
    applyTheme()
    refreshBadges()
    pane.isHidden = false

    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func makeService(_ kind: ServiceKind) -> Service {
    let service = Service(kind)

    let conf = WKWebViewConfiguration()
    // Sesi tiap layanan terpisah, termasuk WhatsApp pribadi vs bisnis.
    conf.websiteDataStore = WKWebsiteDataStore(forIdentifier: kind.dataStoreID)
    conf.userContentController = makeController(kind)
    conf.preferences.javaScriptCanOpenWindowsAutomatically = true
    if #available(macOS 14.0, *) {
      // Tab tersembunyi dilepas dari view hierarchy; throttle (bukan suspend)
      // supaya WebSocket tetap menerima pesan untuk notifikasi.
      conf.preferences.inactiveSchedulingPolicy = .throttle
    }
    if #available(macOS 12.3, *) {
      conf.preferences.isElementFullscreenEnabled = true
    }
    conf.mediaTypesRequiringUserActionForPlayback = []

    let view = WKWebView(frame: pane.bounds, configuration: conf)
    view.autoresizingMask = [.width, .height]
    view.customUserAgent = UserAgent.string
    view.navigationDelegate = self
    view.uiDelegate = self
    view.allowsMagnification = false
    view.allowsBackForwardNavigationGestures = false
    if #available(macOS 13.3, *) { view.isInspectable = debugOn }
    view.pageZoom = CGFloat(cfg.zoom(for: kind.rawValue)) / 100
    if kind.rawValue == cfg.active {
      pane.addSubview(view)
    }

    service.view = view
    service.titleObs = view.observe(\.title, options: [.new]) { [weak self] webView, _ in
      let title = webView.title ?? ""
      DispatchQueue.main.async { self?.unreadChanged(kind, title: title) }
    }
    service.openHome()
    return service
  }

  private func makeController(_ kind: ServiceKind) -> WKUserContentController {
    let controller = WKUserContentController()
    controller.addUserScript(WKUserScript(source: Injected.bridge,
                                          injectionTime: .atDocumentStart,
                                          forMainFrameOnly: true))
    controller.addUserScript(WKUserScript(
      source: Injected.service(kind.rawValue,
                               active: kind.rawValue == cfg.active && !cfg.lockEnabled),
      injectionTime: .atDocumentStart,
      forMainFrameOnly: true))
    controller.add(self, name: "twinc")
    return controller
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    cfg.save()
    if cfg.closeBehavior == "quit" {
      NSApp.terminate(nil)
      return false
    }
    leftAt = Date()
    window?.orderOut(nil)
    updateServiceActivity()
    return false
  }

  func windowDidMiniaturize(_ notification: Notification) { updateServiceActivity() }
  func windowDidDeminiaturize(_ notification: Notification) { updateServiceActivity() }
  func windowDidChangeOcclusionState(_ notification: Notification) { updateServiceActivity() }

  func windowWillClose(_ notification: Notification) {
    cfg.save()
  }

  // MARK: - Layanan

  private var currentKind: ServiceKind? { ServiceKind(rawValue: cfg.active) }

  func select(_ kind: ServiceKind) {
    guard let chosen = services[kind.rawValue] else { return }
    cfg.active = kind.rawValue
    cfg.save()
    for (id, service) in services {
      if id == kind.rawValue {
        if service.view.superview !== pane {
          service.view.frame = pane.bounds
          pane.addSubview(service.view)
        }
        service.view.isHidden = false
      } else {
        service.view.isHidden = true
        service.view.removeFromSuperview()
      }
    }
    if !chosen.loaded { chosen.openHome() }
    topBar.setActive(kind)
    window.makeFirstResponder(chosen.view)
    updateServiceActivity()
    dlog("pilih \(kind.rawValue)")
  }

  // MARK: - Hemat baterai

  private var windowIsShowing: Bool {
    guard !locked, let window else { return false }
    return !NSApp.isHidden && window.isVisible && !window.isMiniaturized
      && window.occlusionState.contains(.visible)
  }

  private func setServiceActive(_ kind: ServiceKind, _ active: Bool) {
    let js = "window.twinActive && window.twinActive(\(active ? "true" : "false"))"
    services[kind.rawValue]?.view.evaluateJavaScript(js, completionHandler: nil)
  }

  private func updateServiceActivity() {
    let showing = windowIsShowing
    if showing, let kind = currentKind, let service = services[kind.rawValue], !service.loaded {
      service.openHome()
    }
    for kind in ServiceKind.allCases {
      setServiceActive(kind, showing && kind == currentKind)
    }
    refreshUnloadTimers()
  }

  func memorySaverChanged() {
    refreshUnloadTimers()
  }

  private func refreshUnloadTimers() {
    let showing = windowIsShowing
    for kind in ServiceKind.allCases {
      let id = kind.rawValue
      guard let service = services[id] else { continue }
      let hidden = !showing || kind != currentKind
      if cfg.memorySaver && hidden && service.loaded {
        if unloadWork[id] == nil { scheduleUnload(kind) }
      } else {
        unloadWork[id]?.cancel()
        unloadWork.removeValue(forKey: id)
      }
    }
  }

  private func scheduleUnload(_ kind: ServiceKind) {
    let id = kind.rawValue
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.unloadWork.removeValue(forKey: id)
      guard self.cfg.memorySaver, let service = self.services[id], service.loaded else { return }
      let showing = self.windowIsShowing
      guard !showing || kind != self.currentKind else { return }
      service.unload()
      self.refreshBadges()
      dlog("hemat memori: \(id) ditutup")
    }
    unloadWork[id] = work
    DispatchQueue.main.asyncAfter(deadline: .now() + unloadDelay, execute: work)
  }

  private func startMemoryPressureMonitor() {
    let source = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical], queue: .main)
    source.setEventHandler { [weak self] in
      guard let self, let event = self.memoryPressure?.data else { return }
      // Warning hanya memangkas tab tersembunyi kalau pengguna memilih Hemat
      // memori; critical tetap memangkas agar sistem tidak mulai swap.
      if event.contains(.critical) || (event.contains(.warning) && self.cfg.memorySaver) {
        self.unloadHiddenForMemoryPressure()
      }
    }
    memoryPressure = source
    source.resume()
  }

  private func unloadHiddenForMemoryPressure() {
    let showing = windowIsShowing
    var changed = false
    for kind in ServiceKind.allCases {
      guard let service = services[kind.rawValue], service.loaded else { continue }
      if showing && kind == currentKind { continue }
      unloadWork[kind.rawValue]?.cancel()
      unloadWork.removeValue(forKey: kind.rawValue)
      service.unload()
      changed = true
    }
    guard changed else { return }
    refreshBadges()
    dlog("tekanan memori: tab tersembunyi ditutup")
  }

  @objc private func appVisibilityChanged(_ notification: Notification) {
    updateServiceActivity()
  }

  private func unreadChanged(_ kind: ServiceKind, title: String) {
    let range = NSRange(title.startIndex..., in: title)
    let count = unreadPattern.firstMatch(in: title, range: range)
      .flatMap { Int((title as NSString).substring(with: $0.range(at: 1))) } ?? 0
    guard let service = services[kind.rawValue], service.unread != count else { return }
    service.unread = count
    refreshBadges()
  }

  private func refreshBadges() {
    var total = 0
    for kind in ServiceKind.allCases {
      let count = services[kind.rawValue]?.unread ?? 0
      topBar.setBadge(count, for: kind)
      total += count
    }
    NSApp.dockTile.badgeLabel = (cfg.badge && total > 0) ? String(total) : nil
  }

  @objc func reloadActive() {
    services[cfg.active]?.reload()
  }

  func reloadAll() {
    for service in services.values {
      service.openHome()
    }
    updateServiceActivity()
  }

  // MARK: - Tampilan

  func applyTheme() {
    switch cfg.theme {
    case "light": NSApp.appearance = NSAppearance(named: .aqua)
    case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
    default: NSApp.appearance = nil
    }
  }

  func applyPrivacy() {
    topBar.setPrivacy(cfg.anyBlur)
    let js = "window.twinPrivacy(\(jsonString(cfg.blur)))"
    for service in services.values {
      service.view.evaluateJavaScript(js, completionHandler: nil)
    }
  }

  @objc private func togglePrivacy() {
    cfg.setAllBlur(!cfg.anyBlur)
    cfg.save()
    applyPrivacy()
  }

  func applyZoom() {
    for service in services.values {
      service.view.pageZoom = CGFloat(cfg.zoom(for: service.id)) / 100
    }
  }

  func changeTelegram(_ variant: String) {
    cfg.telegram = variant == "k" ? "k" : "a"
    cfg.save()
    services["tg"]?.openHome()
    updateServiceActivity()
  }

  func refreshDockBadge() {
    refreshBadges()
  }

  // MARK: - Pembaruan

  private func beginUpdateCheckOnLaunch() {
    guard cfg.autoCheckUpdates, env["TWINCHAT_SNAPSHOT"] == nil else { return }
    Updater.check { [weak self] result in
      guard let self, case .success(let release) = result,
            let release, Updater.isNewer(release.tag) else { return }
      DispatchQueue.main.async {
        self.updateAvailableRelease = release
        self.settingsWindow?.refresh()
        self.post("Pembaruan TwinChat", "Versi \(release.tag) tersedia. Buka Pengaturan untuk memasang.", service: nil)
      }
    }
  }

  @objc private func checkUpdatesMenu() {
    openSettings()
    settingsWindow?.checkForUpdates()
  }

  // MARK: - Menu

  private func buildMenu() {
    let main = NSMenu()

    let appItem = NSMenuItem()
    let appMenu = NSMenu(title: "TwinChat")
    appItem.submenu = appMenu
    main.addItem(appItem)

    let about = NSMenuItem(title: "Tentang TwinChat", action: #selector(showAbout), keyEquivalent: "")
    about.target = self
    appMenu.addItem(about)
    let whatsNew = NSMenuItem(title: "Apa yang Baru…", action: #selector(showWhatsNew), keyEquivalent: "")
    whatsNew.target = self
    appMenu.addItem(whatsNew)
    appMenu.addItem(.separator())

    let prefs = NSMenuItem(title: "Pengaturan…", action: #selector(openSettings), keyEquivalent: ",")
    prefs.target = self
    appMenu.addItem(prefs)
    let update = NSMenuItem(title: "Periksa Pembaruan…", action: #selector(checkUpdatesMenu),
                            keyEquivalent: "u")
    update.target = self
    appMenu.addItem(update)
    appMenu.addItem(.separator())

    appMenu.addItem(withTitle: "Sembunyikan TwinChat",
                    action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = appMenu.addItem(withTitle: "Sembunyikan Lainnya",
                                     action: #selector(NSApplication.hideOtherApplications(_:)),
                                     keyEquivalent: "h")
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    appMenu.addItem(withTitle: "Tampilkan Semua",
                    action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Keluar dari TwinChat",
                    action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let editItem = NSMenuItem()
    let edit = NSMenu(title: "Edit")
    editItem.submenu = edit
    main.addItem(editItem)
    edit.addItem(withTitle: "Urungkan", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Ulangi", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Potong", action: Selector(("cut:")), keyEquivalent: "x")
    edit.addItem(withTitle: "Salin", action: Selector(("copy:")), keyEquivalent: "c")
    edit.addItem(withTitle: "Tempel", action: Selector(("paste:")), keyEquivalent: "v")
    edit.addItem(withTitle: "Pilih Semua", action: Selector(("selectAll:")), keyEquivalent: "a")

    let viewItem = NSMenuItem()
    let view = NSMenu(title: "Tampilan")
    viewItem.submenu = view
    main.addItem(viewItem)

    let wa = NSMenuItem(title: ServiceKind.whatsapp.title, action: #selector(showWhatsApp),
                        keyEquivalent: ServiceKind.whatsapp.shortcutKey)
    wa.target = self
    view.addItem(wa)
    let business = NSMenuItem(title: ServiceKind.whatsappBusiness.title,
                              action: #selector(showWhatsAppBusiness),
                              keyEquivalent: ServiceKind.whatsappBusiness.shortcutKey)
    business.target = self
    view.addItem(business)
    let tg = NSMenuItem(title: ServiceKind.telegram.title, action: #selector(showTelegram),
                        keyEquivalent: ServiceKind.telegram.shortcutKey)
    tg.target = self
    view.addItem(tg)
    view.addItem(.separator())

    let reload = NSMenuItem(title: "Muat Ulang", action: #selector(reloadActive), keyEquivalent: "r")
    reload.target = self
    view.addItem(reload)
    view.addItem(.separator())

    let zoomInItem = NSMenuItem(title: "Perbesar", action: #selector(zoomIn), keyEquivalent: "=")
    zoomInItem.target = self
    view.addItem(zoomInItem)
    let zoomOutItem = NSMenuItem(title: "Perkecil", action: #selector(zoomOut), keyEquivalent: "-")
    zoomOutItem.target = self
    view.addItem(zoomOutItem)
    let actual = NSMenuItem(title: "Ukuran Asli", action: #selector(zoomReset), keyEquivalent: "0")
    actual.target = self
    view.addItem(actual)
    view.addItem(.separator())

    let blur = NSMenuItem(title: "Samarkan Isi", action: #selector(togglePrivacy), keyEquivalent: "")
    blur.target = self
    view.addItem(blur)

    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: "Jendela")
    windowItem.submenu = windowMenu
    main.addItem(windowItem)
    windowMenu.addItem(withTitle: "Perkecil", action: #selector(NSWindow.performMiniaturize(_:)),
                       keyEquivalent: "m")
    windowMenu.addItem(withTitle: "Perbesar", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    windowMenu.addItem(.separator())
    windowMenu.addItem(withTitle: "Bawa Semua ke Depan",
                       action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")

    NSApp.mainMenu = main
    NSApp.windowsMenu = windowMenu
  }

  @objc private func showAbout() {
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationName: "TwinChat",
      .credits: NSAttributedString(string: "WhatsApp Web dan Telegram Web dalam satu jendela.")
    ])
  }

  @objc func showWhatsNew() {
    guard !locked, whatsNewSheet == nil, let window else { return }
    let version = WhatsNew.currentVersion
    let items = WhatsNew.items(for: version)
    guard !items.isEmpty else { return }
    let key = NSApp.keyWindow
    let parent: NSWindow
    if let key, key.isVisible, key.sheetParent == nil {
      parent = key
    } else {
      if !window.isVisible {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
      }
      parent = window
    }
    openWhatsNew(parent: parent, version: version, items: items)
  }

  private func openWhatsNew(parent: NSWindow?, version: String, items: [WhatsNewItem]) {
    guard let host = parent ?? window, host.isVisible else { return }
    let sheet = WhatsNewSheet(version: version, items: items)
    whatsNewSheet = sheet
    sheet.onClose = { [weak self] in self?.whatsNewSheet = nil }
    sheet.present(in: host)
  }

  private func presentWhatsNewIfNeeded() {
    guard !locked, whatsNewSheet == nil, let window,
          window.isVisible, !window.isMiniaturized, !NSApp.isHidden else { return }
    let version = WhatsNew.currentVersion
    guard !WhatsNew.items(for: version).isEmpty, cfg.lastSeenVersion != version else { return }
    cfg.lastSeenVersion = version
    cfg.save()
    openWhatsNew(parent: window, version: version, items: WhatsNew.items(for: version))
  }

  @objc private func showWhatsApp() { select(.whatsapp) }
  @objc private func showWhatsAppBusiness() { select(.whatsappBusiness) }
  @objc private func showTelegram() { select(.telegram) }

  @objc private func zoomIn() { stepZoom(+5) }
  @objc private func zoomOut() { stepZoom(-5) }

  private func stepZoom(_ delta: Int) {
    guard let kind = currentKind else { return }
    cfg.setZoom(cfg.zoom(for: kind.rawValue) + delta, for: kind.rawValue)
    cfg.save()
    applyZoom()
  }

  @objc private func zoomReset() {
    guard let kind = currentKind else { return }
    cfg.setZoom(100, for: kind.rawValue)
    cfg.save()
    applyZoom()
  }

  func zoom(to value: Int) {
    guard let kind = currentKind else { return }
    cfg.setZoom(value, for: kind.rawValue)
    cfg.save()
    applyZoom()
  }

  // MARK: - Pengaturan

  @objc func openSettings() {
    guard !locked else { return }
    if settingsWindow == nil {
      let w = SettingsWindow(app: self)
      w.onClose = { [weak self] in self?.settingsWindow = nil }
      settingsWindow = w
    }
    settingsWindow?.show()
  }

  func settingsDidChange() {
    refreshBadges()
    applyPrivacy()
  }

  func logoutAll() {
    let alert = NSAlert()
    alert.messageText = "Keluar dari semua layanan?"
    alert.informativeText = "Sesi WhatsApp, WhatsApp Business, dan Telegram akan dihapus. Kamu perlu memindai QR lagi."
    alert.addButton(withTitle: "Keluar")
    alert.addButton(withTitle: "Batal")
    alert.alertStyle = .warning
    guard alert.runModal() == .alertFirstButtonReturn else { return }

    let stores = [WKWebsiteDataStore.default()]
      + ServiceKind.allCases.map { WKWebsiteDataStore(forIdentifier: $0.dataStoreID) }
    let group = DispatchGroup()
    for store in stores {
      group.enter()
      store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                       modifiedSince: .distantPast) { group.leave() }
    }
    group.notify(queue: .main) { [weak self] in
      guard let self else { return }
      for service in self.services.values { service.openHome() }
      self.updateServiceActivity()
      dlog("semua sesi dihapus")
    }
  }

  // MARK: - Kunci aplikasi

  func lockConfigurationChanged() {
    if cfg.lockEnabled && (cfg.lockHash.isEmpty || cfg.lockSalt.isEmpty) {
      guard let pin = Pin.askNewPin(), let made = Pin.make(pin) else {
        cfg.lockEnabled = false
        cfg.save()
        settingsWindow?.refresh()
        return
      }
      cfg.lockHash = made.hash
      cfg.lockSalt = made.salt
      cfg.save()
    }
    settingsWindow?.refresh()
  }

  func setNewPin() {
    if !cfg.lockHash.isEmpty {
      guard let current = Pin.askCurrent(),
            Pin.verify(current, hash: cfg.lockHash, salt: cfg.lockSalt) else {
        let alert = NSAlert()
        alert.messageText = "PIN salah"
        alert.informativeText = "PIN lama harus benar sebelum diganti."
        alert.addButton(withTitle: "OK")
        alert.runModal()
        return
      }
    }
    guard let pin = Pin.askNewPin(), let made = Pin.make(pin) else { return }
    cfg.lockHash = made.hash
    cfg.lockSalt = made.salt
    cfg.lockEnabled = true
    cfg.save()
    settingsWindow?.refresh()
  }

  func lockNow() {
    guard cfg.lockEnabled else { return }
    window.makeKeyAndOrderFront(nil)
    lock()
  }

  private func lock() {
    guard cfg.lockEnabled, !locked, window != nil else { return }
    locked = true
    pane.isHidden = true
    updateServiceActivity()

    let view = LockView(biometric: cfg.lockBiometric && Pin.biometricAvailable())
    view.onSubmit = { [weak self] pin in self?.attemptUnlock(pin) }
    view.onUseBiometric = { [weak self] in self?.unlockWithBiometrics() }
    view.frame = window.contentView?.bounds ?? .zero
    view.autoresizingMask = [.width, .height]
    window.contentView?.addSubview(view)
    lockView = view
    view.focus()
    settingsWindow?.refresh()
    settingsWindow?.hide()
    dlog("terkunci")

    if cfg.lockBiometric && Pin.biometricAvailable() {
      unlockWithBiometrics()
    }
  }

  private func unlock() {
    locked = false
    wrongPins = 0
    blockedUntil = nil
    lockView?.removeFromSuperview()
    lockView = nil
    pane.isHidden = false
    window.makeFirstResponder(services[cfg.active]?.view)
    settingsWindow?.refresh()
    updateServiceActivity()
    presentWhatsNewIfNeeded()
    dlog("terbuka")
  }

  private func attemptUnlock(_ pin: String) -> String? {
    if let until = blockedUntil {
      let left = Int(until.timeIntervalSinceNow.rounded(.up))
      if left > 0 { return "Terlalu banyak percobaan. Tunggu \(left) detik." }
    }
    if Pin.verify(pin, hash: cfg.lockHash, salt: cfg.lockSalt) {
      unlock()
      return nil
    }
    wrongPins += 1
    if wrongPins >= 5 {
      wrongPins = 0
      blockedUntil = Date().addingTimeInterval(30)
      return "5 kali salah. Tunggu 30 detik."
    }
    return "PIN salah."
  }

  private func unlockWithBiometrics() {
    Pin.touchID(reason: "Buka TwinChat") { [weak self] ok in
      guard let self else { return }
      if ok {
        self.unlock()
      } else {
        self.lockView?.focus()
      }
    }
  }

  func applicationDidResignActive(_ notification: Notification) {
    leftAt = Date()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    defer { leftAt = nil }
    if cfg.lockEnabled, !locked, cfg.lockAfter > 0, let left = leftAt,
       Date().timeIntervalSince(left) >= Double(cfg.lockAfter * 60) {
      lock()
    }
    updateServiceActivity()
  }

  // MARK: - Notifikasi

  private func setupNotifications() {
    guard Bundle.main.bundleIdentifier != nil else {
      dlog("notifikasi: tanpa bundle id, dilewati")
      return
    }
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    notificationsReady = true
    if env["TWINCHAT_SMOKE"] != nil { return }
    center.requestAuthorization(options: [.alert, .sound]) { ok, error in
      dlog("notifikasi: izin=\(ok) \(error?.localizedDescription ?? "")")
    }
  }

  private func post(_ title: String, _ body: String, service id: String?) {
    guard notificationsReady else { return }
    var shownTitle = title
    var shownBody = body
    if locked {
      shownTitle = id.flatMap(ServiceKind.init(rawValue:))?.title ?? "TwinChat"
      shownBody = "Ada pesan baru."
    }
    if shownBody.count > 300 { shownBody = String(shownBody.prefix(300)) + "…" }
    let content = UNMutableNotificationContent()
    content.title = shownTitle
    content.body = shownBody
    if let id { content.userInfo = ["service": id] }
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
  }

  private func notify(_ kind: ServiceKind, title: String, body: String) {
    guard cfg.notifications(on: kind.rawValue) else { return }

    let looking = NSApp.isActive && window.isKeyWindow && !window.isMiniaturized
      && !locked && cfg.active == kind.rawValue && !(settingsWindow?.isVisible ?? false)
    if looking { return }

    var shownTitle = title.isEmpty ? kind.title : title
    var shownBody = body
    if locked {
      shownTitle = kind.title
      shownBody = "Ada pesan baru."
    }
    if shownBody.count > 300 { shownBody = String(shownBody.prefix(300)) + "…" }
    post(shownTitle, shownBody, service: kind.rawValue)
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completionHandler:
                                @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .list])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    if let id = response.notification.request.content.userInfo["service"] as? String,
       let kind = ServiceKind(rawValue: id) {
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        NSApp.activate(ignoringOtherApps: true)
        self.window.makeKeyAndOrderFront(nil)
        self.select(kind)
      }
    }
    completionHandler()
  }

  // MARK: - Pesan dari halaman

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.name == "twinc",
          message.frameInfo.isMainFrame,
          let raw = message.body as? String,
          let msg = parseJSON(raw),
          let type = msg["type"] as? String,
          let webView = message.webView,
          let kind = kind(of: webView),
          isTrustedOrigin(message.frameInfo.securityOrigin, for: kind) else { return }

    switch type {
    case "notify":
      if popups[ObjectIdentifier(webView)] != nil { return }
      notify(kind, title: msg["title"] as? String ?? "", body: msg["body"] as? String ?? "")
    default:
      dlog("\(kind.rawValue): \(raw.prefix(200))")
    }
  }

  private func kind(of webView: WKWebView) -> ServiceKind? {
    for (id, service) in services where service.view === webView {
      return ServiceKind(rawValue: id)
    }
    return nil
  }

  private func isTrustedOrigin(_ origin: WKSecurityOrigin?, for kind: ServiceKind) -> Bool {
    guard let origin, ["https", "wss"].contains(origin.protocol.lowercased()) else { return false }
    let host = origin.host.lowercased()
    switch kind {
    case .whatsapp, .whatsappBusiness: return host == "web.whatsapp.com"
    case .telegram: return host == "web.telegram.org"
    }
  }

  // MARK: - Navigasi

  private func isInternal(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased() else { return false }
    if host == "web.whatsapp.com" || host == "web.telegram.org" { return true }
    let suffixes = [".whatsapp.com", ".whatsapp.net", ".telegram.org", ".t.me",
                    ".fbcdn.net", ".cdninstagram.com", ".google.com", ".gstatic.com",
                    ".telegram-cdn.org", ".telesco.pe"]
    return suffixes.contains { host.hasSuffix($0) }
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.allow)
      return
    }
    if navigationAction.shouldPerformDownload {
      decisionHandler(.download)
      return
    }
    let scheme = url.scheme?.lowercased() ?? ""
    if ["mailto", "tel", "sms"].contains(scheme) {
      NSWorkspace.shared.open(url)
      decisionHandler(.cancel)
      return
    }
    let isMain = navigationAction.targetFrame?.isMainFrame ?? true
    if isMain, ["http", "https"].contains(scheme), !isInternal(url) {
      NSWorkspace.shared.open(url)
      decisionHandler(.cancel)
      return
    }
    if !["http", "https", "about", "blob", "data", "ws", "wss"].contains(scheme) {
      if ["whatsapp", "tg"].contains(scheme) { NSWorkspace.shared.open(url) }
      decisionHandler(.cancel)
      return
    }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
               decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
    if navigationResponse.canShowMIMEType {
      decisionHandler(.allow)
    } else {
      decisionHandler(.download)
    }
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    dlog("mulai memuat \(webView.url?.absoluteString ?? "?")")
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    if let kind = kind(of: webView) {
      setServiceActive(kind, windowIsShowing && kind == currentKind)
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    dlog("selesai memuat \(webView.url?.absoluteString ?? "?")")
    if let kind = kind(of: webView) {
      webView.evaluateJavaScript("window.twinPrivacy(\(jsonString(cfg.blur)))", completionHandler: nil)
      setServiceActive(kind, windowIsShowing && kind == currentKind)
    }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    dlog("gagal: \(error.localizedDescription)")
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
               withError error: Error) {
    dlog("gagal memuat: \(error.localizedDescription)")
  }

  // MARK: - Jendela baru, dialog, kamera

  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    guard let url = navigationAction.request.url else { return nil }
    if !isInternal(url) {
      NSWorkspace.shared.open(url)
      return nil
    }

    let popup = PopupWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 720),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable],
                            backing: .buffered, defer: false)
    popup.title = "TwinChat"
    popup.isReleasedWhenClosed = false
    popup.delegate = popup

    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 560, height: 720), configuration: configuration)
    view.autoresizingMask = [.width, .height]
    view.customUserAgent = UserAgent.string
    view.navigationDelegate = self
    view.uiDelegate = self
    popup.contentView = view

    let key = ObjectIdentifier(view)
    popups[key] = popup
    popup.onClose = { [weak self, weak popup] in
      self?.popups.removeValue(forKey: key)
      popup?.contentView = nil
      dlog("jendela baru ditutup")
    }

    popup.center()
    popup.makeKeyAndOrderFront(nil)
    dlog("jendela baru: \(url.absoluteString)")
    return view
  }

  func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle: "OK")
    if let w = window, w.isVisible {
      alert.beginSheetModal(for: w) { _ in completionHandler() }
    } else {
      alert.runModal()
      completionHandler()
    }
  }

  func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
               initiatedByFrame frame: WKFrameInfo,
               completionHandler: @escaping (Bool) -> Void) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Batal")
    if let w = window, w.isVisible {
      alert.beginSheetModal(for: w) { response in
        completionHandler(response == .alertFirstButtonReturn)
      }
    } else {
      completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }
  }

  func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
               defaultText: String?, initiatedByFrame frame: WKFrameInfo,
               completionHandler: @escaping (String?) -> Void) {
    let alert = NSAlert()
    alert.messageText = prompt
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Batal")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.stringValue = defaultText ?? ""
    alert.accessoryView = field

    if let w = window, w.isVisible {
      alert.beginSheetModal(for: w) { response in
        completionHandler(response == .alertFirstButtonReturn ? field.stringValue : nil)
      }
    } else {
      let response = alert.runModal()
      completionHandler(response == .alertFirstButtonReturn ? field.stringValue : nil)
    }
  }

  func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
               initiatedByFrame frame: WKFrameInfo,
               completionHandler: @escaping ([URL]?) -> Void) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = parameters.allowsDirectories
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    if let w = window, w.isVisible {
      panel.beginSheetModal(for: w) { response in
        completionHandler(response == .OK ? panel.urls : nil)
      }
    } else {
      completionHandler(panel.runModal() == .OK ? panel.urls : nil)
    }
  }

  func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
               initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
               decisionHandler: @escaping (WKPermissionDecision) -> Void) {
    let host = origin.host.lowercased()
    guard origin.protocol == "https",
          host == "web.whatsapp.com" || host == "web.telegram.org" else {
      dlog("media: ditolak untuk \(origin.protocol)://\(host)")
      decisionHandler(.deny)
      return
    }

    var kinds: [AVMediaType] = []
    switch type {
    case .camera: kinds = [.video]
    case .microphone: kinds = [.audio]
    default: kinds = [.video, .audio]
    }

    func ask(_ index: Int) {
      if index >= kinds.count {
        decisionHandler(.grant)
        return
      }
      AVCaptureDevice.requestAccess(for: kinds[index]) { ok in
        DispatchQueue.main.async {
          if ok {
            ask(index + 1)
          } else {
            dlog("media: akses sistem ditolak")
            decisionHandler(.deny)
          }
        }
      }
    }
    ask(0)
  }

  // MARK: - Unduhan

  func webView(_ webView: WKWebView, navigationAction: WKNavigationAction,
               didBecome download: WKDownload) {
    download.delegate = self
  }

  func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse,
               didBecome download: WKDownload) {
    download.delegate = self
  }

  func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
    let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    var name = suggestedFilename
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: ":", with: "_")
    if name.isEmpty { name = "unduhan" }
    let ext = (name as NSString).pathExtension
    var base = (name as NSString).deletingPathExtension
    if base.isEmpty { base = "unduhan" }

    func file(_ stem: String) -> URL {
      dir.appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)")
    }
    var target = file(base)
    var index = 1
    while FileManager.default.fileExists(atPath: target.path) {
      target = file("\(base) (\(index))")
      index += 1
    }

    downloads[ObjectIdentifier(download)] = target
    dlog("unduhan: \(target.path)")
    completionHandler(target)
  }

  func downloadDidFinish(_ download: WKDownload) {
    guard let target = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
    post("Unduhan selesai", target.lastPathComponent, service: nil)
  }

  func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
    downloads.removeValue(forKey: ObjectIdentifier(download))
    dlog("unduhan gagal: \(error.localizedDescription)")
  }
}
