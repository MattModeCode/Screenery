import AppKit

@main @MainActor
final class Player: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let store = PlaybackStore.shared
  private var state: PlaybackState?
  private var status: NSStatusItem!
  private var observationError: String?
  private var readError: String?
  private var saverError: String?
  private var stillError: String?
  private var updateTimer: Timer?
  private var renderedNight: Double?
  private var installedImages = Set<URL>()
  private var displayUpdate: Timer?
  private var renderedSizes: [CGSize] = []
  private var displaySizes: [CGSize] {
    NSScreen.screens.map { screen in
      CGSize(
        width: screen.frame.width * screen.backingScaleFactor,
        height: screen.frame.height * screen.backingScaleFactor)
    }
  }

  static func main() {
    let app = NSApplication.shared
    let delegate = Player()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    do {
      try store.observe { [weak self] in self?.reload() }
    } catch {
      observationError = "Automatic updates unavailable. \(error.localizedDescription)"
    }
    for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(wake), name: name, object: nil)
    }
    for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(wake), name: name, object: nil)
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(displayChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(displayChanged),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(publishScene), name: .requestSaverScene, object: nil)
    reload()
  }

  @objc private func displayChanged() {
    // Wait until the Space transition has finished before querying NSWorkspace.
    displayUpdate?.invalidate()
    displayUpdate = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: false) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.state?.managesStill == true else { return }
        let images = Set(
          NSScreen.screens.compactMap { NSWorkspace.shared.desktopImageURL(for: $0) })
        guard !images.isEmpty,
          images != self.installedImages || self.renderedSizes != self.displaySizes
        else { return }
        self.renderedNight = nil
        self.reload()
      }
    }
  }

  @objc private func publishScene() {
    guard let scene = state?.lockBackground else { return }
    SaverSelection.publish(scene)
  }

  @objc private nonisolated func wake(_ notification: Notification) {
    Task { @MainActor in reload() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    reload()
    return false
  }

  private func reload() {
    do {
      let current = try store.read()
      let now = Date()
      if current.enabled, current.rotation != nil, let deadline = current.nextRotation,
        deadline <= now
      {
        apply(try store.change { $0.advance(now: now) })
      } else {
        apply(current)
      }
    } catch {
      // Keep the last working desktop intact. Never replace unreadable settings with defaults.
      readError = "Couldn’t read wallpaper settings. \(error.localizedDescription)"
      updateStatus()
    }
  }

  private func apply(_ next: PlaybackState) {
    readError = nil
    updateTimer?.invalidate()
    let hour =
      next.managesStill && next.lockBackground.automatic
      ? Calendar.current.dateInterval(of: .hour, for: Date())?.end : nil
    let rotation = next.rotation == nil ? nil : next.nextRotation
    if next.enabled, let deadline = [hour, rotation].compactMap({ $0 }).min() {
      let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
        Task { @MainActor in self?.reload() }
      }
      updateTimer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
    if next.enabled {
      let starting = state?.enabled != true || state?.scene != next.scene
      if starting && LandscapeView.image(next.scene.kind, pixels: 3840, hue: next.scene.hue) == nil
      {
        readError = "Couldn’t load the wallpaper. Reinstall the complete Screenery app."
        updateStatus()
        return
      }
      if state?.enabled != true || state?.paused != next.paused {
        Desktop.shared.setPaused(next.paused)
      }
      if starting { Desktop.shared.start(next.scene) }
    } else if state?.enabled == true {
      Desktop.shared.stop()
      LandscapeView.releasePreviews()
    }
    let changed = state?.lockBackground != next.lockBackground
    if next.managesStill {
      let night = next.lockBackground.effectiveNight
      if changed || state?.managesStill != true || state?.revision != next.revision
        || renderedNight != night
      {
        do {
          try store.withCurrentWallpaper(next) {
            installedImages = try Desktop.shared.setStill(next.lockBackground)
            renderedSizes = displaySizes
            renderedNight = night
          }
          stillError = nil
        } catch {
          stillError = "Couldn’t set the system wallpaper. " + error.localizedDescription
        }
      }
    } else {
      stillError = nil
    }
    state = next
    if changed || saverError != nil {
      do {
        try SaverSelection.save(next.lockBackground)
        saverError = nil
      } catch {
        saverError = "Couldn’t save the screen saver scene. " + error.localizedDescription
      }
      publishScene()
    }
    updateStatus()
  }

  private func updateStatus() {
    let warning = readError ?? stillError ?? saverError ?? observationError
    status.button?.image = NSImage(
      systemSymbolName: warning == nil ? "mountain.2.fill" : "exclamationmark.triangle",
      accessibilityDescription: warning ?? "Screenery")
    status.button?.toolTip = warning ?? "Screenery"
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    reload()
    menu.removeAllItems()
    @discardableResult
    func item(_ name: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
      let result = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
      result.target = self
      return result
    }
    item("Open Screenery…", #selector(openGallery), "o")
    if let warning = readError ?? stillError ?? saverError ?? observationError {
      item("Wallpaper settings unavailable…", #selector(showWarning(_:))).representedObject =
        warning
    }
    if let state, readError == nil {
      menu.addItem(.separator())
      for scene in Scene.presets + state.saved {
        let choice = item(scene.name, #selector(selectScene(_:)))
        choice.representedObject = scene
        if state.enabled && state.scene == scene { choice.state = .on }
      }
      menu.addItem(.separator())
      if state.enabled {
        item(
          state.paused ? "Resume motion" : "Pause motion",
          state.paused ? #selector(resume) : #selector(pause))
        item("Turn off wallpaper", #selector(stop))
      } else {
        item("Turn on wallpaper", #selector(start))
      }
    }
    item("Settings…", #selector(settings), ",")
    menu.addItem(.separator())
    item("Stop wallpaper and quit", #selector(quit), "q")
  }

  private func change(_ mutation: (inout PlaybackState) -> Void) {
    do {
      try apply(store.change(mutation))
    } catch {
      alert("Couldn’t save wallpaper settings", error.localizedDescription)
    }
  }

  @objc private func selectScene(_ item: NSMenuItem) {
    guard let scene = item.representedObject as? Scene else { return }
    change { $0.select(scene) }
  }

  @objc private func pause() { change { $0.paused = true } }
  @objc private func resume() { change { $0.paused = false } }
  @objc private func stop() { change { $0.enabled = false } }
  @objc private func start() {
    change {
      $0.enabled = true
      $0.paused = false
    }
  }

  // Only a deliberate menu action writes the disabled state, never logout or termination.
  @objc private func quit() {
    do {
      try apply(store.change { $0.enabled = false })
    } catch {
      let warning = NSAlert()
      warning.messageText = "Couldn’t save the change"
      warning.informativeText = "\(error.localizedDescription) The wallpaper may resume next time."
      warning.addButton(withTitle: "Cancel")
      warning.addButton(withTitle: "Quit anyway")
      guard warning.runModal() == .alertSecondButtonReturn else { return }
    }
    NSApp.terminate(nil)
  }

  @objc private func openGallery() { openScreenery(settings: false) }
  @objc private func settings() { openScreenery(settings: true) }

  private func openScreenery(settings: Bool) {
    let url = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    guard url.pathExtension == "app" else {
      alert("Couldn’t open Screenery", "Keep Screenery Player inside the Screenery app.")
      return
    }
    let workspace = NSWorkspace.shared
    let running = workspace.runningApplications.contains {
      $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path && !$0.isTerminated
    }
    let configuration = NSWorkspace.OpenConfiguration()
    if settings { configuration.arguments = ["--settings"] }
    Task {
      do {
        _ = try await workspace.openApplication(at: url, configuration: configuration)
        if settings && running {
          DistributedNotificationCenter.default().postNotificationName(
            .screeneryPreferences, object: nil, userInfo: nil, deliverImmediately: true)
        }
      } catch {
        alert("Couldn’t open Screenery", error.localizedDescription)
      }
    }
  }

  @objc private func showWarning(_ item: NSMenuItem) {
    guard let message = item.representedObject as? String else { return }
    alert("Screenery Player", message)
  }

  private func alert(_ title: String, _ detail: String) {
    let warning = NSAlert()
    warning.messageText = title
    warning.informativeText = detail
    warning.runModal()
  }
}
