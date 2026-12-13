import Foundation

// All fixtures stay in memory. No API credential or network connection is needed.
@main
struct RecipeTests {
  static func main() throws {
    let presets = Scene.presets
    precondition(Set(presets.map(\.id)).count == presets.count)
    let prompts = ["Sakura", "Temple", "Chinese waterfall", "Samurai"]
    precondition(presets.count == prompts.count)
    for (index, preset) in presets.enumerated() {
      let data = try JSONEncoder().encode(preset)
      let copy = try JSONDecoder().decode(Scene.self, from: data)
      precondition(copy == preset && preset.isValid && preset.kind == index)
      let next = Composer.local(prompts[index], from: presets[(index + 1) % presets.count])
      precondition(next.kind == index && next.weather == preset.weather && next.id != preset.id)
      for weather in Scene.weathers {
        let variant = Composer.local(weather, from: preset)
        precondition(variant.isValid && variant.kind == index && variant.weather == weather)
      }
    }

    let dusk = Composer.local("Snow at the TEMPLE, at dusk!", from: presets[0])
    precondition(dusk.kind == 1 && dusk.weather == "snow" && dusk.night == 0.48)
    let edit = Composer.local("More! Half speed. Follow the sun. Blue.", from: dusk)
    precondition(edit.automatic && edit.hue != 0 && edit.intensity > dusk.intensity)
    precondition(edit.speed == 0.5 && edit.id != dusk.id && edit.weather == dusk.weather)
    let clear = Composer.local("Without snow at midnight", from: edit)
    precondition(clear.weather == "none" && !clear.automatic && clear.night == 1)
    precondition(clear.hue == edit.hue && clear.speed == edit.speed && clear.kind == dusk.kind)
    var scene = clear
    for _ in 0..<20 { scene = Composer.local("More, faster, darker", from: scene) }
    precondition(scene.speed == 2 && scene.intensity == 2 && scene.night == 1)
    for _ in 0..<20 { scene = Composer.local("Less, slower, brighter", from: scene) }
    precondition(scene.speed == 0.3 && scene.intensity == 0 && scene.night == 0)
    let reset = Composer.local("reset", from: scene)
    precondition(reset.weather == "rain" && reset.hue == 0 && reset.speed == 1)

    let original = try JSONEncoder().encode(edit)
    var recipe = try JSONSerialization.jsonObject(with: original) as! [String: Any]
    recipe.removeValue(forKey: "id")
    let payload = try JSONSerialization.data(withJSONObject: recipe)
    var parsed = try Composer.parse(payload)
    precondition(parsed.id != edit.id)
    parsed.id = edit.id
    precondition(parsed == edit)
    precondition((try? Composer.parse(original)) == nil, "Remote recipes cannot supply an ID")
    precondition((try? Composer.parse(Data("{}".utf8))) == nil)
    precondition((try? Composer.parse(payload + Data(repeating: 32, count: 4097))) == nil)
    let hostile: [(String, Any)] = [
      ("kind", -1), ("kind", presets.count), ("kind", 0.5), ("speed", 0.29), ("speed", 2.1),
      ("intensity", -1), ("intensity", 3), ("hue", -181), ("hue", 181), ("night", 1.01),
      ("night", -0.01), ("weather", "script"), ("seed", -1), ("seed", 2_147_483_648),
      ("name", " \t"), ("name", "a\nb"), ("name", String(repeating: "x", count: 49)),
      ("automatic", "true"), ("speed", NSNull()), ("kind", false),
    ]
    for (field, value) in hostile {
      var bad = recipe
      bad[field] = value
      let remote = try JSONSerialization.data(withJSONObject: bad)
      precondition((try? Composer.parse(remote)) == nil, "Remote accepted \(field) = \(value)")
      bad["id"] = edit.id.uuidString
      let stored = try JSONSerialization.data(withJSONObject: bad)
      precondition(
        (try? JSONDecoder().decode(Scene.self, from: stored)) == nil,
        "Local storage accepted \(field) = \(value)")
    }
    recipe["command"] = "unexpected"
    let extra = try JSONSerialization.data(withJSONObject: recipe)
    precondition((try? Composer.parse(extra)) == nil)

    func envelope(_ status: String, _ type: String, _ text: String) throws -> Data {
      let content = [["type": type, "text": text]]
      let output: [[String: Any]] = [
        ["type": "reasoning"], ["type": "message", "content": content],
      ]
      return try JSONSerialization.data(withJSONObject: ["status": status, "output": output])
    }
    let text = String(decoding: payload, as: UTF8.self)
    let request = Composer.chatRequest("Make it snow", from: edit)
    precondition(
      request.hasSuffix("My edit: Make it snow") && !request.contains(edit.id.uuidString))
    let embedded = request.components(separatedBy: "Current scene: ").last!.split(separator: "\n")[
      0]
    for answer in [String(embedded), text, "  ```json\n\(text)\n```\n"] {
      var imported = try Composer.importReply(answer)
      precondition(imported.id != edit.id)
      imported.id = edit.id
      precondition(imported == edit)
    }
    for badReply in [
      text + " trailing text", String(decoding: extra, as: UTF8.self),
      text + String(repeating: " ", count: 8193),
    ] {
      precondition((try? Composer.importReply(badReply)) == nil)
    }
    var reply = try Composer.parseResponse(envelope("completed", "output_text", text))
    reply.id = edit.id
    precondition(reply == edit)
    for failure in [
      try envelope("incomplete", "output_text", text),
      try envelope("completed", "refusal", text),
      try envelope("completed", "output_text", "invalid JSON"),
      try envelope("completed", "output_text", String(decoding: extra, as: UTF8.self)),
      Data("not a response".utf8),
    ] {
      precondition((try? Composer.parseResponse(failure)) == nil)
    }
    print("Passed preset, offline refinement, recipe validation and Responses fixture tests.")
  }
}
