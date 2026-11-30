// Bilah atas: tab WhatsApp / Telegram, tombol privasi dan pengaturan.
// Lampu lalu lintas macOS ada di kiri, jadi tab mulai setelah 88 px.

import AppKit

final class TabButton: NSView {
  let kind: ServiceKind
  var active = false { didSet { needsDisplay = true } }
  var badge = 0 { didSet { needsDisplay = true } }
  var onClick: (() -> Void)?

  private var hovering = false { didSet { needsDisplay = true } }
  private var area: NSTrackingArea?

  init(kind: ServiceKind) {
    self.kind = kind
    super.init(frame: .zero)
    setAccessibilityRole(.button)
    setAccessibilityLabel(kind.title)
    toolTip = "\(kind.title)  ⌘\(kind.shortcutKey)"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) tidak dipakai") }

  private func text(_ color: NSColor) -> NSAttributedString {
    NSAttributedString(string: kind.title, attributes: [
      .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
      .foregroundColor: color
    ])
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: 44 + text(.labelColor).size().width, height: 32)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let a = area { removeTrackingArea(a) }
    let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp],
                           owner: self, userInfo: nil)
    addTrackingArea(a)
    area = a
  }

  override func mouseEntered(with event: NSEvent) { hovering = true }
  override func mouseExited(with event: NSEvent) { hovering = false }
  override func mouseDown(with event: NSEvent) {}

  override func mouseUp(with event: NSEvent) {
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
    let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)

    if active {
      kind.tint.setFill()
      path.fill()
    } else if hovering {
      NSColor.labelColor.withAlphaComponent(0.09).setFill()
      path.fill()
    }

    let content = text(active ? .white : .labelColor)
    let iconColor: NSColor = active ? .white : kind.tint
    drawIcon(in: NSRect(x: 13, y: bounds.midY - 7, width: 14, height: 14), color: iconColor)
    content.draw(at: NSPoint(x: 33, y: bounds.midY - content.size().height / 2))

    if badge > 0 { drawBadge() }
  }

  private func drawIcon(in rect: NSRect, color: NSColor) {
    let conf = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
      .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)?
      .withSymbolConfiguration(conf) else { return }
    let s = image.size
    image.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2,
                          width: s.width, height: s.height))
  }

  private func drawBadge() {
    let label = badge > 99 ? "99+" : String(badge)
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 9, weight: .bold),
      .foregroundColor: NSColor.white
    ]
    let text = label as NSString
    let width = max(14, text.size(withAttributes: attrs).width + 8)
    let rect = NSRect(x: bounds.maxX - width - 4, y: bounds.maxY - 15, width: width, height: 14)
    NSColor.systemRed.setFill()
    NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
    text.draw(at: NSPoint(x: rect.midX - text.size(withAttributes: attrs).width / 2,
                          y: rect.midY - text.size(withAttributes: attrs).height / 2),
              withAttributes: attrs)
  }
}

final class BarIconButton: NSView {
  var symbol: String { didSet { needsDisplay = true } }
  var active = false { didSet { needsDisplay = true } }
  var onClick: (() -> Void)?

  private var hovering = false { didSet { needsDisplay = true } }
  private var area: NSTrackingArea?

  init(symbol: String) {
    self.symbol = symbol
    super.init(frame: .zero)
    setAccessibilityRole(.button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) tidak dipakai") }

  override var intrinsicContentSize: NSSize { NSSize(width: 30, height: 30) }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let a = area { removeTrackingArea(a) }
    let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp],
                           owner: self, userInfo: nil)
    addTrackingArea(a)
    area = a
  }

  override func mouseEntered(with event: NSEvent) { hovering = true }
  override func mouseExited(with event: NSEvent) { hovering = false }
  override func mouseDown(with event: NSEvent) {}

  override func mouseUp(with event: NSEvent) {
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    if hovering || active {
      NSColor.labelColor.withAlphaComponent(active ? 0.12 : 0.09).setFill()
      NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill()
    }
    let color: NSColor = active ? .controlAccentColor : .secondaryLabelColor
    let conf = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
      .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
      .withSymbolConfiguration(conf) else { return }
    let s = image.size
    image.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2,
                          width: s.width, height: s.height))
  }
}

final class TopBarView: NSVisualEffectView {
  var onSelect: ((ServiceKind) -> Void)?
  var onPrivacy: (() -> Void)?
  var onSettings: (() -> Void)?

  private let waTab = TabButton(kind: .whatsapp)
  private let wbTab = TabButton(kind: .whatsappBusiness)
  private let tgTab = TabButton(kind: .telegram)
  private let privacy = BarIconButton(symbol: "eye")
  private let gear = BarIconButton(symbol: "gearshape")
  private let line = Hairline()

  init() {
    super.init(frame: .zero)
    material = .headerView
    blendingMode = .behindWindow
    state = .active

    addSubview(waTab)
    addSubview(wbTab)
    addSubview(tgTab)
    addSubview(privacy)
    addSubview(gear)
    addSubview(line)

    privacy.toolTip = "Samarkan isi pesan"
    gear.toolTip = "Pengaturan  ⌘,"

    waTab.onClick = { [weak self] in self?.onSelect?(.whatsapp) }
    wbTab.onClick = { [weak self] in self?.onSelect?(.whatsappBusiness) }
    tgTab.onClick = { [weak self] in self?.onSelect?(.telegram) }
    privacy.onClick = { [weak self] in self?.onPrivacy?() }
    gear.onClick = { [weak self] in self?.onSettings?() }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) tidak dipakai") }

  func setActive(_ kind: ServiceKind) {
    waTab.active = kind == .whatsapp
    wbTab.active = kind == .whatsappBusiness
    tgTab.active = kind == .telegram
  }

  func setBadge(_ count: Int, for kind: ServiceKind) {
    switch kind {
    case .whatsapp: waTab.badge = count
    case .whatsappBusiness: wbTab.badge = count
    case .telegram: tgTab.badge = count
    }
  }

  func setPrivacy(_ on: Bool) {
    privacy.symbol = on ? "eye.slash.fill" : "eye"
    privacy.active = on
  }

  // Seluruh bilah menggeser jendela; tombol-tombolnya menangkap klik sendiri.
  override func mouseDown(with event: NSEvent) {
    if event.clickCount >= 2 {
      window?.performZoom(nil)
    } else {
      window?.performDrag(with: event)
    }
  }

  override func layout() {
    super.layout()
    let height: CGFloat = 32
    let y = (bounds.height - height) / 2
    var x: CGFloat = 88
    for tab in [waTab, wbTab, tgTab] {
      let width = tab.intrinsicContentSize.width
      tab.frame = NSRect(x: x, y: y, width: width, height: height)
      x += width + 6
    }

    let iconY = (bounds.height - 30) / 2
    gear.frame = NSRect(x: bounds.width - 16 - 30, y: iconY, width: 30, height: 30)
    privacy.frame = NSRect(x: gear.frame.minX - 38, y: iconY, width: 30, height: 30)
    line.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
  }
}

// Garis pemisah bawah bilah; ikut berubah warna saat tema berganti.
final class Hairline: NSView {
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.separatorColor.setFill()
    bounds.fill()
  }
}
