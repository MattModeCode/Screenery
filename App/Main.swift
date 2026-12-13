import SwiftUI

@main
@MainActor
final class ScreeneryApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
  private var status: NSStatusItem!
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
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    status.button?.image = NSImage(
      systemSymbolName: "mountain.2.fill", accessibilityDescription: "Screenery")
    status.button?.toolTip = "Screenery"
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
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
    if let active = studio.active {
      Desktop.shared.setPaused(studio.paused)
      Desktop.shared.start(active)
    }
    let launchedAtLogin =
      NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?
      .enumCodeValue == keyAELaunchedAsLogInItem
    if !launchedAtLogin { show() }
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func item(_ name: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
      let i = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
      i.target = self
      return i
    }
    _ = item("Open Screenery…", #selector(show), "o")
    menu.addItem(.separator())
    for s in Scene.presets + studio.saved {
      let i = item(s.name, #selector(selectScene(_:)))
      i.representedObject = s
      if s == studio.active { i.state = .on }
    }
    menu.addItem(.separator())
    if studio.active != nil {
      _ = item(studio.paused ? "Resume motion" : "Pause motion", #selector(toggle))
      _ = item("Turn off wallpaper", #selector(stop))
    } else {
      _ = item("Turn on wallpaper", #selector(start))
    }
    _ = item("Settings…", #selector(settings), ",")
    menu.addItem(.separator())
    _ = item("Quit Screenery", #selector(quit), "q")
  }
  @objc func toggle() { studio.pause(!studio.paused) }
  @objc func stop() { studio.disable() }
  @objc func start() { studio.apply(studio.draft) }
  @objc func settings() {
    show()
    studio.settings = true
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func selectScene(_ item: NSMenuItem) {
    if let scene = item.representedObject as? Scene { studio.apply(scene) }
  }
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
    show()
    return true
  }
}
