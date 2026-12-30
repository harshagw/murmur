import AVFoundation
import SwiftUI
import ServiceManagement

// Inert settings for the preview. Never open the real account or Keychain.
final class ChatGPT: ObservableObject {
  struct Model { let slug, display_name: String }
  let account: String? = "Sample account"
  let models = [Model(slug: "demo", display_name: "Sample model")]
  @Published var model = "demo"
  @Published var dictionary = ""
  @Published var enabled = true
  @Published var instantReplies = false
  let busy = false, signInPending = false, status = ""
  func reloadModels() {}
  func connect() {}
  func disconnect() {}
  func cancelSignIn() {}
}

// A disposable layout harness. No listeners, real history, model or microphone access.
final class Murmur: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate {
  enum Phase { case idle, starting, listening, finishing }
  @Published var phase = Phase.idle
  @Published var showPreview = false
  let signal = Signal()
  let chatGPT = ChatGPT()
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
  let loginUpdating = false, loginMessage: String? = nil
  let loginStatus = SMAppService.Status.notRegistered
  @Published var loginRegistered = false
  func refreshLoginStatus() {}
  func setLaunchAtLogin(_ enabled: Bool) { loginRegistered = enabled }
  var formatting: Bool { phase == .finishing }
  let ready = true, shortcutReady = true, trusted = true
  var message = "", rescue = "", lastGesture = "Waiting for Fn"
  var mic = AVAuthorizationStatus.authorized
  var revision = 0, handsFree = true
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  lazy var history = try? History(root)
  var w: NSWindow!
  var hud = HUD()
  var timer: Timer?
  func applicationDidFinishLaunching(_ notification: Notification) {
    let samples = [
      ("Mail", "Thanks for the notes. I’ll send the updated proposal after lunch.", 9),
      (
        "Notes",
        "Idea for the recording indicator — let the waveform settle into a tiny dot when you finish speaking.",
        14
      ),
      (
        "Cursor",
        "Can we move the audio conversion off the main thread and reuse the existing buffers?", 12
      ),
      (
        "Slack",
        "Let’s meet at four. I’ll bring the new prototype so we can try it on both machines.", 10
      ),
    ]
    for (app, text, time) in samples { _ = history?.add(text, app: app, duration: time) }
    w = NSWindow(
      contentRect: .init(x: 0, y: 0, width: 666, height: 628),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    w.title = "Murmur Design"
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.delegate = self
    let view = NSHostingView(rootView: Library(app: self))
    view.sizingOptions = []
    w.contentView = view
    w.center()
    #if PROOF
    let target = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Design")
    func render(_ name:String) {
      view.layoutSubtreeIfNeeded()
      guard let image = view.bitmapImageRepForCachingDisplay(in:view.bounds) else {return}
      view.cacheDisplay(in:view.bounds,to:image)
      try? image.representation(using:.png, properties:[:])?.write(to:target.appendingPathComponent(name+".png"))
    }
    w.appearance = NSAppearance(named:.darkAqua)
    w.orderBack(nil)
    DispatchQueue.main.asyncAfter(deadline:.now()+0.9) {
      render("History-dark")
      self.w.appearance = NSAppearance(named:.aqua)
      DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
        render("History-light")
        self.w.close()
      }
    }
    #else
    w.makeKeyAndOrderFront(nil)
    #endif
  }
  func windowWillClose(_ notification: Notification) {
    try? FileManager.default.removeItem(at: root)
    NSApp.terminate(nil)
  }
  func permissions() {}
  func settings(_ key: String) {}
  func askMic() {}
  func toggle() {
    if phase == .idle {
      phase = .listening
      hud.begin(locked: true)
      var i = 0
      timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
        guard let self else { return }
        i += 1
        let level = Float(abs(sin(Double(i) * 0.34) * cos(Double(i) * 0.134)))
        self.signal.update(level)
        self.hud.meter("", level, i * 8 / 100)
        if i == 130 { self.toggle() }
      }
    } else if phase == .listening {
      timer?.invalidate()
      signal.rest()
      phase = .finishing
      hud.formatting()
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        guard self.formatting else { return }
        self.hud.receiving()
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        if self.formatting { self.toggle() }
      }
    } else {
      timer?.invalidate()
      phase = .idle
      signal.rest()
      hud.saved()
    }
  }
}
let application = NSApplication.shared
let delegate = Murmur()
application.delegate = delegate
application.run()
