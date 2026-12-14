import Foundation

struct Scene: Codable, Equatable, Identifiable {
  var id = UUID()
  var name: String
  var kind: Int
  var speed = 1.0
  var intensity = 1.0
  var hue = 0.0
  var night = 0.0
  var automatic = false
  var weather: String
  var seed: Int

  static let weathers = ["petals", "rain", "snow", "embers", "fireflies", "none"]
  static let seeds = 0...2_147_483_647
  static let presets = [
    Scene(
      id: UUID(uuidString: "94F5177D-C28C-4595-803D-D0E150CCE501")!,
      name: "Sakura", kind: 0, weather: "petals", seed: 463),
    Scene(
      id: UUID(uuidString: "94F5177D-C28C-4595-803D-D0E150CCE502")!,
      name: "The Silent Temple", kind: 1, weather: "rain", seed: 674),
    Scene(
      id: UUID(uuidString: "94F5177D-C28C-4595-803D-D0E150CCE503")!,
      name: "Kingdom of Mist", kind: 2, weather: "fireflies", seed: 871),
    Scene(
      id: UUID(uuidString: "94F5177D-C28C-4595-803D-D0E150CCE504")!,
      name: "The Last Summit", kind: 3, weather: "embers", seed: 912),
  ]

  var effectiveNight: Double {
    let hour = Double(Calendar.current.component(.hour, from: Date()))
    return automatic ? min(1, max(0, (abs(hour - 13) - 4) / 4)) : night
  }

  var isValid: Bool {
    Self.presets.indices.contains(kind) && Self.weathers.contains(weather)
      && (0.3...2).contains(speed) && (0...2).contains(intensity)
      && (-180...180).contains(hue) && (0...1).contains(night)
      && Self.seeds.contains(seed) && name.utf8.count <= 192
      && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && name.count <= 48 && name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
  }
}

// Apply the same bounds to files, saved preferences and remote recipes.
extension Scene {
  init(from decoder: Decoder) throws {
    let box = try decoder.container(keyedBy: CodingKeys.self)
    id = try box.decode(UUID.self, forKey: .id)
    name = try box.decode(String.self, forKey: .name)
    kind = try box.decode(Int.self, forKey: .kind)
    speed = try box.decode(Double.self, forKey: .speed)
    intensity = try box.decode(Double.self, forKey: .intensity)
    hue = try box.decode(Double.self, forKey: .hue)
    night = try box.decode(Double.self, forKey: .night)
    automatic = try box.decode(Bool.self, forKey: .automatic)
    weather = try box.decode(String.self, forKey: .weather)
    seed = try box.decode(Int.self, forKey: .seed)
    guard isValid else {
      throw DecodingError.dataCorrupted(
        .init(
          codingPath: decoder.codingPath,
          debugDescription: "Invalid scene settings."))
    }
  }
}
