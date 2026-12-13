import Foundation

enum Composer {
  /// Offline edits use the selected recipe as context, including previous edits.
  static func local(_ prompt: String, from source: Scene) -> Scene {
    let words = prompt.prefix(1000).lowercased().split { !$0.isLetter && !$0.isNumber }.map(
      String.init)
    let text = " " + words.joined(separator: " ") + " "
    func has(_ phrases: String...) -> Bool {
      phrases.contains { text.contains(" \($0) ") }
    }
    var scene = source
    if has("sakura", "cherry", "blossoms", "spring", "fuji") { scene.kind = 0 }
    if has("temple", "shrine", "pagoda", "cedars", "lanterns") { scene.kind = 1 }
    if has("mist", "kingdom", "china", "chinese", "karst", "ink", "waterfall", "waterfalls") {
      scene.kind = 2
    }
    if has("samurai", "summit", "warrior", "ronin") { scene.kind = 3 }
    let preset = Scene.presets[scene.kind]
    if scene.kind != source.kind || has("original", "reset") { scene = preset }

    let prior = scene.weather
    if has("blossoms", "petal", "petals") { scene.weather = "petals" }
    if has("rain", "rainy", "raining", "drizzle", "storm", "downpour") { scene.weather = "rain" }
    if has("snow", "snowfall", "snowy", "winter", "snowing", "blizzard") { scene.weather = "snow" }
    if has("fireflies", "firefly", "glowworms", "lights") { scene.weather = "fireflies" }
    if has("embers", "sparks", "fire", "ash") { scene.weather = "embers" }
    if has(
      "none", "clear", "no particles", "no weather", "no \(scene.weather)",
      "without \(scene.weather)")
    {
      scene.weather = "none"
    }
    if prior != scene.weather { scene.intensity = 1 }
    if has("heavy", "storm", "downpour", "dense", "many", "blizzard", "lots") {
      scene.intensity = 1.85
    }
    if has("gentle", "sparse", "drizzle", "few", "light rain", "light snow", "subtle") {
      scene.intensity = 0.45
    }
    if has("more", "heavier", "denser") { scene.intensity = min(2, scene.intensity + 0.4) }
    if has("less", "fewer", "lighter") { scene.intensity = max(0, scene.intensity - 0.4) }
    if has("fast", "windy", "brisk") { scene.speed = 1.6 }
    if has("slow", "calm", "peaceful", "gentle") { scene.speed = 0.6 }
    if has("faster", "double speed") {
      scene.speed = min(2, scene.speed * (has("double speed") ? 2 : 1.3))
    }
    if has("slower", "half speed") {
      scene.speed = max(0.3, scene.speed * (has("half speed") ? 0.5 : 0.75))
    }

    if has("automatic", "auto", "follow the sun", "day and night", "clock") {
      scene.automatic = true
    } else {
      let night: Double?
      if has("midnight", "night", "nighttime", "moonlit", "dark") {
        night = 1
      } else if has("twilight", "dusk", "evening", "sunset") {
        night = 0.48
      } else if has("dawn", "sunrise") {
        night = 0.18
      } else if has("day", "daytime", "morning", "bright", "sunny", "noon") {
        night = 0
      } else if has("darker") {
        night = min(1, scene.night + 0.25)
      } else if has("brighter") {
        night = max(0, scene.night - 0.25)
      } else {
        night = nil
      }
      if let night {
        scene.night = night
        scene.automatic = false
      }
    }

    let colours = [
      "red": 0, "orange": 25, "gold": 43, "golden": 43, "warm": 30,
      "yellow": 55, "green": 120, "jade": 155, "teal": 177, "cyan": 187,
      "blue": 215, "indigo": 245, "cool": 215, "purple": 270,
      "violet": 275, "lavender": 265, "pink": 335, "rose": 345,
    ]
    if let colour = words.reversed().first(where: { colours[$0] != nil }),
      let target = colours[colour]
    {
      let baseHue = [340, 190, 185, 25][scene.kind]
      scene.hue = Double((target - baseHue + 540) % 360 - 180)
    }
    scene.id = UUID()
    scene.seed = Int.random(in: Scene.seeds)
    let mood =
      scene.automatic
      ? "Changing light"
      : scene.night > 0.75
        ? "Midnight"
        : scene.night > 0.25 ? "Dusk" : "Daylight"
    scene.name = "\(preset.name) · \(scene.weather == "none" ? mood : scene.weather.capitalized)"
    return scene
  }

  private static let fields: [String: Any] = [
    "name": ["type": "string"],
    "kind": ["type": "integer", "enum": Array(Scene.presets.indices)],
    "speed": ["type": "number", "minimum": 0.3, "maximum": 2],
    "intensity": ["type": "number", "minimum": 0, "maximum": 2],
    "hue": ["type": "number", "minimum": -180, "maximum": 180],
    "night": ["type": "number", "minimum": 0, "maximum": 1],
    "automatic": ["type": "boolean"],
    "weather": ["type": "string", "enum": Scene.weathers],
    "seed": [
      "type": "integer", "minimum": Scene.seeds.lowerBound, "maximum": Scene.seeds.upperBound,
    ],
  ]

  static func parse(_ data: Data) throws -> Scene {
    guard data.count <= 4096,
      var values = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      Set(values.keys) == Set(fields.keys)
    else { throw Failure.invalid }
    values["id"] = UUID().uuidString
    guard
      let scene = try? JSONDecoder().decode(
        Scene.self, from: JSONSerialization.data(withJSONObject: values))
    else { throw Failure.invalid }
    return scene
  }

  private enum Failure: LocalizedError {
    case invalid, key, prompt, limited, service(Int)
    var errorDescription: String? {
      switch self {
      case .invalid: return "OpenAI didn’t return a valid scene. Try a simpler description."
      case .key: return "Check your OpenAI API key and project access."
      case .prompt: return "Enter a description of up to 1,000 characters."
      case .limited: return "Check your OpenAI usage limits or try again later."
      case .service(let code): return "OpenAI request failed (HTTP \(code)). Try again later."
      }
    }
  }

  static func generate(_ prompt: String, from source: Scene, key: String) async throws -> Scene {
    let description = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...1000).contains(description.count), description.utf8.count <= 4096 else {
      throw Failure.prompt
    }
    let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw Failure.key
    }
    guard source.isValid,
      var current = try JSONSerialization.jsonObject(with: JSONEncoder().encode(source))
        as? [String: Any]
    else { throw Failure.invalid }
    current.removeValue(forKey: "id")
    let input = try JSONSerialization.data(withJSONObject: [
      "current": current, "edit": description,
    ])
    let schema: [String: Any] = [
      "type": "object", "properties": fields, "required": fields.keys.sorted(),
      "additionalProperties": false,
    ]
    let format: [String: Any] = [
      "type": "json_schema", "name": "scene", "strict": true, "schema": schema,
    ]
    let body: [String: Any] = [
      "model": "gpt-5-mini", "store": false, "max_output_tokens": 1024,
      "reasoning": ["effort": "minimal"], "text": ["format": format],
      "instructions": """
      Edit the supplied wallpaper recipe to match the user's description. Preserve unspecified settings.
      Choose the closest landscape. Kind 0 is cherry blossoms, 1 a Japanese temple, 2 Chinese karst
      mountains in mist, 3 a samurai on a summit at sunset. Speed and weather density (intensity)
      use 1 as normal. Hue rotates the palette in degrees. Night is darkness from 0 day to 1 midnight.
      Automatic follows the clock. Turn it off for a fixed time. Seed controls particle placement.
      Give it an evocative plain-text name under 48 characters. Return only recipe data.
      """,
      "input": String(decoding: input, as: UTF8.self),
    ]
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 45
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    let session = URLSession(
      configuration: .ephemeral, delegate: RejectRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.invalid }
    switch status {
    case 200: break
    case 401, 403: throw Failure.key
    case 429: throw Failure.limited
    default: throw Failure.service(status)
    }
    return try parseResponse(data)
  }

  static func parseResponse(_ data: Data) throws -> Scene {
    guard let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      envelope["status"] as? String == "completed",
      let output = envelope["output"] as? [[String: Any]],
      let message = output.first(where: { $0["type"] as? String == "message" }),
      let content = message["content"] as? [[String: Any]], content.count == 1,
      content[0]["type"] as? String == "output_text", let text = content[0]["text"] as? String
    else { throw Failure.invalid }
    return try parse(Data(text.utf8))
  }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

extension Composer {
  static func chatRequest(_ prompt: String, from scene: Scene) -> String {
    let encoded = (try? JSONEncoder().encode(scene)) ?? Data()
    var recipe = (try? JSONSerialization.jsonObject(with: encoded) as? [String: Any]) ?? [:]
    recipe.removeValue(forKey: "id")
    let data = (try? JSONSerialization.data(withJSONObject: recipe)) ?? Data()
    return """
      Edit my Screenery scene. Reply only with one JSON object, exactly the same keys and types.
      kind: 0 Sakura, 1 Japanese temple, 2 Chinese mist and waterfall, 3 samurai at sunset.
      speed 0.3 to 2, intensity 0 to 2, hue -180 to 180 degrees, night 0 to 1, automatic follows daylight.
      weather: petals, rain, snow, fireflies, embers or none. seed integer 0 to 2147483647.
      Give it a new name of 1 to 48 characters. Current scene: \(String(decoding:data,as:UTF8.self))
      My edit: \(prompt)
      """
  }

  static func importReply(_ text: String) throws -> Scene {
    guard text.utf8.count <= 8192 else { throw Failure.invalid }
    let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let json =
      raw.hasPrefix("```") && raw.hasSuffix("```")
      ? raw.split(separator: "\n").dropFirst().dropLast().joined(separator: "\n") : raw
    return try parse(Data(json.utf8))
  }
}
