// Kunci aplikasi: PIN (PBKDF2-HMAC-SHA256), opsional Touch ID, dan layar kunci.

import AppKit
import CommonCrypto
import LocalAuthentication

enum Pin {
  static let rounds: UInt32 = 210_000
  static let keyLength = 32
  private static let saltLength = 16

  static func derive(_ pin: String, salt: Data) -> Data? {
    var out = [UInt8](repeating: 0, count: keyLength)
    let bytes = Array(pin.utf8)
    let status = salt.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int32 in
      guard let saltBase = raw.bindMemory(to: UInt8.self).baseAddress else { return Int32(kCCParamError) }
      return bytes.withUnsafeBufferPointer { (pb: UnsafeBufferPointer<UInt8>) -> Int32 in
        guard let base = pb.baseAddress else { return Int32(kCCParamError) }
        return CCKeyDerivationPBKDF(
          CCPBKDFAlgorithm(kCCPBKDF2),
          base.withMemoryRebound(to: Int8.self, capacity: bytes.count) { $0 },
          bytes.count,
          saltBase, salt.count,
          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
          rounds, &out, out.count)
      }
    }
    guard status == kCCSuccess else { return nil }
    return Data(out)
  }

  // Menghasilkan (hash, salt) hex untuk disimpan di config.
  static func make(_ pin: String) -> (hash: String, salt: String)? {
    let salt = Data((0..<saltLength).map { _ in UInt8.random(in: 0...255) })
    guard let key = derive(pin, salt: salt) else { return nil }
    return (hex(key), hex(salt))
  }

  static func verify(_ pin: String, hash: String, salt: String) -> Bool {
    guard let saltData = unhex(salt), let expected = unhex(hash),
          let actual = derive(pin, salt: saltData), actual.count == expected.count else { return false }
    // Waktu tetap: jangan berhenti di byte pertama yang beda.
    var diff: UInt8 = 0
    for (a, b) in zip(actual, expected) { diff |= a ^ b }
    return diff == 0
  }

  static func isDigits(_ pin: String) -> Bool {
    (4...8).contains(pin.count) && pin.allSatisfy { $0.isNumber }
  }

  // ---- Touch ID ----------------------------------------------------------
  static func biometricAvailable() -> Bool {
    LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
  }

  static func touchID(reason: String, completion: @escaping (Bool) -> Void) {
    let ctx = LAContext()
    guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
      DispatchQueue.main.async { completion(false) }
      return
    }
    ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, err in
      if let err = err { dlog("touch id: \(err.localizedDescription)") }
      DispatchQueue.main.async { completion(ok) }
    }
  }

  // ---- dialog "buat PIN" -------------------------------------------------
  static func askCurrent() -> String? {
    ask("PIN saat ini", "Masukkan PIN yang sedang aktif untuk menggantinya.")
  }

  // Dua langkah: masukkan PIN, lalu ulangi. Nil dibatalkan.
  static func askNewPin() -> String? {
    guard var first = ask("Buat PIN", "4–8 angka. PIN ini dipakai untuk membuka TwinChat.") else {
      return nil
    }
    while !isDigits(first) {
      guard let again = ask("PIN tidak sah", "PIN harus 4–8 angka.") else { return nil }
      first = again
    }
    while true {
      guard let second = ask("Ulangi PIN", "Ketik PIN yang sama sekali lagi.") else { return nil }
      if second == first { return first }
      guard let retry = ask("PIN tidak sama", "Coba lagi.") else { return nil }
      first = isDigits(retry) ? retry : first
    }
  }

  private static func ask(_ title: String, _ message: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "Lanjut")
    alert.addButton(withTitle: "Batal")

    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    field.placeholderString = "PIN"
    field.font = .systemFont(ofSize: 13)
    alert.accessoryView = field

    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }

  // ---- uji cepat: TWINCHAT_SELFTEST=1 ------------------------------------
  static func selfTest() -> Bool {
    guard let made = make("1234") else {
      print("gagal membuat hash")
      return false
    }
    let ok = verify("1234", hash: made.hash, salt: made.salt)
    let wrong = verify("4321", hash: made.hash, salt: made.salt)
    let partial = verify("123", hash: made.hash, salt: made.salt)
    print("hash=\(made.hash.prefix(16))… verify=\(ok) wrong=\(wrong) short=\(partial)")
    return ok && !wrong && !partial
  }

  private static func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
  }

  private static func unhex(_ text: String) -> Data? {
    guard text.count % 2 == 0 else { return nil }
    var data = Data()
    var i = text.startIndex
    while i < text.endIndex {
      let j = text.index(i, offsetBy: 2)
      guard let byte = UInt8(text[i..<j], radix: 16) else { return nil }
      data.append(byte)
      i = j
    }
    return data
  }
}

// Layar kunci yang menutup seluruh jendela.
final class LockView: NSVisualEffectView {
  var onSubmit: ((String) -> String?)?
  var onUseBiometric: (() -> Void)?

  private let field = NSSecureTextField()
  private let errorLabel = NSTextField(labelWithString: "")

  init(biometric: Bool) {
    super.init(frame: .zero)
    material = .windowBackground
    blendingMode = .behindWindow
    state = .active

    let icon = NSImageView()
    let conf = NSImage.SymbolConfiguration(pointSize: 42, weight: .regular)
      .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.secondaryLabelColor]))
    icon.image = NSImage(systemSymbolName: "lock.shield.fill", accessibilityDescription: nil)?
      .withSymbolConfiguration(conf)
    icon.imageScaling = .scaleNone

    let title = NSTextField(labelWithString: "TwinChat terkunci")
    title.font = .systemFont(ofSize: 17, weight: .semibold)
    title.alignment = .center

    let hint = NSTextField(labelWithString: "Masukkan PIN untuk membuka")
    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .secondaryLabelColor
    hint.alignment = .center

    field.placeholderString = "PIN"
    field.font = .systemFont(ofSize: 14)
    field.alignment = .center
    field.target = self
    field.action = #selector(submit)

    errorLabel.font = .systemFont(ofSize: 11)
    errorLabel.textColor = .systemRed
    errorLabel.alignment = .center
    errorLabel.isHidden = true

    let open = NSButton(title: "Buka", target: self, action: #selector(submit))
    open.bezelStyle = .rounded
    open.keyEquivalent = "\r"

    var views: [NSView] = [icon, title, hint]
    views.append(field)
    views.append(errorLabel)

    let row = NSStackView(views: [])
    row.orientation = .horizontal
    row.spacing = 8
    row.addArrangedSubview(open)

    if biometric {
      let touch = NSButton(title: "Touch ID", target: self, action: #selector(useBiometric))
      touch.bezelStyle = .rounded
      row.addArrangedSubview(touch)
    }
    views.append(row)

    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 10
    stack.setCustomSpacing(4, after: icon)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    field.translatesAutoresizingMaskIntoConstraints = false
    field.widthAnchor.constraint(equalToConstant: 190).isActive = true
    field.heightAnchor.constraint(equalToConstant: 26).isActive = true

    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor)
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) tidak dipakai") }

  func focus() {
    window?.makeFirstResponder(field)
  }

  func show(_ message: String?) {
    errorLabel.stringValue = message ?? ""
    errorLabel.isHidden = (message ?? "").isEmpty
    if message != nil {
      field.stringValue = ""
      window?.makeFirstResponder(field)
    }
  }

  @objc private func submit() {
    let pin = field.stringValue
    if let problem = onSubmit?(pin) {
      show(problem)
    } else {
      show(nil)
      field.stringValue = ""
    }
  }

  @objc private func useBiometric() {
    onUseBiometric?()
  }
}
