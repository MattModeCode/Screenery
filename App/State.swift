import ServiceManagement
import SwiftUI

@MainActor
final class Studio: ObservableObject {
  static let shared = Studio()
  private let store = UserDefaults.standard
  @Published var active: Scene?
  @Published private var editing: Draft
  var draft: Scene {
    get { editing.preview }
    set { editing.preview = newValue }
  }
  @Published var saved: [Scene]
  @Published var rotation: Rotation?
  @Published var managesStill = false
  @Published var lockScene: Scene?
  @Published var paused: Bool
  @Published var error: String?
  @Published var previewing = true
  @Published var settings = false
  @Published var creating = false
  @Published var saving = false
  @Published var busy = false
  @Published var expanded = false
  @Published var login = SMAppService.mainApp.status == .enabled
  @Published var backup = Desktop.shared.hasBackup
  @Published var hasKey = UserDefaults.standard.bool(forKey: "keySet")
  @Published var visible = true

  private let playback = PlaybackStore.shared

  private init() {
    let original = PlaybackState(migrating: .standard)
    editing = Draft(selection: original.scene, restored: nil)
    saved = original.saved
    paused = original.paused
  }

  func connect() throws {
    let initial = try playback.prepare()
    editing = Draft(selection: initial.scene, restored: store.data(forKey: "pendingDraft"))
    sync(initial)
    try playback.observe { [weak self] in self?.refresh() }
    refresh()
  }

  func preserveDraft() {
    store.set(editing.pending, forKey: "pendingDraft")
  }

  func refresh() {
    do { sync(try playback.read()) } catch { self.error = error.localizedDescription }
  }

  private func sync(_ state: PlaybackState) {
    // Menu changes follow the desktop unless an unapplied edit is in progress.
    let next = state.enabled ? state.scene : nil
    if editing.lastSelection != state.scene { editing.follow(state.scene) }
    if active != next { active = next }
    rotation = state.rotation
    lockScene = state.lockScene
    managesStill = state.managesStill
    backup = Desktop.shared.hasBackup
    if paused != state.paused { paused = state.paused }
    if saved != state.saved { saved = state.saved }
  }

  func launchPlayer(completion: (() -> Void)? = nil) {
    let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/Screenery Player.app")
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    configuration.createsNewApplicationInstance = false
    configuration.allowsRunningApplicationSubstitution = false
    Task {
      do {
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        completion?()
      } catch {
        active = nil
        self.error = "Couldn’t start Screenery Player. \(error.localizedDescription)"
        completion?()
      }
    }
  }

  func apply(_ scene: Scene) {
    guard scene.isValid else {
      error = "Use a name of 1 to 48 characters."
      return
    }
    attempt {
      let next = try playback.change { $0.select(scene) }
      draft = scene
      sync(next)
      launchPlayer()
    }
  }
  func setRotation(_ interval: Rotation?) {
    attempt {
      sync(
        try playback.change {
          $0.schedule(interval)
          if interval != nil {
            $0.enabled = true
            $0.systemStill = true
            $0.revision = UUID()
          }
        })
      launchPlayer()
    }
  }

  func setLock(_ scene: Scene?) {
    attempt {
      sync(
        try playback.change {
          $0.lockScene = scene
          $0.systemStill = true
          $0.enabled = true
          $0.revision = UUID()
        })
      launchPlayer()
    }
  }

  func restore() {
    attempt {
      let restored = try playback.change { $0.systemStill = false }
      sync(restored)
      try playback.withCurrentWallpaper(restored) {
        try Desktop.shared.restoreStill()
        if Desktop.shared.hasBackup {
          error = "Restored this Space. Repeat Restore wallpaper on the other Spaces or displays."
        }
      }
    }
  }

  func save(_ name: String) {
    var copy = draft
    copy.id = UUID()
    copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard copy.isValid else {
      error = "Use a name of 1 to 48 characters."
      return
    }
    attempt {
      sync(try playback.change { $0.saved.insert(copy, at: 0) })
      draft = copy
      saving = false
    }
  }

  func forget(_ scene: Scene) {
    attempt {
      sync(try playback.change { $0.saved.removeAll { $0.id == scene.id } })
    }
  }

  func attempt(_ action: () throws -> Void) {
    error = nil
    do { try action() } catch { self.error = error.localizedDescription }
    backup = Desktop.shared.hasBackup
  }
  func changeLogin(_ enabled: Bool) {
    attempt {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    }
    login = SMAppService.mainApp.status == .enabled
    if SMAppService.mainApp.status == .requiresApproval {
      SMAppService.openSystemSettingsLoginItems()
    }
  }

  func generate(_ prompt: String, online: Bool) async {
    busy = true
    defer { busy = false }
    do {
      draft =
        online
        ? try await Composer.generate(prompt, from: draft, key: APIKey.read())
        : Composer.local(prompt, from: draft)
      creating = false
    } catch { self.error = error.localizedDescription }
  }

  func configureKey(_ key: String?) {
    attempt {
      if let key { try APIKey.save(key) } else { try APIKey.remove() }
      hasKey = key != nil
      store.set(hasKey, forKey: "keySet")
    }
  }
  func openSaver() {
    attempt {
      let path = URL.libraryDirectory.appending(path: "Screen Savers/Screenery.saver")
      guard let source = Bundle.main.url(forResource: "Screenery", withExtension: "saver") else {
        throw CocoaError(.fileNoSuchFile)
      }
      let files = FileManager.default
      let directory = path.deletingLastPathComponent()
      try files.createDirectory(at: directory, withIntermediateDirectories: true)
      if files.fileExists(atPath: path.path) {
        let temporary = directory.appending(path: UUID().uuidString + ".saver")
        try files.copyItem(at: source, to: temporary)
        defer { try? files.removeItem(at: temporary) }
        _ = try files.replaceItemAt(path, withItemAt: temporary)
      } else {
        try files.copyItem(at: source, to: path)
      }
      let scene = try playback.read().lockBackground
      try SaverSelection.save(scene)
      SaverSelection.publish(scene)
      NSWorkspace.shared.open(
        URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!)
    }
  }
}
