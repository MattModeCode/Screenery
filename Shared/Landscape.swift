import AppKit
import CoreImage
import IOKit.ps
import QuartzCore

/// The desktop, gallery and saver all use the same layer tree. There is no
/// per-frame application callback. Core Animation owns the playback clock.
@MainActor
final class LandscapeView: NSView {
  private let stage = CALayer()
  private let paper = CALayer()
  private let motion = CALayer()
  private let dusk = CALayer()
  private var scene: Scene
  private var seed: UInt64 = 0
  private var playing = false
  private var economy = false
  private var visibleMotion = false
  private var resolution = 0
  private var loaded = ""
  private static var filterContext: CIContext?
  static func releasePreviews() {
    cache.removeAllObjects()
    filterContext?.clearCaches()
    filterContext = nil
  }
  private static let cache = NSCache<NSString, CGImage>()

  init(frame: NSRect, scene: Scene) {
    self.scene = scene
    super.init(frame: frame)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.masksToBounds = true
    layer?.addSublayer(stage)
    stage.bounds = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    for l in [paper, motion, dusk] {
      l.frame = stage.bounds
      stage.addSublayer(l)
    }
    dusk.backgroundColor = NSColor(srgbRed: 0.016, green: 0.043, blue: 0.19, alpha: 1).cgColor
    resize()
    refresh()
  }

  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    resize()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    resize()
  }

  private func resize() {
    let factor = max(bounds.width / 1600, bounds.height / 1000)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    stage.position = CGPoint(x: bounds.midX, y: bounds.midY)
    stage.setAffineTransform(CGAffineTransform(scaleX: factor, y: factor))
    let scale = window?.backingScaleFactor ?? 2
    resolution = factor * 1600 * scale <= 1800 ? 1800 : 3840
    loadPaper()
    CATransaction.commit()
  }

  // The nested player reuses the editor’s signed prints, even after the
  // editor exits. The independently installed saver has its own copies.
  private static var artBundle: Bundle? {
    #if SCREENERY_PLAYER
      let helper = Bundle.main.bundleURL
      return Bundle(
        url: helper.deletingLastPathComponent().deletingLastPathComponent()
          .deletingLastPathComponent())
    #else
      return Bundle(for: LandscapeView.self)
    #endif
  }

  static func image(_ kind: Int, pixels: Int, hue: Double = 0) -> CGImage? {
    let key = "\(kind)-\(pixels)-\(hue)" as NSString
    if let hit = cache.object(forKey: key) { return hit }
    guard
      let url = artBundle?.url(
        forResource: String(kind), withExtension: "jpg"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      var img = pixels >= 3840
        ? CGImageSourceCreateImageAtIndex(source, 0, nil)
        : CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true,
          ] as CFDictionary)
    else { return nil }
    if hue != 0 {
      let output = CIImage(cgImage: img).applyingFilter(
        "CIHueAdjust", parameters: [kCIInputAngleKey: -hue * .pi / 180])
      if filterContext == nil { filterContext = CIContext(options: [.cacheIntermediates: false]) }
      if let result = filterContext?.createCGImage(output, from: output.extent) { img = result }
    }
    cache.totalCostLimit = 40_000_000
    cache.setObject(img, forKey: key, cost: img.bytesPerRow * img.height)
    return img
  }

  private func loadPaper() {
    let key = "\(scene.kind)-\(scene.hue)-\(resolution)"
    guard key != loaded, resolution > 0 else { return }
    paper.contents = Self.image(scene.kind, pixels: resolution, hue: scene.hue)
    loaded = key
  }

  func update(_ next: Scene) {
    guard scene != next else { return }
    let replace =
      next.kind != scene.kind || next.weather != scene.weather || next.seed != scene.seed
      || next.intensity != scene.intensity || next.speed != scene.speed
    scene = next
    if replace { clearMotion() }
    refresh()
  }

  func play(_ active: Bool) {
    playing = active
    refresh()
  }

  func refresh() {
    let process = ProcessInfo.processInfo
    let battery =
      IOPSCopyPowerSourcesInfo().map {
        IOPSGetProvidingPowerSourceType($0.takeRetainedValue()).takeUnretainedValue() as String
          == kIOPSBatteryPowerValue
      } ?? false
    let reduced = battery || process.isLowPowerModeEnabled || process.thermalState != .nominal
    let allow =
      playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && process.thermalState.rawValue < 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    loadPaper()
    let hour = Double(Calendar.current.component(.hour, from: Date()))
    let night = scene.automatic ? min(1, max(0, (abs(hour - 13) - 4) / 4)) : scene.night
    let opacity = Float(night * 0.63)
    if scene.automatic && allow && visibleMotion && opacity != dusk.opacity {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = dusk.opacity
      fade.toValue = opacity
      fade.duration = 20
      dusk.add(fade, forKey: "sun")
    }
    dusk.opacity = opacity
    if !allow || economy != reduced { clearMotion() }
    economy = reduced
    if allow && !visibleMotion {
      visibleMotion = true
      seed = UInt64(scene.seed)
      animateLandscape()
      weather()
    }
    CATransaction.commit()
  }

  private func clearMotion() {
    motion.sublayers = nil
    dusk.removeAllAnimations()
    visibleMotion = false
  }

  func still() -> Data? {
    guard
      let context = CGContext(
        data: nil, width: Int(bounds.width), height: Int(bounds.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    layer?.render(in: context)
    guard let image = context.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  }

  private func random(_ min: Double, _ max: Double) -> Double {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return min + (max - min) * Double(seed >> 32) / 4_294_967_296
  }

  private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: 1000 - y) }

  private func shape(
    _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ colour: NSColor, soft: Bool = false
  ) -> CALayer {
    let l: CALayer
    if soft {
      let halo = CAGradientLayer()
      halo.type = .radial
      halo.colors = [colour.cgColor, colour.withAlphaComponent(0).cgColor]
      halo.startPoint = CGPoint(x: 0.5, y: 0.5)
      halo.endPoint = CGPoint(x: 1, y: 1)
      l = halo
    } else {
      l = CALayer()
      l.backgroundColor = colour.cgColor
      l.cornerRadius = min(w, h) * 0.48
    }
    l.position = point(x, y)
    l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
    motion.addSublayer(l)
    return l
  }

  private func cycle(
    _ l: CALayer, _ key: String, _ values: [Any], _ duration: Double, _ offset: Double,
    smooth: Bool = false
  ) {
    let a = CAKeyframeAnimation(keyPath: key)
    a.values = values
    if smooth { a.calculationMode = .cubic }
    a.duration = duration / scene.speed
    a.timeOffset = a.duration * offset
    a.repeatCount = .infinity
    let fps: Float = economy ? 15 : 30
    a.preferredFrameRateRange = CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
    l.add(a, forKey: key)
  }

  private func weather() {
    let type = scene.weather
    guard type != "none" else { return }
    let count = (type == "rain" ? 210.0 : type == "fireflies" ? 42 : 86) * scene.intensity
    for _ in 0..<Int(count * (economy ? 0.48 : 1)) {
      let x = random(-400, 1760)
      let y = random(320, 960)
      let z = random(0.35, 1.4)
      let shift = random(0, 1)
      switch type {
      case "rain":
        let l = shape(x, 0, 1.1 * z, 48 * z, .white)
        l.opacity = Float(random(0.09, 0.3))
        l.setAffineTransform(CGAffineTransform(rotationAngle: -0.18))
        cycle(l, "position", [point(x, -55), point(x - 205, 1060)], random(0.63, 1.2), shift)
      case "fireflies", "embers":
        let hot = type == "embers"
        let col = hot ? NSColor.orange : NSColor.yellow
        let l = shape(x, y, 11 * z, 11 * z, col, soft: true)
        let dx = hot ? -320.0 : 55
        let dy = hot ? -420.0 : -90
        let t = random(4, 11)
        cycle(
          l, "position",
          [
            point(x, y), point(x + dx * 0.6, y + dy * 0.35), point(x + dx * 0.43, y + dy * 0.7),
            point(x + dx, y + dy),
          ], t, shift, smooth: true)
        cycle(l, "opacity", [0, 0.8, 0.4, 1, 0], t, shift)
      default:
        let petals = type == "petals"
        let l = shape(
          x, 0, (petals ? 11 : 5) * z, 5 * z,
          petals ? NSColor(srgbRed: 1, green: random(0.55, 0.87), blue: 0.82, alpha: 1) : .white)
        l.opacity = Float(random(0.45, 1))
        var positions: [CGPoint] = []
        for j in 0...12 {
          let f = Double(j) / 12
          positions.append(
            point(x + 460 * f + sin(22 * f + z * 10) * 43 * z, -30 + 1060 * f + sin(f * 18) * 23))
        }
        cycle(l, "position", positions, random(9, 23) / z, shift, smooth: true)
        if petals {
          cycle(l, "transform.rotation.z", [0, Double.pi * 2], random(2, 6), shift)
          cycle(l, "transform.scale.y", [1, 0.19, 1], random(1, 3), shift, smooth: true)
        }
      }
    }
  }

  private func animateLandscape() {
    let kind = scene.kind
    for i in 0..<(economy ? 3 : 7) {
      let x = random(0, 1500)
      let y = random(419, 701) + (kind == 2 ? 160 : 0)
      let mist = shape(
        x, y, random(320, 864), random(43, 145),
        NSColor.white.withAlphaComponent(kind == 2 ? 0.27 : 0.09), soft: true)
      cycle(
        mist, "position.x", [x - 210, x + 210, x - 210], random(39, 86), Double(i) * 0.137,
        smooth: true)
    }
    if kind <= 1 {
      for _ in 0..<(economy ? 14 : 44) {
        let x = random(260, 1340)
        let y = random(kind == 0 ? 671 : 748, 1000)
        let ripple = shape(x, y, random(8, 69), random(0.7, 2.2), kind == 0 ? .white : .orange)
        let t = random(1.3, 4.7)
        let phase = random(0, 1)
        cycle(ripple, "opacity", [0, random(0.19, 0.61), 0], t, phase)
        cycle(ripple, "transform.scale.x", [0.14, 1, 1.26], t, phase)
        cycle(ripple, "position.y", [1000 - y, 991 - y], t, phase)
      }
      if kind == 1 {
        for x in [455.0, 595, 730, 1094, 1253] {
          let halo = shape(x, 645, 128, 128, .orange, soft: true)
          cycle(
            halo, "opacity", [0.1, 0.42, 0.21, 0.39, 0.1], random(2, 5), random(0, 1), smooth: true)
        }
      }
    } else if kind == 2 {
      for _ in 0..<(economy ? 12 : 40) {
        let x = random(1094, 1141)
        let phase = random(0, 1)
        let t = random(1, 1.9)
        let drop = shape(x, 602, random(0.9, 3.3), random(20, 77), .white)
        cycle(
          drop, "position",
          [point(x, 603), point(x - 15, 666), point(x - 21, 789), point(x - 32, 1012)], t, phase,
          smooth: true)
        cycle(drop, "opacity", [0, 0.7, 0.18, 0], t, phase)
      }
    } else {
      for i in 0...1 {
        let ribbon = CAShapeLayer()
        ribbon.fillColor =
          NSColor(srgbRed: i == 0 ? 0.54 : 0.72, green: 0.064, blue: 0.137, alpha: 1).cgColor
        motion.addSublayer(ribbon)
        var paths: [CGPath] = []
        for k in 0...32 {
          let p = CGMutablePath()
          let phase = Double(k) * Double.pi / 16
          for j in 0...80 {
            let t = Double(j <= 40 ? j : 80 - j) / 40
            let x = 763 - t * (i == 0 ? 207 : 280)
            let y =
              461 + t * (i == 0 ? 47 : -27) + 22 * sqrt(t) * sin(t * 9 - phase) + 9 * t
              * sin(16 * t - 2 * phase)
            let v = point(x, y + (j <= 40 ? 0 : 13 * (1 - t) + 4))
            if j == 0 { p.move(to: v) } else { p.addLine(to: v) }
          }
          p.closeSubpath()
          paths.append(p)
        }
        ribbon.path = paths[0]
        cycle(ribbon, "path", paths, i == 0 ? 4.1 : 3.35, Double(i) * 0.4)
      }
      for _ in 0..<(economy ? 20 : 64) {
        let x = random(262, 1360)
        let y = 761 + abs(x - 755) * 0.41
        let grass = shape(x, y, 1.4, random(35, 100), NSColor.orange.withAlphaComponent(0.44))
        grass.anchorPoint = CGPoint(x: 0.5, y: 0)
        cycle(
          grass, "transform.rotation.z", [0.74, 1.14, 0.93, 1.06, 0.74], random(3, 6), x / 360,
          smooth: true)
      }
    }
  }
}
