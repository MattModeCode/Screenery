import ScreenSaver

@objc(ScreenerySaver)
final class ScreenerySaver: ScreenSaverView {
  private var art: LandscapeView?
  private let defaults = ScreenSaverDefaults(forModuleWithName: "com.mattmodecode.Screenery.Saver")

  private var selected: Scene {
    let directory = Bundle(for: ScreenerySaver.self).bundleURL.deletingLastPathComponent()
    if let data = try? Data(contentsOf: directory.appending(path: SaverSelection.filename)),
      let scene = try? JSONDecoder().decode(Scene.self, from: data)
    {
      return scene
    }
    if let data = defaults?.data(forKey: "lastScene"),
      let scene = try? JSONDecoder().decode(Scene.self, from: data)
    {
      return scene
    }
    return Scene.presets[0]
  }

  @objc private func received(_ note: Notification) {
    guard let value = note.object as? String, value.utf8.count < 4096,
      let data = Data(base64Encoded: value),
      let scene = try? JSONDecoder().decode(Scene.self, from: data)
    else { return }
    defaults?.set(data, forKey: "lastScene")
    art?.update(scene)
  }

  override init?(frame: NSRect, isPreview: Bool) {
    super.init(frame: frame, isPreview: isPreview)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(received(_:)), name: .saverScene, object: nil,
      suspensionBehavior: .deliverImmediately)
    animationTimeInterval = 60
    let view = LandscapeView(frame: bounds, scene: selected)
    view.autoresizingMask = [.width, .height]
    addSubview(view)
    art = view
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
  }
  required init?(coder: NSCoder) { nil }
  @objc private func sleep() { art?.play(false) }
  @objc private func wake() { if isAnimating { art?.play(true) } }
  override func startAnimation() {
    super.startAnimation()
    art?.update(selected)
    DistributedNotificationCenter.default().postNotificationName(
      .requestSaverScene, object: nil, userInfo: nil, deliverImmediately: true)
    art?.play(true)
  }
  override func stopAnimation() {
    art?.play(false)
    super.stopAnimation()
  }
  override func animateOneFrame() { art?.refresh() }
}
