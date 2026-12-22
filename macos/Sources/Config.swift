// Pengaturan TwinChat: satu file JSON di Application Support, plus log debug.

import Foundation

let env = ProcessInfo.processInfo.environment
let debugOn = !(env["TWINCHAT_DEBUG"] ?? "").isEmpty

// TWINCHAT_DATA memindahkan config dan log ke folder lain (untuk uji coba).
let dataDir: URL = {
  if let p = env["TWINCHAT_DATA"], !p.isEmpty {
    return URL(fileURLWithPath: p, isDirectory: true)
  }
  let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  return base.appendingPathComponent("TwinChat", isDirectory: true)
}()

func dlog(_ line: String) {
  guard debugOn else { return }
  let f = DateFormatter()
  f.dateFormat = "HH:mm:ss.SSS"
  let text = f.string(from: Date()) + "  " + line + "\n"
  guard let data = text.data(using: .utf8) else { return }
  FileHandle.standardError.write(data)
  try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
  let url = dataDir.appendingPathComponent("debug.log")
  if let h = try? FileHandle(forWritingTo: url) {
    h.seekToEndOfFile()
    h.write(data)
    h.closeFile()
  } else {
    try? data.write(to: url)
  }
}

let BLUR_KEYS = ["blurMessages", "blurPreviews", "blurNames", "blurPhotos", "blurMedia"]

final class Config {
  static let shared = Config()

  var active = "wa"          // wa | wb | tg
  var theme = "system"       // light | dark | system
  var zoomWa = 100           // 50...200 (%)
  var zoomWb = 100
  var zoomTg = 100
  var telegram = "a"         // a | k (Telegram Web)
  var notifyWa = true
  var notifyWb = true
  var notifyTg = true
  var badge = true           // angka unread di ikon Dock
  var blur: [String: Bool] = [:]
  var closeBehavior = "keep" // keep | quit (tombol merah)
  var autoCheckUpdates = true
  var memorySaver = false    // tutup tab tersembunyi setelah 5 menit
  var lastSeenVersion = ""   // versi yang catatan "Apa yang baru"-nya sudah ditutup

  // Kunci aplikasi (lihat Lock.swift).
  var lockEnabled = false
  var lockHash = ""          // PBKDF2-HMAC-SHA256 dari PIN, hex
  var lockSalt = ""          // hex
  var lockBiometric = false
  var lockAfter = 5          // menit di latar belakang; 0 = hanya saat mulai

  private var raw: [String: Any] = [:]
  private let file = dataDir.appendingPathComponent("config.json")

  private init() {
    for k in BLUR_KEYS { blur[k] = false }
    load()
  }

  private func load() {
    guard var data = try? Data(contentsOf: file) else { return }
    if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      dlog("config: bukan JSON yang sah, memakai bawaan")
      return
    }
    raw = obj

    func text(_ k: String, _ allowed: [String], _ fallback: String) -> String {
      if let v = obj[k] as? String, allowed.contains(v) { return v }
      return fallback
    }
    func flag(_ k: String, _ fallback: Bool) -> Bool {
      (obj[k] as? NSNumber)?.boolValue ?? fallback
    }
    func percent(_ k: String) -> Int {
      guard let v = (obj[k] as? NSNumber)?.doubleValue, v >= 50, v <= 200 else { return 100 }
      return Int(v.rounded())
    }

    active = text("active", ["wa", "wb", "tg"], "wa")
    theme = text("theme", ["light", "dark", "system"], "system")
    zoomWa = percent("zoomWa")
    zoomWb = percent("zoomWb")
    zoomTg = percent("zoomTg")
    telegram = text("telegram", ["a", "k"], "a")
    notifyWa = flag("notifyWa", true)
    notifyWb = flag("notifyWb", true)
    notifyTg = flag("notifyTg", true)
    badge = flag("badge", true)
    for k in BLUR_KEYS { blur[k] = flag(k, false) }
    closeBehavior = text("closeBehavior", ["keep", "quit"], "keep")
    autoCheckUpdates = flag("autoCheckUpdates", true)
    memorySaver = flag("memorySaver", false)
    lastSeenVersion = obj["lastSeenVersion"] as? String ?? ""

    lockEnabled = flag("lockEnabled", false)
    lockHash = obj["lockHash"] as? String ?? ""
    lockSalt = obj["lockSalt"] as? String ?? ""
    lockBiometric = flag("lockBiometric", false)
    lockAfter = (obj["lockAfter"] as? NSNumber)?.intValue ?? 5
    if ![0, 1, 5, 15].contains(lockAfter) { lockAfter = 5 }
    // Tanpa hash, tidak ada PIN: kunci tidak mungkin dibuka, jadi dimatikan.
    if lockEnabled && (lockHash.isEmpty || lockSalt.isEmpty) { lockEnabled = false }
  }

  func save() {
    var d = raw // kunci dari versi lain tidak dibuang
    d["active"] = active
    d["theme"] = theme
    d["zoomWa"] = zoomWa
    d["zoomWb"] = zoomWb
    d["zoomTg"] = zoomTg
    d["telegram"] = telegram
    d["notifyWa"] = notifyWa
    d["notifyWb"] = notifyWb
    d["notifyTg"] = notifyTg
    d["badge"] = badge
    for k in BLUR_KEYS { d[k] = blur[k] ?? false }
    d["closeBehavior"] = closeBehavior
    d["autoCheckUpdates"] = autoCheckUpdates
    d["memorySaver"] = memorySaver
    d["lastSeenVersion"] = lastSeenVersion
    d["lockEnabled"] = lockEnabled
    d["lockHash"] = lockHash
    d["lockSalt"] = lockSalt
    d["lockBiometric"] = lockBiometric
    d["lockAfter"] = lockAfter
    do {
      try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dataDir.path)
      let data = try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys])
      try data.write(to: file, options: .atomic)
      try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    } catch {
      dlog("config: gagal menyimpan \(error.localizedDescription)")
    }
  }

  var anyBlur: Bool { BLUR_KEYS.contains { blur[$0] == true } }

  func setAllBlur(_ on: Bool) {
    for k in BLUR_KEYS { blur[k] = on }
  }

  func zoom(for id: String) -> Int {
    switch id {
    case "wa": return zoomWa
    case "wb": return zoomWb
    default: return zoomTg
    }
  }

  func setZoom(_ value: Int, for id: String) {
    let v = min(200, max(50, value))
    switch id {
    case "wa": zoomWa = v
    case "wb": zoomWb = v
    default: zoomTg = v
    }
  }

  func notifications(on id: String) -> Bool {
    switch id {
    case "wa": return notifyWa
    case "wb": return notifyWb
    default: return notifyTg
    }
  }

  func setNotifications(_ on: Bool, for id: String) {
    switch id {
    case "wa": notifyWa = on
    case "wb": notifyWb = on
    default: notifyTg = on
    }
  }
}

// Nilai Swift -> teks JSON, untuk disisipkan ke JavaScript.
func jsonString(_ value: Any) -> String {
  guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
        let text = String(data: data, encoding: .utf8) else { return "null" }
  return text
}

func parseJSON(_ text: String) -> [String: Any]? {
  guard let data = text.data(using: .utf8) else { return nil }
  return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}
