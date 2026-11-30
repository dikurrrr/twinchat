// Ikon aplikasi: kotak membulat dengan gradien WhatsApp->Telegram dan dua
// gelembung chat. Dipanggil build.sh, tidak dipakai saat aplikasi berjalan.

import AppKit

let side = 1024
let space = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: side, height: side,
                          bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
  FileHandle.standardError.write(Data("gagal membuat konteks\n".utf8))
  exit(1)
}

ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
ctx.setAllowsAntialiasing(true)

// Kotak ikon macOS: 824 x 824 di tengah, sudut membulat.
let inset: CGFloat = 100
let box = CGRect(x: inset, y: inset,
                 width: CGFloat(side) - inset * 2, height: CGFloat(side) - inset * 2)
let shape = CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.addPath(shape)
ctx.clip()

let green = CGColor(srgbRed: 0.145, green: 0.827, blue: 0.400, alpha: 1)
let blue = CGColor(srgbRed: 0.165, green: 0.671, blue: 0.933, alpha: 1)
if let gradient = CGGradient(colorsSpace: space, colors: [green, blue] as CFArray, locations: [0, 1]) {
  ctx.drawLinearGradient(gradient,
                         start: CGPoint(x: box.minX, y: box.maxY),
                         end: CGPoint(x: box.maxX, y: box.minY),
                         options: [])
}
ctx.restoreGState()

func bubble(_ rect: CGRect, alpha: CGFloat) {
  ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha))
  ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2,
                     cornerHeight: rect.height / 2, transform: nil))
  ctx.fillPath()
}

// Gelembung belakang (WhatsApp), lalu depan (Telegram) sedikit tembus.
bubble(CGRect(x: 226, y: 536, width: 372, height: 236), alpha: 0.95)
bubble(CGRect(x: 430, y: 268, width: 372, height: 236), alpha: 0.82)

// Tiga titik di gelembung depan.
ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.60, blue: 0.78, alpha: 0.9))
for i in 0..<3 {
  let x = 536 + CGFloat(i) * 68
  ctx.fillEllipse(in: CGRect(x: x, y: 370, width: 34, height: 34))
}

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
let target = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
try! png.write(to: URL(fileURLWithPath: target))
print("ikon: \(target)")
