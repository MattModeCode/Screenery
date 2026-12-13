import Foundation

extension Notification.Name {
  static let screeneryPreferences = Notification.Name("com.mattmodecode.Screenery.showPreferences")
}

/// Only the recipe and library cross the process boundary. Authentication,
/// network requests and system wallpaper restoration stay in the editor.
struct PlaybackState: Codable, Equatable {
  var scene: Scene
  var enabled: Bool
  var paused: Bool
  var saved: [Scene]

  init(migrating defaults: UserDefaults) {
    let decoder = JSONDecoder()
    scene =
      defaults.data(forKey: "current").flatMap { try? decoder.decode(Scene.self, from: $0) }
      ?? Scene.presets[0]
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
        guard next.scene.isValid && next.saved.allSatisfy(\.isValid) else {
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
