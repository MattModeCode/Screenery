import AppKit
import ScreenSaver

@main @MainActor
struct PlaybackTests {
  static let frame = NSRect(x: 0, y: 0, width: 320, height: 200)

  // Check actual repeating animation objects, ignoring AppKit's implicit transitions.
  static func moving(_ layer: CALayer) -> Bool {
    for key in layer.animationKeys() ?? [] {
      if let animation = layer.animation(forKey: key), animation.repeatCount > 1 { return true }
    }
    return (layer.sublayers ?? []).contains(where: moving)
  }

  static var motionAllowed: Bool {
    !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && ProcessInfo.processInfo.thermalState.rawValue < 2
  }

  static func checkPaper(_ scene: Scene, app: Bundle, saver: Bundle) throws {
    let original = Bundle(for: LandscapeView.self).url(
      forResource: String(scene.kind), withExtension: "jpg")!
    let bytes = try Data(contentsOf: original)
    for bundle in [app, saver] {
      let url = bundle.url(forResource: String(scene.kind), withExtension: "jpg")!
      let copy = try Data(contentsOf: url)
      precondition(copy == bytes, "Packaged image differs from the generated print")
      let bitmap = NSBitmapImageRep(data: copy)!
      precondition(bitmap.pixelsWide == 3840 && bitmap.pixelsHigh == 2400)
    }

    let view = LandscapeView(frame: frame, scene: scene)
    let still = NSBitmapImageRep(data: view.still()!)!
    precondition(still.pixelsWide == 320 && still.pixelsHigh == 200)
    var levels = Set<Int>()
    for x in stride(from: 0, to: 320, by: 20) {
      for y in stride(from: 0, to: 200, by: 20) {
        let colour = still.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        levels.insert(Int(colour.brightnessComponent * 255))
      }
    }
    precondition(levels.count > 10, "Blank matching still for \(scene.name)")
    view.play(true)
    precondition(moving(view.layer!) == motionAllowed)
    view.play(false)
    precondition(!moving(view.layer!))
  }

  static func checkSaver(_ bundle: Bundle, preview: Bool) {
    guard let type = bundle.principalClass as? ScreenSaverView.Type,
      let saver = type.init(frame: frame, isPreview: preview),
      let art = saver.subviews.first?.layer
    else { fatalError("Screenery.saver did not load a landscape") }
    precondition(saver.isPreview == preview)
    saver.startAnimation()
    saver.animateOneFrame()
    precondition(saver.isAnimating && moving(art) == motionAllowed)
    let notifications = NSWorkspace.shared.notificationCenter
    notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
    precondition(!moving(art))
    notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
    precondition(moving(art) == motionAllowed)
    precondition(!saver.hasConfigureSheet)
    saver.stopAnimation()
    notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
    precondition(!saver.isAnimating && !moving(art))
  }

  static func checkDesktop() async {
    let desktop = Desktop.shared
    desktop.start(Scene.presets[0])
    defer { desktop.stop() }
    try? await Task.sleep(for: .milliseconds(500))
    let windows = NSApp.windows.filter { $0.contentView is LandscapeView && $0.isVisible }
    precondition(
      !windows.isEmpty && windows.count == NSScreen.screens.count,
      "Run in a macOS desktop session with at least one display.")
    let layers = windows.map { $0.contentView!.layer! }
    func checkActivity() {
      for (window, layer) in zip(windows, layers) {
        let visible = window.occlusionState.contains(.visible) && window.isOnActiveSpace
        precondition(
          window.ignoresMouseEvents && window.collectionBehavior.contains(.canJoinAllSpaces))
        precondition(moving(layer) == (visible && motionAllowed))
      }
    }
    checkActivity()
    desktop.setPaused(true)
    precondition(!layers.contains(where: moving))
    desktop.setPaused(false)
    checkActivity()
    let notifications = NSWorkspace.shared.notificationCenter
    notifications.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
    try? await Task.sleep(for: .milliseconds(100))
    precondition(!layers.contains(where: moving))
    notifications.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
    try? await Task.sleep(for: .milliseconds(100))
    checkActivity()
    print(
      "Desktop tested across \(windows.count) display(s), \(layers.filter(moving).count) animated.")
  }

  static func checkStillSync() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let main = UUID().uuidString, second = UUID().uuidString, otherSpace = UUID().uuidString
    let first = dir.appending(path: "\(main).a.png")
    let external = dir.appending(path: "\(second).b.png")
    let stale = dir.appending(path: "\(otherSpace).b.png")
    let missing = dir.appending(path: "\(otherSpace).a.png")
    let unrelated = dir.appending(path: "\(UUID().uuidString).a.png")
    try Data([1]).write(to: first)
    try Data([2]).write(to: external)
    try Data([3]).write(to: stale)
    try Data([4]).write(to: unrelated)
    try Desktop.syncOtherStills(
      directory: dir, ids: [main, second, otherSpace], rendered: [first, external])
    precondition((try? Data(contentsOf: stale)) == Data([1]))
    precondition((try? Data(contentsOf: first)) == Data([1]))
    precondition((try? Data(contentsOf: external)) == Data([2]))
    precondition((try? Data(contentsOf: unrelated)) == Data([4]))
    precondition(!FileManager.default.fileExists(atPath: missing.path))
  }

  static func checkRestore() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for _ in 0..<3 {
      let id = UUID().uuidString
      let pair = [(id, 1), (id, 2)]
      for variant in ["a", "b"] {
        try Data([1]).write(to: dir.appending(path: "\(id).\(variant).png"))
      }
      var retired = false
      do {
        try Desktop.restoreGroups(
          pair, directory: dir,
          restore: { _, screen in
            if screen == 2 { throw CocoaError(.fileWriteUnknown) }
          }, retire: { _ in retired = true })
        preconditionFailure("Expected a failed display")
      } catch let error as CocoaError { precondition(error.code == .fileWriteUnknown) }
      let stillPresent = try FileManager.default.contentsOfDirectory(atPath: dir.path)
      precondition(!retired && stillPresent.count == 2)
      var restored = [Int]()
      try Desktop.restoreGroups(
        pair, directory: dir,
        restore: { _, screen in
          precondition(!retired)
          restored.append(screen)
        }, retire: { _ in retired = true })
      let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
      precondition(retired && restored == [1, 2] && files.isEmpty)
    }
  }

  static func main() throws {
    try checkStillSync()
    try checkRestore()
    NSApplication.shared.setActivationPolicy(.accessory)
    let app = Bundle(url: URL(fileURLWithPath: "build/Screenery.app"))!
    let saver = Bundle(url: app.url(forResource: "Screenery", withExtension: "saver")!)!
    for scene in Scene.presets {
      try autoreleasepool { try checkPaper(scene, app: app, saver: saver) }
    }
    try saver.loadAndReturnError()
    checkSaver(saver, preview: true)
    checkSaver(saver, preview: false)
    print(
      "Passed app and saver artwork, still export, playback and saver lifecycle. Motion allowed: \(motionAllowed)."
    )
    Task { @MainActor in
      await checkDesktop()
      NSApp.terminate(nil)
    }
    NSApp.run()
  }
}
