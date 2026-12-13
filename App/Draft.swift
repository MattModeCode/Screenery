import Foundation

/// The gallery can exit between edits. Keep a pending preview local to the
/// editor, separate from the last chosen recipe even when playback is off.
struct Draft: Codable {
  var lastSelection: Scene
  var preview: Scene

  init(selection: Scene, restored: Data?) {
    lastSelection = selection
    if let restored, let previous = try? JSONDecoder().decode(Self.self, from: restored),
      previous.lastSelection == selection
    {
      preview = previous.preview
    } else {
      preview = selection
    }
  }

  mutating func follow(_ selection: Scene) {
    if preview == lastSelection { preview = selection }
    lastSelection = selection
  }

  var pending: Data? {
    preview == lastSelection ? nil : try? JSONEncoder().encode(self)
  }
}
