import SwiftUI

@main
@MainActor
final class ScreeneryApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private var gallery: NSWindow?
  private let studio = Studio.shared
  static func main() {
    let app = NSApplication.shared
    let delegate = ScreeneryApp()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let appMenu = NSMenu()
    let edit = NSMenu(title: "Edit")
    for (name, action, key) in [
      ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
      ("Select All", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: key)
    }
    let main = NSMenu()
    for submenu in [appMenu, edit] {
      let item = NSMenuItem()
      item.submenu = submenu
      main.addItem(item)
    }
    appMenu.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    appMenu.addItem(
      withTitle: "Quit Screenery", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    NSApp.mainMenu = main
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(settings), name: .screeneryPreferences, object: nil,
      suspensionBehavior: .deliverImmediately)
    let launchedAtLogin =
      NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?
      .enumCodeValue == keyAELaunchedAsLogInItem
    do {
      try studio.connect()
      studio.launchPlayer { [weak self] in
        guard let self, launchedAtLogin, gallery == nil else { return }
        if studio.error == nil { NSApp.terminate(nil) } else { show() }
      }
      if !launchedAtLogin {
        show()
        if CommandLine.arguments.contains("--settings") {
          DispatchQueue.main.async { self.settings() }
        }
      }
    } catch {
      show()
      studio.error = "Couldn’t load wallpaper settings. \(error.localizedDescription)"
    }
  }

  @objc private func settings() {
    show()
    if !studio.creating && !studio.saving { studio.settings = true }
  }

  func applicationWillTerminate(_ notification: Notification) {
    studio.preserveDraft()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  @objc func show() {
    if gallery == nil {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1056, height: 732),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      window.title = "Screenery"
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.appearance = NSAppearance(named: .darkAqua)
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.contentView = NSHostingView(rootView: Gallery(model: studio))
      window.minSize = NSSize(width: 888, height: 620)
      window.center()
      gallery = window
    }
    studio.visible = true
    gallery?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowWillClose(_ notification: Notification) {
    studio.visible = false
    gallery = nil
    LandscapeView.releasePreviews()
  }
  func windowDidChangeOcclusionState(_ notification: Notification) {
    studio.visible = gallery?.occlusionState.contains(.visible) == true
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    studio.refresh()
    show()
    return true
  }
}
