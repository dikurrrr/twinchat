// Pemeriksa dan pemasang pembaruan dari GitHub Releases (repo publik).
// Dipakai saat aplikasi dibuka dan lewat tombol "Periksa Pembaruan".

import AppKit
import CryptoKit
import Foundation

struct ReleaseAsset {
  let name: String
  let url: URL
}

struct ReleaseInfo {
  let tag: String
  let assets: [ReleaseAsset]
}

enum UpdaterError: LocalizedError {
  case badResponse
  case assetNotFound
  case checksumMissing
  case checksumMismatch
  case signFailed
  case unzipFailed(String)

  var errorDescription: String? {
    switch self {
    case .badResponse: return "Respons GitHub tidak sah."
    case .assetNotFound: return "File pembaruan tidak ditemukan di release."
    case .checksumMissing: return "Checksum pembaruan tidak ditemukan atau tidak cocok."
    case .checksumMismatch: return "Checksum file pembaruan tidak cocok. Unduhan dibatalkan."
    case .signFailed: return "Gagal menandatangani ulang aplikasi pembaruan."
    case .unzipFailed(let detail): return "Gagal membuka arsip: \(detail)"
    }
  }
}

enum Updater {
  static let repo = "dikurrrr/twinchat"
  static let appAsset = "TwinChat-macOS-universal.zip"
  static let checksumAsset = "checksums.txt"

  static var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
  }

  private static let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!

  static func check(completion: @escaping (Result<ReleaseInfo?, Error>) -> Void) {
    var request = URLRequest(url: apiURL)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue("TwinChat/\(currentVersion)", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: request) { data, response, error in
      if let error { completion(.failure(error)); return }
      guard let data,
            let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tag = obj["tag_name"] as? String else {
        completion(.failure(UpdaterError.badResponse))
        return
      }
      let assets = (obj["assets"] as? [[String: Any]] ?? []).compactMap { item -> ReleaseAsset? in
        guard let name = item["name"] as? String,
              let urlString = item["browser_download_url"] as? String,
              let url = URL(string: urlString) else { return nil }
        return ReleaseAsset(name: name, url: url)
      }
      completion(.success(ReleaseInfo(tag: tag, assets: assets)))
    }.resume()
  }

  static func isNewer(_ tag: String) -> Bool {
    let a = numbers(tag)
    let b = numbers(currentVersion)
    for i in 0..<max(a.count, b.count) {
      let x = i < a.count ? a[i] : 0
      let y = i < b.count ? b[i] : 0
      if x != y { return x > y }
    }
    return false
  }

  private static func numbers(_ text: String) -> [Int] {
    let clean = text.replacingOccurrences(of: "v", with: "", options: .caseInsensitive)
    return clean.split(separator: ".").map { Int($0) ?? 0 }
  }

  static func downloadAndInstall(_ release: ReleaseInfo,
                                 completion: @escaping (Error?) -> Void) {
    guard let asset = release.assets.first(where: { $0.name == appAsset }) else {
      completion(UpdaterError.assetNotFound)
      return
    }
    guard let sums = release.assets.first(where: { $0.name == checksumAsset }) else {
      completion(UpdaterError.checksumMissing)
      return
    }
    URLSession.shared.dataTask(with: sums.url) { sumData, _, sumError in
      if let sumError { completion(sumError); return }
      guard let sumData, let sumText = String(data: sumData, encoding: .utf8),
            let expected = expectedHash(sumText, for: appAsset) else {
        completion(UpdaterError.checksumMissing)
        return
      }
      URLSession.shared.dataTask(with: asset.url) { data, _, error in
        if let error { completion(error); return }
        guard let data else { completion(UpdaterError.badResponse); return }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expected.lowercased() else {
          completion(UpdaterError.checksumMismatch)
          return
        }
        do {
          try install(data: data)
          let opener = Process()
          opener.launchPath = "/usr/bin/open"
          opener.arguments = ["-n", Bundle.main.bundleURL.path]
          try? opener.run()
          DispatchQueue.main.async { NSApp.terminate(nil) }
          completion(nil)
        } catch {
          completion(error)
        }
      }.resume()
    }.resume()
  }

  private static func expectedHash(_ text: String, for name: String) -> String? {
    for raw in text.split(separator: "\n") {
      let parts = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        .split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard parts.count >= 2 else { continue }
      let file = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
      if file == name { return String(parts[0]).lowercased() }
    }
    return nil
  }

  private static func install(data: Data) throws {
    let fileManager = FileManager.default
    let current = Bundle.main.bundleURL
    let parent = current.deletingLastPathComponent()
    let stage = parent.appendingPathComponent(".TwinChatUpdate-\(UUID().uuidString)",
                                              isDirectory: true)
    try fileManager.createDirectory(at: stage, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: stage) }

    let zip = stage.appendingPathComponent("update.zip")
    try data.write(to: zip)

    let task = Process()
    task.launchPath = "/usr/bin/unzip"
    task.arguments = ["-q", zip.path, "-d", stage.path]
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else {
      throw UpdaterError.unzipFailed("status \(task.terminationStatus)")
    }

    var newApp: URL?
    if let enumerator = fileManager.enumerator(at: stage, includingPropertiesForKeys: nil) {
      for case let url as URL in enumerator {
        if url.lastPathComponent == "TwinChat.app" && url.pathExtension == "app" {
          newApp = url
          break
        }
      }
    }
    guard let newApp else { throw UpdaterError.assetNotFound }

    _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])
    guard run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", newApp.path]) else {
      throw UpdaterError.signFailed
    }

    let backup = parent.appendingPathComponent("TwinChat.app.old-\(UUID().uuidString)")
    try fileManager.moveItem(at: current, to: backup)
    do {
      try fileManager.moveItem(at: newApp, to: current)
    } catch {
      try? fileManager.moveItem(at: backup, to: current)
      throw error
    }
    try? fileManager.removeItem(at: backup)
  }

  private static func run(_ path: String, _ arguments: [String]) -> Bool {
    let task = Process()
    task.launchPath = path
    task.arguments = arguments
    do { try task.run() } catch { return false }
    task.waitUntilExit()
    return task.terminationStatus == 0
  }
}
