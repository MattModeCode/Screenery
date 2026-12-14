import Foundation

extension Notification.Name {
  static let screeneryPreferences = Notification.Name("com.mattmodecode.Screenery.showPreferences")
}

enum Rotation: Int, Codable, CaseIterable {
  case fiveMinutes = 300
  case quarterHour = 900
  case hourly = 3600
  case daily = 86400

  var label: String {
    switch self {
    case .fiveMinutes: return "Every 5 minutes"
    case .quarterHour: return "Every 15 minutes"
    case .hourly: return "Every hour"
    case .daily: return "Every 24 hours"
    }
  }
}

struct PlaybackState: Codable, Equatable {
  var scene: Scene
  var enabled: Bool
  var paused: Bool
  var saved: [Scene]
  var lockScene: Scene?
  var lockBackground: Scene { lockScene ?? scene }
  var rotation: Rotation?
  var nextRotation: Date?
  var systemStill: Bool?
  // Existing playback files represent a previously chosen scene. A brand
  // new gallery preview leaves the system image alone until first apply.
  var managesStill: Bool { enabled && systemStill != false }
  var revision: UUID?

  mutating func select(_ scene: Scene, now: Date = Date()) {
    self.scene = scene
    enabled = true
    paused = false
    systemStill = true
    revision = UUID()
    schedule(rotation, now: now)
  }

  mutating func schedule(_ interval: Rotation?, now: Date = Date()) {
    rotation = interval
    nextRotation = interval.map { now.addingTimeInterval(Double($0.rawValue)) }
  }

  mutating func advance(now: Date) {
    guard enabled, let rotation, let deadline = nextRotation, deadline <= now else { return }
    let scenes = Scene.presets + saved
    let seconds = Double(rotation.rawValue)
    let elapsed = now.timeIntervalSince(deadline)
    let steps =
      1 + Int(floor(elapsed / seconds).truncatingRemainder(dividingBy: Double(scenes.count)))
    let index = scenes.firstIndex { $0.id == scene.id } ?? -1
    scene = scenes[(index + steps) % scenes.count]
    nextRotation = now.addingTimeInterval(
      seconds - elapsed.truncatingRemainder(dividingBy: seconds))
  }

  init(migrating defaults: UserDefaults) {
    let decoder = JSONDecoder()
    scene =
      defaults.data(forKey: "current").flatMap { try? decoder.decode(Scene.self, from: $0) }
      ?? Scene.presets[0]
    systemStill = defaults.data(forKey: "current") != nil
    enabled = !defaults.bool(forKey: "disabled")
    paused = defaults.bool(forKey: "paused")
    saved =
      defaults.data(forKey: "saved").flatMap { try? decoder.decode([Scene].self, from: $0) }
      ?? []
  }
}

@MainActor
final class PlaybackStore {
  static let shared = PlaybackStore(
    directory: URL.applicationSupportDirectory.appending(path: "Screenery"))
  private let directory: URL
  private var file: URL { directory.appending(path: "playback.json") }
  private var watcher: DispatchSourceFileSystemObject?

  init(directory: URL) { self.directory = directory }

  func read() throws -> PlaybackState {
    try JSONDecoder().decode(PlaybackState.self, from: Data(contentsOf: file))
  }

  // Hold the same exclusive claim as change() through the system call.
  // A rotation queued before Restore must never reinstall an obsolete still.
  func withCurrentWallpaper(_ expected: PlaybackState, perform: () throws -> Void) throws {
    var problem: NSError?
    var failure: Error?
    NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &problem) { url in
      do {
        let current = try JSONDecoder().decode(PlaybackState.self, from: Data(contentsOf: url))
        guard current.managesStill == expected.managesStill,
          current.lockBackground == expected.lockBackground, current.revision == expected.revision
        else { return }
        try perform()
      } catch { failure = error }
    }
    if let error = failure ?? problem { throw error }
  }

  /// Only the editor migrates version 1.0 preferences. Never seed a fresh
  /// default over a saved scene just because a new player has launched.
  func prepare(defaults: UserDefaults = .standard) throws -> PlaybackState {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return try write(initial: PlaybackState(migrating: defaults)) { _ in }
  }

  @discardableResult
  func change(_ mutation: (inout PlaybackState) -> Void) throws -> PlaybackState {
    try write(initial: nil, mutation)
  }

  private func write(initial: PlaybackState?, _ mutation: (inout PlaybackState) -> Void) throws
    -> PlaybackState
  {
    var problem: NSError?
    var result: Result<PlaybackState, Error>?
    // A player menu click and an editor save can arrive together. Update only
    // the requested fields while holding a cross-process write claim.
    NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &problem) { url in
      result = Result {
        let old: PlaybackState?
        do {
          old = try JSONDecoder().decode(PlaybackState.self, from: Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
          old = nil
        }
        guard var next = old ?? initial else { throw CocoaError(.fileReadNoSuchFile) }
        mutation(&next)
        guard
          next.scene.isValid && next.lockScene?.isValid != false && next.saved.allSatisfy(\.isValid)
        else {
          throw CocoaError(.fileWriteInvalidFileName)
        }
        if next != old { try JSONEncoder().encode(next).write(to: url, options: .atomic) }
        return next
      }
    }
    if let problem { throw problem }
    guard let result else { throw CocoaError(.fileWriteUnknown) }
    return try result.get()
  }

  /// Watch the directory because an atomic replace changes the file inode.
  /// No timer or continuous IPC is needed when the recipe stays unchanged.
  func observe(_ onChange: @escaping () -> Void) throws {
    let descriptor = open(directory.path, O_EVTONLY)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: descriptor, eventMask: .write, queue: .main)
    source.setEventHandler(handler: onChange)
    source.setCancelHandler { close(descriptor) }
    watcher?.cancel()
    watcher = source
    source.resume()
  }

  deinit { watcher?.cancel() }
}
