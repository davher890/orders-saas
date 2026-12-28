// Draws the app icon in every size for the web, iOS and Android: a corner of a QR code with a
// serving dome inside. After changing it, change ic_launcher_foreground.xml of Android too.
//
// Usage: swift scripts/make-icons.swift     (macOS, from the root of the repository)
import AppKit

// Same colours as app/lib/shared/theme.dart.
let vermouth = CGColor(srgbRed: 0x8C / 255, green: 0x2F / 255, blue: 0x1B / 255, alpha: 1)
let cream = CGColor(srgbRed: 0xFB / 255, green: 0xF4 / 255, blue: 0xE9 / 255, alpha: 1)
let gold = CGColor(srgbRed: 0xD9 / 255, green: 0xA4 / 255, blue: 0x41 / 255, alpha: 1)

/// `scale` is that of the drawing. At 1 it fits in the circle that Android and iOS never cut.
func write(_ path: String, size: Int, scale: CGFloat, rounded: Bool) {
  // iOS rejects icons with transparency.
  let alpha: CGImageAlphaInfo = rounded ? .premultipliedLast : .noneSkipLast
  let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
  // On a grid of 512, with y downwards.
  context.translateBy(x: 0, y: CGFloat(size))
  context.scaleBy(x: CGFloat(size) / 512, y: -CGFloat(size) / 512)

  let square = CGRect(x: 0, y: 0, width: 512, height: 512)
  context.setFillColor(vermouth)
  if rounded {
    context.addPath(CGPath(roundedRect: square, cornerWidth: 112, cornerHeight: 112, transform: nil))
    context.fillPath()
  } else {
    context.fill(square)
  }

  context.translateBy(x: 256, y: 256)
  context.scaleBy(x: scale, y: scale)
  context.translateBy(x: -256, y: -256)
  context.setStrokeColor(cream)
  context.setLineWidth(32)
  context.addPath(
    CGPath(
      roundedRect: CGRect(x: 122, y: 122, width: 268, height: 268), cornerWidth: 60,
      cornerHeight: 60, transform: nil))
  context.strokePath()

  context.setFillColor(gold)
  context.fillEllipse(in: CGRect(x: 241, y: 185, width: 30, height: 30))
  context.move(to: CGPoint(x: 182, y: 286))
  context.addArc(
    center: CGPoint(x: 256, y: 286), radius: 74, startAngle: .pi, endAngle: 0, clockwise: false)
  context.closePath()
  context.fillPath()
  context.addPath(
    CGPath(
      roundedRect: CGRect(x: 170, y: 300, width: 172, height: 22), cornerWidth: 11,
      cornerHeight: 11, transform: nil))
  context.fillPath()

  let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
  try! png.write(to: URL(fileURLWithPath: path))
}

write("app/web/favicon.png", size: 64, scale: 1.4, rounded: true)
for size in [192, 512] {
  write("app/web/icons/Icon-\(size).png", size: size, scale: 1.2, rounded: true)
  write("app/web/icons/Icon-maskable-\(size).png", size: size, scale: 1, rounded: false)
}
write("app/web/icons/apple-touch-icon.png", size: 180, scale: 1.2, rounded: false)

for (density, size) in ["mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192] {
  write(
    "app/android/app/src/main/res/mipmap-\(density)/ic_launcher.png", size: size, scale: 1.2,
    rounded: true)
}

let ios = "app/ios/Runner/Assets.xcassets/AppIcon.appiconset"
let contents = try! JSONSerialization.jsonObject(
  with: Data(contentsOf: URL(fileURLWithPath: "\(ios)/Contents.json"))) as! [String: Any]
for image in contents["images"] as! [[String: String]] {
  let points = Double(image["size"]!.split(separator: "x")[0])!
  let size = Int(points * Double(image["scale"]!.dropLast())!)
  write("\(ios)/\(image["filename"]!)", size: size, scale: 1.2, rounded: false)
}
