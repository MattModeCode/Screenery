import AppKit
import IOKit.ps

@MainActor
final class Desktop: NSObject, NSWindowDelegate {
  static let shared = Desktop()

  private var windows: [NSWindow] = []
  private var scene: Scene?
  private var paused = false
  private var screensAsleep = false
  private var systemAsleep = false
  private var inactive = false
  private var clock: Timer?

  private override init() {
    super.init()
    // This singleton and its observations live for the lifetime of the app.
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
      NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
      NSWorkspace.activeSpaceDidChangeNotification,
      NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
    ] {
      workspace.addObserver(self, selector: #selector(event), name: name, object: nil)
    }
    for name in [
      NSApplication.didChangeScreenParametersNotification, .NSSystemClockDidChange,
      .NSSystemTimeZoneDidChange, .NSProcessInfoPowerStateDidChange,
      ProcessInfo.thermalStateDidChangeNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(event), name: name, object: nil)
    }
    // Only AC/battery transitions, not every battery percentage change.
    if let source = IOPSCreateLimitedPowerNotification(
      { _ in
        Task { @MainActor in Desktop.shared.refresh() }
      }, nil)?.takeRetainedValue()
    {
      CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
  }

  @objc private nonisolated func event(_ note: Notification) {
    let name = note.name
    Task { @MainActor in
      switch name {
      case NSApplication.didChangeScreenParametersNotification:
        if let scene { rebuild(scene) }
        return
      case NSWorkspace.screensDidSleepNotification: screensAsleep = true
      case NSWorkspace.screensDidWakeNotification: screensAsleep = false
      case NSWorkspace.willSleepNotification: systemAsleep = true
      case NSWorkspace.didWakeNotification: systemAsleep = false
      case NSWorkspace.sessionDidResignActiveNotification: inactive = true
      case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
      default: break
      }
      refresh()
    }
  }

  func start(_ scene: Scene) {
    if scene != self.scene || windows.isEmpty { rebuild(scene) } else { refresh() }
  }

  private func rebuild(_ scene: Scene) {
    stop()
    self.scene = scene
    for screen in NSScreen.screens {
      let frame = screen.frame
      let window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.hasShadow = false
      window.ignoresMouseEvents = true
      window.canHide = false
      window.isExcludedFromWindowsMenu = true
      window.animationBehavior = .none
      window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
      window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
      window.setFrame(frame, display: false)
      let view = LandscapeView(frame: NSRect(origin: .zero, size: frame.size), scene: scene)
      view.play(false)
      window.contentView = view
      window.delegate = self
      windows.append(window)
      window.orderFrontRegardless()
    }
    refresh()
  }

  func stop() {
    clock?.invalidate()
    clock = nil
    scene = nil
    for window in windows {
      window.delegate = nil
      (window.contentView as? LandscapeView)?.play(false)
      window.close()
    }
    windows.removeAll()
  }

  func setPaused(_ paused: Bool) {
    self.paused = paused
    refresh()
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    refresh()
  }

  func refresh() {
    let enabled = !paused && !screensAsleep && !systemAsleep && !inactive
    var anyVisible = false
    for window in windows {
      guard let view = window.contentView as? LandscapeView else { continue }
      let active = enabled && window.occlusionState.contains(.visible) && window.isOnActiveSpace
      if active { anyVisible = true }
      view.play(active)
    }
    clock?.invalidate()
    clock = nil
    guard scene?.automatic == true, anyVisible,
      let hour = Calendar.current.dateInterval(of: .hour, for: Date())
    else { return }
    let timer = Timer(fire: hour.end, interval: 0, repeats: false) { _ in
      Task { @MainActor in Desktop.shared.refresh() }
    }
    timer.tolerance = 5
    RunLoop.main.add(timer, forMode: .common)
    clock = timer
  }
}

// NSWorkspace exposes the system wallpaper of each display's current Space.
// Use the original editor domain in both processes so existing backups remain restorable.
extension Desktop {
  private struct Backup: Codable {
    let url: URL
    let scaling: Int?
    let clipping: Bool?
    let colour: Data?

    init(_ url: URL, screen: NSScreen) throws {
      self.url = url
      let options = NSWorkspace.shared.desktopImageOptions(for: screen)
      scaling = options?[.imageScaling] as? Int
      clipping = options?[.allowClipping] as? Bool
      colour = try (options?[.fillColor] as? NSColor).map {
        try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
      }
    }

    func restore(_ screen: NSScreen) throws {
      var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
      options[.imageScaling] = scaling
      options[.allowClipping] = clipping
      if let colour {
        options[.fillColor] = try NSKeyedUnarchiver.unarchivedObject(
          ofClass: NSColor.self, from: colour)
      }
      try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
    }
  }

  private var preferences: UserDefaults {
    UserDefaults(suiteName: "com.mattmodecode.Screenery")!
  }

  private var backups: [String: Data] {
    get { preferences.dictionary(forKey: "originalWallpapers") as? [String: Data] ?? [:] }
    set { preferences.set(newValue, forKey: "originalWallpapers") }
  }

  var hasBackup: Bool { !backups.isEmpty }

  private var directory: URL {
    URL.applicationSupportDirectory.appending(path: "Screenery/Wallpapers")
  }

  // macOS can show the image of another Space while locked. Only touch
  // files Screenery owns and still has a restoration record for.
  static func syncOtherStills(directory: URL, ids: Set<String>, rendered: [URL]) throws {
    guard let first = rendered.first else { return }
    let files = FileManager.default
    var data: Data?
    for id in ids where UUID(uuidString: id) != nil {
      for variant in ["a", "b"] {
        let file = directory.appending(path: "\(id).\(variant).png")
        guard !rendered.contains(file), files.fileExists(atPath: file.path),
          try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { continue }
        if files.contentsEqual(atPath: first.path, andPath: file.path) { continue }
        if data == nil { data = try Data(contentsOf: first, options: .mappedIfSafe) }
        try data?.write(to: file, options: .atomic)
      }
    }
  }

  @discardableResult
  func setStill(_ scene: Scene) throws -> Set<URL> {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var pending = Set<URL>()
    defer {
      for file in pending { try? FileManager.default.removeItem(at: file) }
    }
    let prepared = try NSScreen.screens.map { screen in
      try autoreleasepool {
        guard let current = NSWorkspace.shared.desktopImageURL(for: screen),
          current.isFileURL, FileManager.default.fileExists(atPath: current.path)
        else {
          throw DesktopError.unavailable
        }
        // Key the backup by the installed file, not a transient display number.
        // A second Space on this display can have a different original.
        let id: String
        let original: Data
        if current.deletingLastPathComponent().standardizedFileURL.path
          == directory.standardizedFileURL.path
        {
          id = current.deletingPathExtension().deletingPathExtension().lastPathComponent
          guard UUID(uuidString: id) != nil, let saved = backups[id] else {
            throw DesktopError.unavailable
          }
          original = saved
        } else {
          id = UUID().uuidString
          original = try JSONEncoder().encode(Backup(current, screen: screen))
        }
        let variant = current.lastPathComponent == "\(id).a.png" ? "b" : "a"
        let output = directory.appending(path: "\(id).\(variant).png")
        let scale = screen.backingScaleFactor
        let frame = NSRect(
          x: 0, y: 0, width: screen.frame.width * scale, height: screen.frame.height * scale)
        let view = LandscapeView(frame: frame, scene: scene)
        view.play(false)
        guard let png = view.still() else { throw DesktopError.renderFailed }
        if !FileManager.default.fileExists(atPath: output.path) { pending.insert(output) }
        try png.write(to: output, options: .atomic)
        return (screen, id, original, output)
      }
    }
    for (screen, id, original, output) in prepared {
      let previous = backups[id]
      backups[id] = original
      do {
        try NSWorkspace.shared.setDesktopImageURL(output, for: screen, options: [:])
        pending.remove(output)
      } catch {
        backups[id] = previous
        throw error
      }
    }
    let rendered = prepared.map { $0.3 }
    try Self.syncOtherStills(directory: directory, ids: Set(backups.keys), rendered: rendered)
    return Set(rendered)
  }

  func restoreStill() throws {
    let matches: [(String, NSScreen)] = NSScreen.screens.compactMap { screen in
      guard let current = NSWorkspace.shared.desktopImageURL(for: screen),
        current.deletingLastPathComponent().standardizedFileURL.path
          == directory.standardizedFileURL.path
      else { return nil }
      let id = current.deletingPathExtension().deletingPathExtension().lastPathComponent
      guard UUID(uuidString: id) != nil, backups[id] != nil else { return nil }
      return (id, screen)
    }
    try Self.restoreGroups(
      matches, directory: directory,
      restore: { id, screen in
        guard let data = backups[id] else { throw DesktopError.unavailable }
        let saved = try JSONDecoder().decode(Backup.self, from: data)
        try saved.restore(screen)
      }, retire: { id in backups[id] = nil })
    if hasBackup && matches.isEmpty { throw DesktopError.disconnected }
  }

  // A mirrored pair can share one image. Keep its recovery data until both
  // displays have switched back successfully.
  static func restoreGroups<Display>(
    _ matches: [(String, Display)], directory: URL,
    restore: (String, Display) throws -> Void, retire: (String) -> Void
  ) throws {
    for (id, group) in Dictionary(grouping: matches, by: { $0.0 }) {
      guard UUID(uuidString: id) != nil else { throw DesktopError.unavailable }
      for (_, display) in group { try restore(id, display) }
      retire(id)
      for variant in ["a", "b"] {
        let file = directory.appending(path: "\(id).\(variant).png")
        if (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
          try? FileManager.default.removeItem(at: file)
        }
      }
    }
  }

  private enum DesktopError: LocalizedError {
    case unavailable, renderFailed, disconnected

    var errorDescription: String? {
      switch self {
      case .unavailable:
        return
          "macOS did not provide a restorable wallpaper. Choose a local image in System Settings first."
      case .renderFailed: return "Couldn’t render the scene for this display."
      case .disconnected:
        return
          "Return to the original Space and display with the matching still to restore its wallpaper."
      }
    }
  }
}
