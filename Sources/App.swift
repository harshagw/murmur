import AVFoundation
import Carbon.HIToolbox
import SwiftUI

final class Murmur: NSObject, NSApplicationDelegate, ObservableObject, NSWindowDelegate {
  enum Phase { case loading, idle, starting, listening, finishing, broken }
  @Published var phase: Phase = .loading {
    didSet {
      if phase == .idle || phase == .broken { shortcut.reset() }
      refreshMenu()
    }
  }
  @Published var message = "Warming up English…"
  @Published var trusted = AXIsProcessTrusted()
  @Published var mic = AVCaptureDevice.authorizationStatus(for: .audio)
  @Published var revision = 0
  @Published var rescue = ""
  let history = try? History(
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Murmur"))
  let queue = DispatchQueue(label: "local.murmur.audio", qos: .userInitiated)
  let decoder = Decoder()
  let hud = HUD()
  let signal = Signal()
  @Published var showPreview = UserDefaults.standard.bool(forKey: "showPreview") {
    didSet {
      UserDefaults.standard.set(showPreview, forKey: "showPreview")
      if !showPreview { hud.redact() }
      let enabled = showPreview
      queue.async { self.decoder.previewEnabled = enabled }
    }
  }
  private var menuItem: NSStatusItem!
  private var window: NSWindow?
  private var route: Any?
  private let shortcut = Shortcut()
  @Published var shortcutReady = false
  @Published var handsFree = false
  @Published var lastGesture = "Waiting for Fn"
  private var capture: Capture?
  private var started = 0.0
  private var pending: Taps.Action?
  private var origin: NSRunningApplication?
  var ready: Bool { trusted && mic == .authorized }
  var now: Double { ProcessInfo.processInfo.systemUptime }
  func applicationDidFinishLaunching(_ notification: Notification) {
    menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    refreshMenu()
    permissions()
    if !ready || UserDefaults.standard.string(forKey: "seenBuild") != "4" { show() }
    let preview = showPreview
    queue.async {
      self.decoder.previewEnabled = preview
      do {
        try self.decoder.load(Bundle.main.resourceURL!)
        DispatchQueue.main.async {
          self.phase = .idle
          self.message = "Ready"
        }
      } catch {
        DispatchQueue.main.async {
          self.phase = .broken
          self.message = error.localizedDescription
          self.show()
        }
      }
    }
  }
  func applicationDidBecomeActive(_ notification: Notification) { permissions() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func permissions() {
    trusted = AXIsProcessTrusted()
    mic = AVCaptureDevice.authorizationStatus(for: .audio)
    shortcut.action = { [weak self] action in self?.handle(action) }
    shortcut.feedback = { [weak self] in self?.lastGesture = $0 }
    shortcutReady = shortcut.install(trusted: trusted)
  }
  func askMic() {
    if mic == .notDetermined {
      AVCaptureDevice.requestAccess(for: .audio) { _ in
        DispatchQueue.main.async { self.permissions() }
      }
    } else {
      settings("Privacy_Microphone")
    }
  }
  func settings(_ section: String) {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?" + section)!)
  }
  private func handle(_ action: Taps.Action) {
    switch action {
    case .hold, .lock:
      guard phase == .idle else {
        shortcut.reset()
        return
      }
      handsFree = action == .lock
      start()
    case .cancel, .finish:
      if phase == .starting {
        pending = action
        return
      }
      end(cancel: action == .cancel)
    }
  }
  @objc func toggle() {
    if phase == .listening {
      end(cancel: false)
    } else if phase == .idle {
      shortcut.lock()
      handle(.lock)
    }
  }
  private func start() {
    if !ready { permissions() }
    guard mic == .authorized else {
      shortcut.reset()
      show()
      return
    }
    guard !IsSecureEventInputEnabled(), Destination.current()?.secure != true else {
      shortcut.reset()
      hud.notice("Private input • Dictation paused")
      return
    }
    origin = NSWorkspace.shared.frontmostApplication
    phase = .starting
    pending = nil
    hud.begin(locked: handsFree)
    queue.async {
      do {
        try self.decoder.begin()
        DispatchQueue.main.async { self.listen() }
      } catch {
        DispatchQueue.main.async {
          self.phase = .idle
          self.hud.notice(error.localizedDescription)
        }
      }
    }
  }
  private func listen() {
    let audio = Capture(queue, decoder)
    capture = audio
    audio.update = { [weak self, weak audio] text, level in
      guard let self, self.phase == .listening, self.capture === audio else { return }
      if self.window?.occlusionState.contains(.visible) == true { self.signal.update(level) }
      self.hud.meter(self.showPreview ? text : "", level, Int(self.now - self.started))
    }
    audio.failure = { [weak self, weak audio] error in
      guard let self, self.capture === audio else { return }
      self.end(cancel: true, warning: error.localizedDescription)
    }
    phase = .listening
    started = now
    if let pending {
      end(cancel: true, warning: pending == .finish ? "Too short" : nil)
      return
    }
    do {
      try audio.start()
      hud.meter("", 0, 0)
      route = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange, object: audio.engine, queue: .main
      ) { [weak self, weak audio] _ in
        guard let self, self.capture === audio else { return }
        self.end(cancel: false, warning: "Microphone changed")
      }
    } catch { end(cancel: true, warning: error.localizedDescription) }
  }
  private func end(cancel: Bool, warning: String? = nil) {
    guard phase == .listening, let audio = capture else { return }
    if let route {
      NotificationCenter.default.removeObserver(route)
      self.route = nil
    }
    shortcut.reset()
    signal.rest()
    phase = .finishing
    capture = nil
    let seconds = Int(now - started)
    let destination = cancel || !trusted ? nil : Destination.current()
    if cancel { hud.hide() }
    audio.stop(cancel: cancel) { result in
      self.phase = .idle
      if cancel {
        if let warning { self.hud.notice(warning) } else { self.hud.hide() }
        return
      }
      switch result {
      case .failure(let error): self.hud.notice(error.localizedDescription)
      case .success(let text):
        guard !text.isEmpty else {
          self.hud.notice(warning ?? "No speech detected")
          return
        }
        guard destination?.secure != true else {
          self.hud.notice("Private input • Discarded")
          return
        }
        let saved =
          self.history?.add(text, app: self.origin?.localizedName ?? "Dictation", duration: seconds)
          == true
        if warning == nil {
          let dispatched = destination?.insert(text) ?? false
          print("Paste dispatched: \(dispatched)")
        }
        self.revision += 1
        if !saved {
          self.rescue = text
          self.show()
          self.hud.notice("History unavailable • Copy text")

        } else {
          self.hud.hide()
        }
      }
    }
  }
  private func refreshMenu() {
    guard let menuItem else { return }
    let active = phase == .listening
    menuItem.button?.image = NSImage(
      systemSymbolName: active ? "record.circle.fill" : "waveform",
      accessibilityDescription: "Murmur")
    menuItem.button?.contentTintColor = active ? .systemRed : nil
    let menu = NSMenu()
    menu.autoenablesItems = false
    func add(_ name: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
      let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
      item.target = self
      return item
    }
    add(active ? "Finish & Paste    fn" : "Dictate    fn fn", #selector(toggle)).isEnabled =
      active || phase == .idle
    _ = add("Copy Last Transcript", #selector(copyLast))
    _ = add("Open Murmur…", #selector(show), ",")
    menu.addItem(.separator())
    _ = add("Quit Murmur", #selector(quit), "q")
    menuItem.menu = menu
  }
  @objc private func quit() { NSApp.terminate(nil) }
  @objc private func copyLast() {
    if let text = history?.page("").first?.text {
      Clipboard.copy(text)
      hud.notice("Copied")
    } else {
      hud.notice("No transcripts yet")
    }
  }
  @objc func show() {
    permissions()
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 666, height: 628),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      w.title = "Murmur"
      w.isMovableByWindowBackground = true
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.isReleasedWhenClosed = false
      let view = NSHostingView(rootView: Library(app: self))
      view.sizingOptions = []
      w.contentView = view
      w.minSize = NSSize(width: 550, height: 470)
      w.delegate = self
      w.center()
      window = w
    }
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowWillClose(_ notification: Notification) {
    if ready { UserDefaults.standard.set("4", forKey: "seenBuild") }
    window = nil
  }
}
