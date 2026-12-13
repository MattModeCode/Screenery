import ServiceManagement
import SwiftUI

@MainActor
final class Studio: ObservableObject {
  static let shared = Studio()
  private let store = UserDefaults.standard
  @Published var active: Scene?
  @Published var draft: Scene
  @Published var saved: [Scene]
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

  private init() {
    let data = UserDefaults.standard
    let current = data.data(forKey: "current").flatMap {
      try? JSONDecoder().decode(Scene.self, from: $0)
    }
    draft = current ?? Scene.presets[0]
    active = data.bool(forKey: "disabled") ? nil : (current ?? Scene.presets[0])
    saved =
      data.data(forKey: "saved").flatMap { try? JSONDecoder().decode([Scene].self, from: $0) } ?? []
    paused = data.bool(forKey: "paused")
  }

  func apply(_ scene: Scene) {
    guard scene.isValid else {
      error = "Use a name of 1 to 48 characters."
      return
    }
    draft = scene
    active = scene
    store.set(try? JSONEncoder().encode(scene), forKey: "current")
    store.set(false, forKey: "disabled")
    Desktop.shared.start(scene)
    pause(false)
  }
  func pause(_ pause: Bool) {
    paused = pause
    store.set(paused, forKey: "paused")
    Desktop.shared.setPaused(paused)
  }
  func disable() {
    Desktop.shared.stop()
    active = nil
    store.set(true, forKey: "disabled")
  }
  func save(_ name: String) {
    var copy = draft
    copy.id = UUID()
    copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard copy.isValid else {
      error = "Use a name of 1 to 48 characters."
      return
    }
    saved.insert(copy, at: 0)
    draft = copy
    store.set(try? JSONEncoder().encode(saved), forKey: "saved")
    saving = false
  }
  func forget(_ scene: Scene) {
    saved.removeAll { $0.id == scene.id }
    store.set(try? JSONEncoder().encode(saved), forKey: "saved")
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
      if !FileManager.default.fileExists(atPath: path.path) {
        guard let source = Bundle.main.url(forResource: "Screenery", withExtension: "saver") else {
          throw CocoaError(.fileNoSuchFile)
        }
        try FileManager.default.createDirectory(
          at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: path)
      }
      NSWorkspace.shared.open(
        URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!)
    }
  }
}
