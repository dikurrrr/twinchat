// Satu layanan = satu WKWebView yang tetap hidup selama aplikasi berjalan.

import AppKit
import WebKit

enum ServiceKind: String, CaseIterable {
  case whatsapp = "wa"
  case whatsappBusiness = "wb"
  case telegram = "tg"

  // Setiap layanan punya penyimpanan WebKit sendiri: akun WhatsApp pribadi
  // dan bisnis bisa login bersamaan. UUID tetap agar sesi bertahan setelah
  // aplikasi ditutup.
  var dataStoreID: UUID {
    switch self {
    case .whatsapp: return UUID(uuidString: "A1B2C3D4-0000-4000-8000-000000000001")!
    case .whatsappBusiness: return UUID(uuidString: "A1B2C3D4-0000-4000-8000-000000000002")!
    case .telegram: return UUID(uuidString: "A1B2C3D4-0000-4000-8000-000000000003")!
    }
  }

  var title: String {
    switch self {
    case .whatsapp: return "WhatsApp"
    case .whatsappBusiness: return "WhatsApp Business"
    case .telegram: return "Telegram"
    }
  }

  var symbol: String {
    switch self {
    case .whatsapp: return "message.fill"
    case .whatsappBusiness: return "briefcase.fill"
    case .telegram: return "paperplane.fill"
    }
  }

  // Pintasan pindah tab, mengikuti urutan tab di bilah atas.
  var shortcutKey: String {
    switch self {
    case .whatsapp: return "1"
    case .whatsappBusiness: return "2"
    case .telegram: return "3"
    }
  }

  var tint: NSColor {
    switch self {
    case .whatsapp: return NSColor(srgbRed: 0.145, green: 0.827, blue: 0.400, alpha: 1)
    case .whatsappBusiness: return NSColor(srgbRed: 0.063, green: 0.545, blue: 0.486, alpha: 1)
    case .telegram: return NSColor(srgbRed: 0.165, green: 0.671, blue: 0.933, alpha: 1)
    }
  }

  var url: URL {
    switch self {
    case .whatsapp, .whatsappBusiness:
      // WhatsApp Business Web memakai situs yang sama; bedanya ada pada sesi login.
      return URL(string: "https://web.whatsapp.com/")!
    case .telegram:
      let variant = Config.shared.telegram == "k" ? "k" : "a"
      return URL(string: "https://web.telegram.org/\(variant)/")!
    }
  }
}

final class Service {
  let kind: ServiceKind
  var view: WKWebView!
  var unread = 0
  var loaded = false
  var titleObs: NSKeyValueObservation?

  init(_ kind: ServiceKind) {
    self.kind = kind
  }

  var id: String { kind.rawValue }

  func reload() {
    if !loaded || view.url == nil {
      openHome()
    } else {
      view.reload()
    }
  }

  func openHome() {
    loaded = true
    view.load(URLRequest(url: kind.url))
  }

  // Lepas DOM, gambar, dan WebSocket sampai tab dipilih lagi. Sesi tetap ada
  // karena cookie dan storage tersimpan di data store milik layanan.
  func unload() {
    guard loaded else { return }
    loaded = false
    unread = 0
    view.stopLoading()
    view.load(URLRequest(url: URL(string: "about:blank")!))
  }
}

// Safari-like UA: WhatsApp Web menolak UA bawaan WKWebView.
enum UserAgent {
  static var string: String {
    let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    var safari = "\(major).0"
    if major <= 12 {
      safari = "15.6"
    } else if major < 26 {
      safari = "\(major + 3).6"
    }
    return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safari) Safari/605.1.15"
  }
}

// Jendela terpisah untuk "buka di jendela baru" (jendela panggilan WhatsApp).
final class PopupWindow: NSWindow, NSWindowDelegate {
  var onClose: (() -> Void)?

  func windowWillClose(_ notification: Notification) {
    onClose?()
  }
}
