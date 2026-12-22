// Sheet "Apa yang baru" yang tampil sekali setelah versi aplikasi berubah.

import AppKit

struct WhatsNewItem {
  let symbol: String
  let title: String
  let body: String
}

enum WhatsNew {
  // Entri dicocokkan dengan versi di Info.plist. Versi tanpa entri tidak
  // menampilkan sheet sampai catatannya ditambahkan di sini.
  private static let notes: [String: [WhatsNewItem]] = [
    "0.5.0": [
      WhatsNewItem(symbol: "sparkles",
                   title: "Apa yang baru di dalam app",
                   body: "Catatan rilis singkat muncul sekali setelah update. Buka lagi kapan saja lewat menu TwinChat → Apa yang Baru… atau Pengaturan → Pembaruan."),
      WhatsNewItem(symbol: "bolt.fill",
                   title: "Lebih hemat baterai dan memori",
                   body: "Tab tersembunyi di-throttle WebKit, dan opsi Hemat memori menutupnya setelah 5 menit. Sesi login tetap tersimpan."),
      WhatsNewItem(symbol: "gauge.with.dots.needle.33percent",
                   title: "Peringatan memori lebih sopan",
                   body: "Peringatan memori hanya menutup tab tersembunyi kalau Hemat memori aktif. Kondisi kritis tetap ditangani.")
    ],
    "0.4.1": [
      WhatsNewItem(symbol: "bolt.fill",
                   title: "Tab tersembunyi lebih hemat daya",
                   body: "Tab yang tidak aktif dilepas dan di-throttle WebKit. Pindah tab tetap instan dan notifikasi tetap jalan."),
      WhatsNewItem(symbol: "memorychip",
                   title: "Hemat memori opsional",
                   body: "Aktifkan di Pengaturan → Umum untuk menutup tab tersembunyi setelah 5 menit. Sesi login tetap tersimpan."),
      WhatsNewItem(symbol: "gauge.with.dots.needle.33percent",
                   title: "Peringatan memori lebih sopan",
                   body: "Saat macOS memberi peringatan memori, tab tersembunyi hanya ditutup kalau Hemat memori aktif. Kondisi kritis tetap ditangani.")
    ]
  ]

  static var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }

  static func items(for version: String) -> [WhatsNewItem] {
    notes[version] ?? []
  }
}

final class WhatsNewSheet: NSObject {
  let window: NSWindow
  private let releaseURL: URL
  var onClose: (() -> Void)?

  init(version: String, items: [WhatsNewItem]) {
    releaseURL = URL(string: "https://github.com/dikurrrr/twinchat/releases/tag/v\(version)")!
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 240),
                      styleMask: [.titled], backing: .buffered, defer: false)
    super.init()
    window.title = "Apa yang baru"
    window.isReleasedWhenClosed = false
    build(version: version, items: items)
  }

  func present(in parent: NSWindow) {
    parent.beginSheet(window) { [weak self] _ in
      self?.onClose?()
    }
  }

  @objc private func close() {
    if let parent = window.sheetParent {
      parent.endSheet(window)
    } else {
      window.close()
    }
  }

  @objc private func openRelease() {
    NSWorkspace.shared.open(releaseURL)
  }

  private func build(version: String, items: [WhatsNewItem]) {
    let width: CGFloat = 460
    let contentWidth = width - 48
    let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 240))
    window.contentView = root

    let title = NSTextField(labelWithString: "Apa yang baru di TwinChat")
    title.font = .systemFont(ofSize: 17, weight: .semibold)
    let subtitle = NSTextField(labelWithString: "Versi \(version)")
    subtitle.font = .systemFont(ofSize: 12)
    subtitle.textColor = .secondaryLabelColor
    let header = NSStackView(views: [title, subtitle])
    header.orientation = .vertical
    header.alignment = .leading
    header.spacing = 3

    let card = makeCard(items: items, width: contentWidth)

    let release = NSButton(title: "Catatan rilis lengkap di GitHub", target: self, action: #selector(openRelease))
    release.isBordered = false
    release.font = .systemFont(ofSize: 11)
    release.contentTintColor = .linkColor
    let ok = NSButton(title: "Oke, mengerti", target: self, action: #selector(close))
    ok.bezelStyle = .rounded
    ok.keyEquivalent = "\r"
    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let footer = NSStackView(views: [release, spacer, ok])
    footer.orientation = .horizontal
    footer.alignment = .centerY
    footer.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

    let stack = NSStackView(views: [header, card, footer])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
      stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 22)
    ])
    root.layoutSubtreeIfNeeded()
    let height = stack.fittingSize.height + 42
    window.setContentSize(NSSize(width: width, height: height))
  }

  private func makeCard(items: [WhatsNewItem], width: CGFloat) -> NSView {
    let inner = NSStackView()
    inner.orientation = .vertical
    inner.alignment = .leading
    inner.spacing = 0
    for (index, item) in items.enumerated() {
      let icon = NSImageView()
      icon.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
      icon.contentTintColor = .controlAccentColor
      icon.imageScaling = .scaleProportionallyDown
      icon.setContentHuggingPriority(.required, for: .horizontal)
      icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
      icon.heightAnchor.constraint(equalToConstant: 22).isActive = true

      let heading = NSTextField(labelWithString: item.title)
      heading.font = .systemFont(ofSize: 13, weight: .semibold)
      let body = NSTextField(labelWithString: item.body)
      body.font = .systemFont(ofSize: 12)
      body.textColor = .secondaryLabelColor
      body.lineBreakMode = .byWordWrapping
      body.maximumNumberOfLines = 0
      body.preferredMaxLayoutWidth = width - 76
      let text = NSStackView(views: [heading, body])
      text.orientation = .vertical
      text.alignment = .leading
      text.spacing = 2

      let row = NSStackView(views: [icon, text])
      row.orientation = .horizontal
      row.alignment = .top
      row.spacing = 12
      row.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
      row.widthAnchor.constraint(equalToConstant: width).isActive = true
      inner.addArrangedSubview(row)
      if index < items.count - 1 {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        inner.addArrangedSubview(line)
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
    box.widthAnchor.constraint(equalToConstant: width).isActive = true
    return box
  }
}
