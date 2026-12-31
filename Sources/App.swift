import AVFoundation
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class Murmur: NSObject, NSApplicationDelegate, ObservableObject, NSWindowDelegate {
  enum Phase { case loading, idle, starting, listening, finishing, editing, preview, broken }
  @Published var phase: Phase = .loading {
    didSet {
      if phase == .idle || phase == .broken {
        shortcut.reset()
        context = WritingContext(app: "Dictation")
        origin = nil
      }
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
  let chatGPT = ChatGPT()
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
  private var recoveringInput = false
  private let shortcut = Shortcut()
  @Published var shortcutReady = false
  @Published var handsFree = false
  @Published var lastGesture = "Waiting for Fn"
  private var capture: Capture?
  private var started = 0.0
  private var pending: Taps.Action?
  @Published private(set) var formatting = false
  private var preview: EditPreview?
  private var editTask: Task<Void, Never>?
  private var skipFormatting: (() -> Void)?
  private var origin: Destination?
  private var context = WritingContext(app: "Dictation")
  static let threadLimit: Int = {
    var count: Int32 = 0
    var size = MemoryLayout.size(ofValue: count)
    if sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 {
      return Int(count)
    }
    return max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
  }()
  @Published var beam = min(16, max(1, UserDefaults.standard.object(forKey: "beam") as? Int ?? 4)) {
    didSet { UserDefaults.standard.set(beam, forKey: "beam") }
  }
  @Published var threads = min(Murmur.threadLimit, max(1, UserDefaults.standard.integer(forKey: "threads"))) {
    didSet { UserDefaults.standard.set(threads, forKey: "threads") }
  }
  @Published var useContext = UserDefaults.standard.object(forKey: "useContext") as? Bool ?? true {
    didSet { UserDefaults.standard.set(useContext, forKey: "useContext") }
  }
  @Published private(set) var loginStatus = SMAppService.mainApp.status
  @Published private(set) var loginError: String?
  @Published private(set) var loginUpdating = false
  static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

  var loginRegistered: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

  var loginMessage: String? {
    if loginStatus == .requiresApproval { return "Allow Murmur in Login Items to finish setup." }
    return loginError
  }

  func refreshLoginStatus() {
    loginStatus = SMAppService.mainApp.status
  }

  @MainActor
  func setLaunchAtLogin(_ enabled: Bool) {
    guard !loginUpdating else { return }
    refreshLoginStatus()
    guard enabled != loginRegistered else { return }
    loginError = nil
    loginUpdating = true
    Task {
      defer { loginUpdating = false }
      let service = SMAppService.mainApp
      var operationError: NSError?
      do {
        if enabled { try service.register() }
        else { try await service.unregister() }
      } catch {
        operationError = error as NSError
      }

      // The system can publish the new login item shortly after the registration call returns.
      for attempt in 0..<4 {
        refreshLoginStatus()
        if enabled == loginRegistered { return }
        if attempt < 3 { try? await Task.sleep(for: .milliseconds(250)) }
      }

      if enabled {
        loginError = "Couldn’t turn on launch at login. You can add this copy of Murmur under Open at Login in System Settings."
      } else {
        loginError = "Couldn’t turn off launch at login. Remove Murmur from Open at Login in System Settings."
      }
      if let operationError {
        loginError = (loginError ?? "") + " (\(operationError.domain) \(operationError.code))"
      }
    }
  }

  var ready: Bool { trusted && mic == .authorized }
  var now: Double { ProcessInfo.processInfo.systemUptime }
  func applicationDidFinishLaunching(_ notification: Notification) {
    installMainMenu()
    menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    refreshMenu()
    permissions()
    shortcut.editSelection = { [weak self] in self?.editSelection() }
    shortcut.pasteLast = { [weak self] in self?.pasteLast() }
    chatGPT.restore()
    if !ready || UserDefaults.standard.string(forKey: "seenBuild") != Self.build { show() }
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
  func applicationDidBecomeActive(_ notification: Notification) {
    permissions()
    refreshLoginStatus()
  }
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
      if phase == .editing || phase == .preview {
        if action == .cancel {
          editTask?.cancel()
          endEdit(nil)
        } else if phase == .preview, preview?.copy() == true {
          endEdit("Copied • Paste with ⌘V")
        } else {
          shortcut.lock()
        }
        return
      }
      if phase == .finishing, let skipFormatting {
        if action == .finish { skipFormatting() }
        else { shortcut.lock() }
        return
      }
      if phase == .starting {
        pending = action
        return
      }
      end(cancel: action == .cancel)
    }
  }
  @objc func toggle() {
    if phase == .preview {
      handle(.finish)
    } else if phase == .editing {
      handle(.cancel)
    } else if formatting {
      skipFormatting?()
    } else if phase == .listening {
      end(cancel: false)
    } else if phase == .idle {
      shortcut.lock()
      handle(.lock)
    }
  }
  @MainActor private func editSelection() {
    guard phase == .idle, chatGPT.selectionEnabled else { return }
    guard chatGPT.account != nil else {
      hud.notice("Connect ChatGPT in Settings")
      return
    }
    guard let target = Destination.current(), !target.secure else {
      hud.notice("Select text in another app")
      return
    }
    let revision = shortcut.inputRevision
    let unchanged = { self.shortcut.inputRevision == revision }
    phase = .editing
    shortcut.lock()
    // Capture before showing a panel so the editor retains its selection.
    editTask = Task { @MainActor in
      for _ in 0..<180 {
        if !NSEvent.modifierFlags.contains(.control) { break }
        if Task.isCancelled { return }
        try? await Task.sleep(for: .milliseconds(15))
      }
      guard !Task.isCancelled else { return }
      let selection = NSEvent.modifierFlags.contains(.control) ? nil
        : await target.readSelection(unchanged: unchanged)
      guard !Task.isCancelled else { return }
      guard unchanged(), target.app.isActive, !target.secure else {
        self.endEdit("Selection changed • Try again")
        return
      }
      self.editTask = nil
      let card = EditPreview()
      self.preview = card
      self.hud.hide()
      card.present(copy: { [weak self] in self?.handle(.finish) },
        dismiss: { [weak self] in self?.handle(.cancel) })
      if let selection {
        self.proofread(selection, source: target.app.localizedName ?? "Selection", card: card)
      } else {
        let token = NSPasteboard.general.changeCount
        card.requestCopy { [weak self, weak card] in
          guard let self, let card, self.preview === card else { return }
          guard NSPasteboard.general.changeCount != token, let text = Clipboard.manualText() else {
            card.update("Select the text and press ⌘C first.")
            return
          }
          self.proofread(text, source: "Clipboard", card: card)
        }
      }
    }
  }

  @MainActor private func proofread(_ selection: String, source: String, card: EditPreview) {
    guard SelectionEdit.accepts(selection) else {
      endEdit(selection.utf8.count > SelectionEdit.byteLimit
        ? "Over 12 KB • Select a smaller section" : "Select some text first")
      return
    }
    card.manualCopy = nil
    card.update("Waiting for ChatGPT…")
    editTask = Task { @MainActor in
      guard !Task.isCancelled else { return }
      let result = await self.chatGPT.clean(selection, mode: .selection,
        onProgress: { card.update($0) })
      guard !Task.isCancelled else { return }
      guard result.completed, let edit = SelectionEdit.result(result.text) else {
        self.endEdit("Edit failed • Check ChatGPT settings")
        return
      }
      self.editTask = nil
      card.saveFailed = self.history?.add(edit, app: source, duration: nil, cleanup: result.details) != true
      if !card.saveFailed { self.revision += 1 }
      card.update(edit, complete: true, unchanged: edit == SelectionEdit.result(selection))
      self.shortcut.lock()
      self.phase = .preview
    }
  }

  private func endEdit(_ notice: String?) {
    preview?.close()
    preview = nil
    editTask = nil
    phase = .idle
    if let notice { hud.notice(notice) }
  }

  private func start() {
    guard microphoneAllowed() else {
      showMicrophoneNotice()
      return
    }
    if !trusted { permissions() }
    let target = Destination.current()
    guard !IsSecureEventInputEnabled(), target?.secure != true else {
      shortcut.reset()
      hud.notice("Private input • Dictation paused")
      return
    }
    origin = target
    let source = target?.app.localizedName ?? "Murmur"
    context = (useContext ? target?.context() : nil) ?? WritingContext(app: source)
    let title = context.title
    let nearby = context.nearby.trimmingCharacters(in: .whitespacesAndNewlines)
    let hints = Vocabulary.hints(Vocabulary.saved, matching: title + " " + nearby)
    let beam = self.beam
    let threads = self.threads
    phase = .starting
    pending = nil
    hud.begin(locked: handsFree)
    queue.async {
      do {
        try self.decoder.begin(beam: beam, threads: threads, title: title, nearby: nearby, hints: hints)
        DispatchQueue.main.async { self.listen() }
      } catch {
        DispatchQueue.main.async {
          self.phase = .idle
          self.hud.notice(error.localizedDescription)
        }
      }
    }
  }
  private func microphoneAllowed() -> Bool {
    let current = AVCaptureDevice.authorizationStatus(for: .audio)
    if mic != current { mic = current }
    return current == .authorized
  }

  private func showMicrophoneNotice() {
    shortcut.reset()
    hud.microphoneAccess(buttonTitle: mic == .notDetermined ? "Allow access" : "Open Settings") {
      [weak self] in self?.askMic()
    }
  }

  private func listen() {
    guard microphoneAllowed() else {
      queue.async { self.decoder.discard() }
      phase = .idle
      showMicrophoneNotice()
      return
    }
    recoveringInput = false
    attachMicrophone()
  }

  private func attachMicrophone() {
    let audio = Capture(queue, decoder)
    capture = audio
    audio.update = { [weak self, weak audio] text, level in
      guard let self, self.phase == .listening, self.capture === audio else { return }
      if self.window?.occlusionState.contains(.visible) == true { self.signal.update(level) }
      self.hud.meter(self.showPreview ? text : "", level, Int(self.now - self.started))
    }
    audio.failure = { [weak self, weak audio] error in
      guard let self, let audio, self.capture === audio else { return }
      self.end(cancel: true, warning: error.localizedDescription)
    }
    phase = .listening
    if !recoveringInput { started = now }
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
        guard let self, let audio, self.capture === audio else { return }
        self.recoverMicrophone(audio)
      }
    } catch {
      end(cancel: !recoveringInput, warning: error.localizedDescription)
    }
  }
  private func recoverMicrophone(_ audio: Capture) {
    guard phase == .listening, !recoveringInput else {
      end(cancel: false, warning: "Microphone changed")
      return
    }
    if let route { NotificationCenter.default.removeObserver(route) }
    route = nil
    recoveringInput = true
    audio.detach()
    // Keep the decoder and any queued speech. Rebuild the converter for the new device.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak audio] in
      guard let self, let audio, self.capture === audio, self.phase == .listening else { return }
      guard self.microphoneAllowed() else {
        self.end(cancel: true)
        return
      }
      self.attachMicrophone()
    }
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
    let released = now
    let destination = cancel || !trusted ? nil : Destination.current()
    if cancel { hud.hide() }
    let sourceApp = context.app
    let sameInput = origin?.matches(destination) == true
    origin = nil
    audio.stop(cancel: cancel) { result in
      if !self.microphoneAllowed() {
        self.phase = .idle
        self.showMicrophoneNotice()
        return
      }
      if cancel {
        self.phase = .idle
        if let warning { self.hud.notice(warning) } else { self.hud.hide() }
        return
      }
      switch result {
      case .failure(let error):
        self.phase = .idle
        self.hud.notice(error.localizedDescription)
      case .success(let text):
        guard !text.isEmpty else {
          self.phase = .idle
          self.hud.notice(warning ?? "No speech detected")
          return
        }
        guard destination?.secure != true, !IsSecureEventInputEnabled() else {
          self.phase = .idle
          self.hud.notice("Private input • Discarded")
          return
        }
        self.formatAndFinish(text, app: sourceApp, duration: seconds,
          finalization: Int((self.now - released) * 1_000),
          destination: warning == nil && sameInput ? destination : nil)
      }
    }
  }

  private func formatAndFinish(_ text: String, app: String, duration: Int, finalization: Int,
    destination: Destination?
  ) {
    var requestedCleanup: CleanupDetails?
    var requestStart: TimeInterval?
    let task = Task { @MainActor in
      var cleaned = await self.chatGPT.clean(text, context: self.useContext ? self.context : nil, onRequest: { details in
        requestedCleanup = details
        requestStart = self.now
        self.shortcut.lock()
        self.formatting = true
        self.refreshMenu()
        self.hud.formatting()
      }, onFirstText: {
        self.hud.receiving()
      })
      guard !Task.isCancelled else { return }
      self.skipFormatting = nil
      cleaned.details?.finalizationMilliseconds = finalization
      self.finish(cleaned.text, app: app, duration: duration, cleanup: cleaned.details,
        destination: destination)
    }

    skipFormatting = { [weak self] in
      guard let self else { return }
      self.skipFormatting = nil
      task.cancel()
      requestedCleanup?.outcome = "Cleanup skipped with Fn. Original used."
      requestedCleanup?.finalizationMilliseconds = finalization
      if let requestStart {
        requestedCleanup?.milliseconds = Int((self.now - requestStart) * 1_000)
      }
      self.finish(text, app: app, duration: duration, cleanup: requestedCleanup,
        destination: destination)
    }
  }

  private func finish(_ text: String, app: String, duration: Int, cleanup: CleanupDetails?,
    destination: Destination?
  ) {
    // Post the paste before encoding diagnostics or waiting for SQLite to sync.
    let posted = destination?.insert(text, spacing: useContext) == true
    if formatting { formatting = false }
    let saved = history?.add(text, app: app, duration: duration, cleanup: cleanup) == true
    revision += 1
    phase = .idle
    if saved {
      if posted { hud.hide() } else { hud.saved() }
    } else {
      rescue = text
      show()
      hud.notice("History unavailable • Copy text")
    }
  }

  private func installMainMenu() {
    let menu = NSMenu()
    let application = NSMenuItem()
    let applicationMenu = NSMenu(title: "Murmur")
    applicationMenu.addItem(withTitle: "Quit Murmur", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    menu.addItem(application)
    menu.setSubmenu(applicationMenu, for: application)

    let edit = NSMenuItem()
    let editMenu = NSMenu(title: "Edit")
    let undo = editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    undo.target = nil
    let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    for (title, action, key) in MurmurWindow.edits {
      editMenu.addItem(withTitle: title, action: action, keyEquivalent: key)
    }
    menu.addItem(edit)
    menu.setSubmenu(editMenu, for: edit)
    NSApp.mainMenu = menu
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
    let command = phase == .preview ? "Copy Edit    fn" : phase == .editing ? "Cancel Edit    esc" : formatting ? "Use Original    fn" : active ? "Finish & Paste    fn" : "Dictate    fn fn"
    add(command, #selector(toggle)).isEnabled = phase == .preview || phase == .editing || formatting || active || phase == .idle
    add("Copy Last Transcript", #selector(copyLast)).isEnabled = phase == .idle
    _ = add("Open Murmur…", #selector(show), ",")
    menu.addItem(.separator())
    _ = add("Quit Murmur", #selector(quit), "q")
    menuItem.menu = menu
  }
  @objc private func quit() { NSApp.terminate(nil) }
  private func pasteLast() {
    guard phase == .idle, let target = Destination.current(), !target.secure else { return }
    guard let text = history?.page("", voiceOnly: true).first?.text else {
      hud.notice("No transcripts yet")
      return
    }
    if !target.insert(text, spacing: useContext) { hud.notice("Couldn’t paste • Open History") }
  }
  @objc private func copyLast() {
    if let text = history?.page("", voiceOnly: true).first?.text {
      Clipboard.copy(text)
      hud.notice("Copied")
    } else {
      hud.notice("No transcripts yet")
    }
  }
  @objc func show() {
    permissions()
    if window == nil {
      let w = MurmurWindow(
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
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
    if ready { UserDefaults.standard.set(Self.build, forKey: "seenBuild") }
    window = nil
  }
}

// Accessory apps can receive a shortcut in their window without a visible menu bar.
private final class MurmurWindow: NSWindow {
  static let edits: [(String, Selector, String)] = [
    ("Cut", #selector(NSText.cut(_:)), "x"),
    ("Copy", #selector(NSText.copy(_:)), "c"),
    ("Paste", #selector(NSText.paste(_:)), "v"),
    ("Select All", #selector(NSText.selectAll(_:)), "a")
  ]

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if super.performKeyEquivalent(with: event) { return true }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard isKeyWindow, modifiers == .command,
      let key = event.charactersIgnoringModifiers?.lowercased(),
      let edit = Self.edits.first(where: { $0.2 == key })
    else { return false }
    return NSApp.sendAction(edit.1, to: nil, from: self)
  }
}
