import SwiftUI

private let accent = Color(red: 1, green: 0.68, blue: 0.56)
private let panel = Color(red: 0.107, green: 0.109, blue: 0.128)

struct CanvasView: NSViewRepresentable {
  let scene: Scene
  let play: Bool
  func makeNSView(context: Context) -> LandscapeView {
    LandscapeView(frame: NSRect(x: 0, y: 0, width: 720, height: 450), scene: scene)
  }
  func updateNSView(_ v: LandscapeView, context: Context) {
    v.update(scene)
    v.play(play)
  }
  static func dismantleNSView(_ v: LandscapeView, coordinator: ()) { v.play(false) }
}

struct Gallery: View {
  @ObservedObject var model: Studio
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var asleep = false
  private var draft: Scene { model.draft }
  private var current: Bool { draft == model.active && model.managesStill }
  var body: some View {
    HStack(spacing: 0) {
      if !model.expanded { library.frame(width: 224) }
      VStack(spacing: 18) {
        if !model.expanded { heading }
        preview
        if !model.expanded { controls }
      }
      .padding(model.expanded ? 0 : 26)
      .padding(.top, model.expanded ? 0 : 10)
    }
    .background(Color(red: 0.066, green: 0.068, blue: 0.084))
    .foregroundStyle(.white)
    .tint(accent)
    .ignoresSafeArea()
    .preferredColorScheme(.dark)
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
    ) { _ in asleep = true }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
    ) { _ in asleep = false }
    .onExitCommand { model.expanded = false }
    .sheet(isPresented: $model.settings) { Preferences(model: model) }
    .sheet(isPresented: $model.creating) { CreateView(model: model) }
    .sheet(isPresented: $model.saving) { SaveView(model: model, name: draft.name) }
    .alert(
      "Screenery",
      isPresented: Binding(
        get: { model.error != nil && !model.settings && !model.creating && !model.saving },
        set: { if !$0 { model.error = nil } })
    ) {
      Button("OK") { model.error = nil }
    } message: {
      Text(model.error ?? "")
    }
  }

  private var library: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 8) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
          width: 36, height: 36)
        Text("Screenery").font(.system(size: 21, weight: .semibold, design: .rounded))
      }.padding(.top, 36).padding(.leading, 12)
      ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          Text("Landscapes").font(.headline).foregroundStyle(.secondary)
          ForEach(Scene.presets) { scene in card(scene) }
          if !model.saved.isEmpty {
            Text("Saved").font(.headline).foregroundStyle(.secondary).padding(.top, 8)
            ForEach(model.saved) { scene in
              card(scene).contextMenu {
                Button("Remove from saved", role: .destructive) { model.forget(scene) }
              }
            }
          }
        }.padding(.horizontal, 17).padding(.vertical, 3)
      }
      HStack {
        Button {
          model.creating = true
        } label: {
          Label("Create scene", systemImage: "wand.and.stars").font(.headline).foregroundStyle(
            accent)
        }
        Spacer()
        icon("gearshape", "Settings") { model.settings = true }
      }.buttonStyle(.plain).padding(.horizontal, 20).padding(.bottom, 18)
    }.background(panel)
  }
  private func card(_ scene: Scene) -> some View {
    let selected =
      draft.id == scene.id
      || (!model.saved.contains(where: { $0.id == draft.id })
        && Scene.presets[scene.kind].id == scene.id && scene.kind == draft.kind)
    return Button {
      model.draft = scene
    } label: {
      ZStack(alignment: .bottomLeading) {
        if let image = LandscapeView.image(scene.kind, pixels: 440, hue: scene.hue) {
          Image(decorative: image, scale: 1).resizable().scaledToFill().frame(
            width: 190, height: 108
          ).clipped()
        }
        LinearGradient(
          colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
        HStack {
          Text(scene.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
          Spacer()
          if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent) }
        }.padding(11)
      }.frame(width: 190, height: 108).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
          RoundedRectangle(cornerRadius: 12).strokeBorder(
            selected ? accent : .white.opacity(0.1), lineWidth: selected ? 2 : 1))
    }.buttonStyle(.plain).accessibilityLabel(scene.name).accessibilityAddTraits(
      selected ? .isSelected : [])
  }

  private var heading: some View {
    HStack(spacing: 14) {
      Text(draft.name).font(.system(size: 32, weight: .medium, design: .serif)).lineLimit(1)
        .minimumScaleFactor(0.7)
      Spacer()
      icon("bookmark", "Save a copy") { model.saving = true }
      Button {
        model.apply(draft)
      } label: {
        Label(
          current && !model.paused ? "On desktop" : "Set wallpaper",
          systemImage: current && !model.paused ? "checkmark" : "desktopcomputer"
        )
        .font(.headline).foregroundStyle(current && !model.paused ? accent : Color.black)
        .padding(.horizontal, 16).frame(height: 34)
        .background(current && !model.paused ? accent.opacity(0.12) : accent, in: Capsule())
      }.buttonStyle(.plain).accessibilityHint("Applies this landscape to all displays")
    }.frame(height: 42)
  }
  private func icon(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 16, weight: .medium)).frame(
        width: 32, height: 32
      ).contentShape(Rectangle())
    }
    .buttonStyle(.plain).help(title).accessibilityLabel(title)
  }
  private var preview: some View {
    CanvasView(scene: draft, play: model.previewing && model.visible && !reduced && !asleep)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityLabel("Preview of \(draft.name)")
      .overlay(alignment: .bottomTrailing) {
        HStack(spacing: 4) {
          if !reduced {
            icon(
              model.previewing ? "pause.fill" : "play.fill",
              model.previewing ? "Pause preview" : "Play preview"
            ) { model.previewing.toggle() }
          }
          icon(
            model.expanded
              ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
            model.expanded ? "Exit preview" : "Expand preview"
          ) { model.expanded.toggle() }
        }.padding(4).background(.black.opacity(0.55), in: Capsule()).padding(14)
      }
      .clipShape(RoundedRectangle(cornerRadius: model.expanded ? 0 : 17))
  }
  private var controls: some View {
    VStack(spacing: 16) {
      HStack {
        Label("Atmosphere", systemImage: "slider.horizontal.3").font(.headline)
        Spacer()
        Picker("Weather", selection: $model.draft.weather) {
          ForEach(Scene.weathers, id: \.self) { Text($0.capitalized).tag($0) }
        }.labelsHidden().frame(width: 116)
        Divider().frame(height: 18).padding(.horizontal, 6)
        Toggle("Follow daylight", isOn: $model.draft.automatic).toggleStyle(.switch).controlSize(
          .small)
      }
      HStack(spacing: 24) {
        slider("Speed", $model.draft.speed, 0.3...2, String(format: "%.1f×", draft.speed))
        slider("Density", $model.draft.intensity, 0...2, "\(Int(draft.intensity*100))%")
          .disabled(draft.weather == "none")
        slider("Hue", $model.draft.hue, -180...180, "\(Int(draft.hue))°")
        slider(
          "Night", $model.draft.night, 0...1, draft.automatic ? "Auto" : "\(Int(draft.night*100))%"
        ).disabled(draft.automatic)
      }
    }.padding(18).background(panel, in: RoundedRectangle(cornerRadius: 16))
  }
  private func slider(
    _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ readout: String
  ) -> some View {
    VStack(spacing: 5) {
      HStack {
        Text(label)
        Spacer()
        Text(readout).monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(value: value, in: range).controlSize(.small)
        .accessibilityLabel(label)
    }
  }
}

private struct Preferences: View {
  @ObservedObject var model: Studio
  @State private var key = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      Text("Settings").font(.title.bold())
      Text("Desktop").font(.headline)
      Picker(
        "Rotate backgrounds", selection: Binding(get: { model.rotation }, set: model.setRotation)
      ) {
        Text("Off").tag(Rotation?.none)
        ForEach(Rotation.allCases, id: \.self) { interval in
          Text(interval.label).tag(Optional(interval))
        }
      }
      Text(
        "The menu bar player cycles through presets and saved scenes while the gallery is closed."
      )
      .foregroundStyle(.secondary)
      Toggle(
        "Start wallpaper at login",
        isOn: Binding(get: { model.login }, set: { model.changeLogin($0) }))
      Divider()
      Text("Lock screen and screen saver").font(.headline)
      Menu {
        Button("Match desktop") { model.setLock(nil) }
        Divider()
        ForEach(Scene.presets + model.saved) { scene in
          Button(scene.name) { model.setLock(scene) }
        }
      } label: {
        Text(model.lockScene?.name ?? "Match desktop")
      }
      if !model.managesStill {
        Text("Choose a background above to apply it to the system wallpaper.").foregroundStyle(
          .secondary)
      }
      Text(
        "Screenery sets a still on each Space you visit. macOS controls what appears when locked. If the player stops, the desktop shows that still."
      )
      .foregroundStyle(.secondary)
      HStack {
        Button("Set up screen saver…") { model.openSaver() }
        if model.backup {
          Button("Restore wallpaper") { model.restore() }
        }
      }
      Text("Choose Screenery under Wallpaper → Screen Saver.").foregroundStyle(.secondary)
      Divider()
      Text("OpenAI").font(.headline)
      Text(
        "Optional. Only OpenAI mode sends your description and scene settings. API usage is billed separately from ChatGPT. Your key stays in Keychain."
      ).foregroundStyle(.secondary)
      HStack {
        SecureField(model.hasKey ? "Replace API key" : "OpenAI API key", text: $key)
        Button("Save key") {
          model.configureKey(key)
          key = ""
        }.disabled(key.isEmpty)
        if model.hasKey { Button("Remove") { model.configureKey(nil) } }
      }
      if let message = model.error { Text(message).foregroundStyle(.orange) }
      HStack {
        Spacer()
        Button("Done") {
          model.error = nil
          model.settings = false
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 500).onAppear { model.refresh() }
  }
}

private struct SaveView: View {
  @ObservedObject var model: Studio
  @State var name: String
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Save a copy").font(.title2.bold())
      TextField("Scene name", text: $name)
      if let error = model.error { Text(error).foregroundStyle(.orange) }
      HStack {
        Spacer()
        Button("Cancel") {
          model.saving = false
          model.error = nil
        }.keyboardShortcut(.cancelAction)
        Button("Save") {
          model.error = nil
          model.save(name)
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 350)
  }
}

private struct CreateView: View {
  @ObservedObject var model: Studio
  @State private var prompt = ""
  @State private var mode = 0
  @State private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Create a scene").font(.title.bold())
      Text(
        "Start with \(model.draft.name) or name another landscape. Change the light, colour, speed or weather."
      ).foregroundStyle(.secondary)
      Picker("Mode", selection: $mode) {
        Text("On this Mac").tag(0)
        Text("ChatGPT").tag(1)
        Text("OpenAI API").tag(2)
      }.pickerStyle(.segmented).labelsHidden().onChange(of: mode) { model.error = nil }
      TextField("Snow at the temple at dusk, half speed", text: $prompt, axis: .vertical).lineLimit(
        3...6
      ).textFieldStyle(.roundedBorder)
      if mode == 0 {
        Text(
          "Offline keywords include sakura, temple, mist, samurai, rain, petals, snow, fireflies, embers, slower, blue and midnight."
        ).foregroundStyle(.secondary)
      }
      if mode == 1 {
        Text(
          "Copy the request, paste it in ChatGPT, then copy the JSON reply and choose Import reply."
        ).foregroundStyle(.secondary)
        Button(copied ? "Copy again and open ChatGPT" : "Copy request and open ChatGPT") {
          let pb = NSPasteboard.general
          pb.clearContents()
          pb.setString(Composer.chatRequest(prompt, from: model.draft), forType: .string)
          copied = true
          NSWorkspace.shared.open(URL(string: "https://chatgpt.com/")!)
        }.disabled(prompt.isEmpty || prompt.count > 1000)
      }
      if mode == 2 {
        Text(
          model.hasKey
            ? "Sends this prompt and the current scene recipe to OpenAI."
            : "Add your API key in Settings to enable this mode."
        ).foregroundStyle(.secondary)
      }
      if let error = model.error { Text(error).foregroundStyle(.orange) }
      HStack {
        if model.busy { ProgressView().controlSize(.small) }
        Spacer()
        Button("Cancel") {
          model.error = nil
          model.creating = false
        }.keyboardShortcut(.cancelAction)
        Button(mode == 1 ? "Import reply" : "Preview") {
          model.error = nil
          if mode == 1 {
            model.attempt {
              let json = NSPasteboard.general.string(forType: .string) ?? ""
              model.draft = try Composer.importReply(json)
              model.creating = false
            }
          } else {
            Task { await model.generate(prompt, online: mode == 2) }
          }
        }.keyboardShortcut(.defaultAction).disabled(
          mode != 1 && (prompt.isEmpty || prompt.count > 1000 || (mode == 2 && !model.hasKey)))
      }
    }.padding(24).frame(width: 500).onAppear { model.refresh() }.disabled(model.busy)
      .interactiveDismissDisabled(model.busy)
  }
}
