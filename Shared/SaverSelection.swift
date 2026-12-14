import Foundation

extension Notification.Name {
  static let requestSaverScene = Notification.Name("com.mattmodecode.Screenery.requestScene")
  static let saverScene = Notification.Name("com.mattmodecode.Screenery.saverScene")
}

enum SaverSelection {
  // Keep a single validated recipe alongside the installed saver. The legacy
  // host may have a different home directory from the editor and player.
  static let filename = ".Screenery-scene.json"

  static func save(_ scene: Scene) throws {
    let data = try JSONEncoder().encode(scene)
    let directory = URL.libraryDirectory.appending(path: "Screen Savers")
    if FileManager.default.fileExists(atPath: directory.appending(path: "Screenery.saver").path) {
      try data.write(to: directory.appending(path: filename), options: .atomic)
    }
  }

  static func publish(_ scene: Scene) {
    guard let data = try? JSONEncoder().encode(scene) else { return }
    DistributedNotificationCenter.default().postNotificationName(
      .saverScene, object: data.base64EncodedString(), userInfo: nil, deliverImmediately: true)
  }
}
