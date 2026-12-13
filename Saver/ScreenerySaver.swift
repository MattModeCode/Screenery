import ScreenSaver

@objc(ScreenerySaver)
final class ScreenerySaver: ScreenSaverView {
  private var art: LandscapeView?
  private let defaults = ScreenSaverDefaults(forModuleWithName: "com.mattmodecode.Screenery.Saver")
  private let choices = NSPopUpButton(frame: NSRect(x: 20, y: 58, width: 272, height: 28))

  private var selected: Scene {
    let index = defaults?.integer(forKey: "landscape") ?? 0
    return Scene.presets[Scene.presets.indices.contains(index) ? index : 0]
  }

  override init?(frame: NSRect, isPreview: Bool) {
    super.init(frame: frame, isPreview: isPreview)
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
    art?.play(true)
  }
  override func stopAnimation() {
    art?.play(false)
    super.stopAnimation()
  }
  override func animateOneFrame() { art?.refresh() }

  override var hasConfigureSheet: Bool { true }
  private lazy var panel: NSWindow = {
    let w = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 312, height: 132), styleMask: [.titled],
      backing: .buffered, defer: false)
    let label = NSTextField(labelWithString: "Screenery landscape")
    label.frame = NSRect(x: 20, y: 90, width: 270, height: 22)
    w.contentView?.addSubview(label)
    choices.addItems(withTitles: Scene.presets.map(\.name))
    w.contentView?.addSubview(choices)
    let done = NSButton(title: "Done", target: self, action: #selector(save))
    done.keyEquivalent = "\r"
    done.frame = NSRect(x: 204, y: 12, width: 90, height: 32)
    w.contentView?.addSubview(done)
    return w
  }()
  override var configureSheet: NSWindow? {
    let sheet = panel
    choices.selectItem(at: selected.kind)
    return sheet
  }
  @objc private func save() {
    defaults?.set(choices.indexOfSelectedItem, forKey: "landscape")
    defaults?.synchronize()
    art?.update(selected)
    panel.sheetParent?.endSheet(panel)
  }
}
