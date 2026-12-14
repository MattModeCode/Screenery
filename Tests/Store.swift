import Foundation

@main @MainActor
struct StoreTests {
  static func checkRotation(_ original: PlaybackState, custom: Scene) throws {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let legacy = try JSONSerialization.data(withJSONObject: [
      "scene": JSONSerialization.jsonObject(with: JSONEncoder().encode(original.scene)),
      "saved": JSONSerialization.jsonObject(with: JSONEncoder().encode(original.saved)),
      "enabled": true, "paused": false,
    ])
    var state = try JSONDecoder().decode(PlaybackState.self, from: legacy)
    precondition(state.managesStill)
    precondition(state.lockScene == nil && state.lockBackground == custom)
    precondition(state.rotation == nil && state.nextRotation == nil)
    state.rotation = .hourly
    state.select(Scene.presets[3], now: start)
    state.paused = true
    precondition(state.nextRotation == start.addingTimeInterval(3600))
    state.advance(now: start.addingTimeInterval(3599))
    precondition(state.scene == Scene.presets[3])
    state.advance(now: start.addingTimeInterval(3600))
    precondition(state.scene == custom && state.lockBackground == custom && state.paused)

    state.lockScene = custom
    state = try JSONDecoder().decode(PlaybackState.self, from: JSONEncoder().encode(state))
    state.advance(now: start.addingTimeInterval(3 * 3600 + 90))
    precondition(state.scene == Scene.presets[1] && state.lockBackground == custom)
    precondition(state.nextRotation == start.addingTimeInterval(4 * 3600))
    state.lockScene = nil
    precondition(state.lockBackground == Scene.presets[1])
    state.enabled = false
    state.advance(now: start.addingTimeInterval(4 * 3600))
    precondition(state.scene == Scene.presets[1])
  }

  static func main() async throws {
    let suite = "ScreeneryStoreTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let directory = FileManager.default.temporaryDirectory.appending(path: suite)
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: directory)
    }
    let editor = PlaybackStore(directory: directory)
    let helper = PlaybackStore(directory: directory)
    let file = directory.appending(path: "playback.json")
    let encoder = JSONEncoder()

    let fresh = PlaybackState(migrating: defaults)
    precondition(
      fresh.enabled && !fresh.paused && fresh.scene == Scene.presets[0] && fresh.saved.isEmpty)
    precondition(!fresh.managesStill)
    var custom = Scene.presets[2]
    custom.id = UUID()
    custom.name = "Fog over water"
    custom.automatic = true
    custom.weather = "snow"
    custom.speed = 0.6
    defaults.set(try encoder.encode(custom), forKey: "current")
    defaults.set(try encoder.encode([custom]), forKey: "saved")
    defaults.set(true, forKey: "paused")
    defaults.set(true, forKey: "disabled")

    // The player may launch before the editor. It must never seed a default file.
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    precondition((try? helper.change { $0.paused = false }) == nil)
    precondition(!FileManager.default.fileExists(atPath: file.path))
    let migrated = try editor.prepare(defaults: defaults)
    precondition(migrated.scene == custom && migrated.saved == [custom])
    precondition(migrated.paused && !migrated.enabled)
    precondition((try? helper.read()) == migrated)
    try checkRotation(migrated, custom: custom)

    defaults.removePersistentDomain(forName: suite)
    var editorDraft = Draft(selection: migrated.scene, restored: nil)
    precondition(!migrated.enabled && editorDraft.pending == nil)
    editorDraft.follow(Scene.presets[0])
    precondition(editorDraft.preview == Scene.presets[0])
    editorDraft.preview = custom
    editorDraft.follow(Scene.presets[1])
    precondition(editorDraft.preview == custom)
    let pending = editorDraft.pending
    precondition(Draft(selection: Scene.presets[1], restored: pending).preview == custom)
    precondition(Draft(selection: Scene.presets[2], restored: pending).preview == Scene.presets[2])
    editorDraft.follow(custom)
    precondition(editorDraft.pending == nil)

    let original = try Data(contentsOf: file)
    let preparedAgain = try editor.prepare(defaults: defaults)
    precondition(preparedAgain == migrated && (try? Data(contentsOf: file)) == original)

    // Wait for each replacement separately so that one coalesced event can't
    // conceal a watcher which stopped observing after the first rename.
    var observed: PlaybackState?
    try helper.observe { [weak helper] in observed = try? helper?.read() }
    for preset in Scene.presets {
      let updated = try editor.change { $0.scene = preset }
      for _ in 0..<200 where observed != updated {
        try await Task.sleep(for: .milliseconds(10))
      }
      precondition(observed == updated, "No observation of \(preset.name)")
    }

    try helper.change { $0.paused = false }
    let edited = try editor.change { $0.saved.append(Scene.presets[1]) }
    precondition(!edited.paused && !edited.enabled)
    let resumed = try helper.change { $0.enabled = true }
    precondition(resumed.saved == [custom, Scene.presets[1]] && resumed.scene == Scene.presets[3])
    precondition(resumed.enabled && !resumed.paused && (try? editor.read()) == resumed)
    precondition((try? editor.prepare(defaults: defaults)) == resumed)

    precondition((try? editor.change { $0.scene.kind = -1 }) == nil)
    precondition((try? helper.change { $0.saved[0].speed = 99 }) == nil)
    var invalidLock = custom
    invalidLock.kind = -1
    precondition((try? editor.change { $0.lockScene = invalidLock }) == nil)
    precondition((try? helper.read()) == resumed)
    let selected = try editor.change { $0.select(custom) }
    let restored = try editor.change { $0.systemStill = false }
    try helper.withCurrentWallpaper(selected) {
      preconditionFailure("Stale wallpaper after restore")
    }
    var applied = false
    try editor.withCurrentWallpaper(restored) { applied = true }
    precondition(applied)
    var invalid = resumed
    invalid.scene.weather = "unknown"
    let bad = try encoder.encode(invalid)
    try bad.write(to: file, options: .atomic)
    precondition((try? helper.read()) == nil)
    precondition((try? editor.prepare(defaults: defaults)) == nil)
    precondition((try? helper.change { $0.enabled = false }) == nil)
    precondition((try? Data(contentsOf: file)) == bad, "Invalid state was silently overwritten")
    print(
      "Passed migration, linked and separate backgrounds, rotation, observation and store validation."
    )
  }
}
