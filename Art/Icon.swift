import AppKit

@main
struct Icon {
  static func main() throws {
    let size = 1024
    let c = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let box = CGRect(x: 64, y: 64, width: 896, height: 896)
    let tile = CGPath(roundedRect: box, cornerWidth: 207, cornerHeight: 207, transform: nil)
    func colour(_ hex: Int) -> CGColor {
      CGColor(
        srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
        blue: Double(hex & 255) / 255, alpha: 1)
    }
    c.addPath(tile)
    c.clip()
    let gradient = CGGradient(
      colorsSpace: nil, colors: [colour(0x453166), colour(0xe97081), colour(0xffb074)] as CFArray,
      locations: [0, 0.56, 1])!
    c.drawLinearGradient(
      gradient, start: CGPoint(x: 512, y: 960), end: CGPoint(x: 512, y: 378),
      options: [.drawsAfterEndLocation])
    c.setFillColor(colour(0xffefbc))
    c.fillEllipse(in: CGRect(x: 346, y: 326, width: 332, height: 332))
    func ridge(_ pts: [CGPoint], _ col: Int) {
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: 0))
      c.addLines(between: pts)
      c.addLine(to: CGPoint(x: 1024, y: 0))
      c.closePath()
      c.setFillColor(colour(col))
      c.fillPath()
    }
    ridge(
      [
        CGPoint(x: 0, y: 526), CGPoint(x: 330, y: 394), CGPoint(x: 752, y: 585),
        CGPoint(x: 1050, y: 436),
      ], 0x784071)
    ridge(
      [
        CGPoint(x: 0, y: 553), CGPoint(x: 184, y: 621), CGPoint(x: 680, y: 312),
        CGPoint(x: 1050, y: 511),
      ], 0x3f285d)
    ridge(
      [
        CGPoint(x: 0, y: 296), CGPoint(x: 410, y: 426), CGPoint(x: 606, y: 345),
        CGPoint(x: 1024, y: 413),
      ], 0x201b42)
    c.move(to: CGPoint(x: 565, y: 404))
    c.addCurve(
      to: CGPoint(x: 248, y: 54), control1: CGPoint(x: 32, y: 217),
      control2: CGPoint(x: 1093, y: 357))
    c.addLine(to: CGPoint(x: 626, y: 54))
    c.addCurve(
      to: CGPoint(x: 565, y: 404), control1: CGPoint(x: 952, y: 390),
      control2: CGPoint(x: 134, y: 222))
    c.setFillColor(colour(0xffdbb5))
    c.fillPath()
    c.addPath(tile)
    c.setStrokeColor(CGColor(gray: 1, alpha: 0.23))
    c.setLineWidth(10)
    c.strokePath()
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
      .write(to: URL(fileURLWithPath: "build/icon.png"))
  }
}
