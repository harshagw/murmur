import ServiceManagement
import SwiftUI

// A nonactivating panel. Layer animations have no polling loop, and never delay paste.
final class HUD: NSView {
  private var panel: NSPanel?
  private var label = ""
  private enum Activity { case standard, formatting, microphone, saved }
  private var activity = Activity.standard
  private lazy var permissionButton: NSButton = {
    let button = NSButton(title: "", target: self, action: #selector(openMicrophoneAccess))
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.appearance = NSAppearance(named: .darkAqua)
    button.isHidden = true
    button.frame = NSRect(x: 238, y: 23, width: 126, height: 28)
    return button
  }()
  private var microphoneAction: (() -> Void)?
  private let microphoneIcon = NSImage(
    systemSymbolName: "mic.slash.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(paletteColors: [Studio.meter]))
  private var elapsed: Int?
  private var locked = false
  private var dismissal: DispatchWorkItem?
  private var bars: [CALayer] = []
  private var levels = Array(repeating: CGFloat(0), count: 17)
  private var generation = 0
  private var reduce = false
  private var fading = false
  private let lockIcon = NSImage(
    systemSymbolName: "lock.fill", accessibilityDescription: "Hands-free")?
    .withSymbolConfiguration(.init(paletteColors: [Studio.meter]))
  func begin(locked: Bool) {
    self.locked = locked
    show("")
    meter("", 0, 0)
  }
  private func create() {
    let w = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 392, height: 94),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    w.level = .floating
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    w.backgroundColor = .clear
    w.isOpaque = false
    w.hasShadow = false
    w.ignoresMouseEvents = true
    w.hidesOnDeactivate = false
    wantsLayer = true
    w.contentView = self
    for index in levels.indices {
      let bar = CALayer()
      bar.backgroundColor = NSColor.white.cgColor
      bar.cornerRadius = 1.25
      bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: 3)
      bar.position = CGPoint(x: 150 + 4 * index, y: 27)
      layer?.addSublayer(bar)
      bars.append(bar)
    }
    addSubview(permissionButton)
    panel = w
  }
  private func zoom(_ start: CGFloat, _ end: CGFloat, duration: Double) {
    guard let layer, !reduce else { return }
    let x = bounds.midX - bounds.width * layer.anchorPoint.x
    let y = 27 - bounds.height * layer.anchorPoint.y
    func scale(_ factor: CGFloat) -> CATransform3D {
      CATransform3DScale(
        CATransform3DMakeTranslation(x * (1 - factor), y * (1 - factor), 0), factor, factor, 1)
    }
    let transition = CABasicAnimation(keyPath: "transform")
    transition.fromValue = NSValue(caTransform3D: scale(start))
    transition.toValue = NSValue(caTransform3D: scale(end))
    transition.duration = duration
    transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(transition, forKey: "open")
  }
  private func show(_ text: String) {
    generation += 1
    dismissal?.cancel()
    label = text
    elapsed = nil
    activity = .standard
    microphoneAction = nil
    if panel == nil { create() }
    guard let panel else { return }
    reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    panel.ignoresMouseEvents = true
    permissionButton.isHidden = true
    levels = levels.map { _ in 0 }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in bars.enumerated() {
      bar.removeAnimation(forKey: "formatting")
      bar.isHidden = !text.isEmpty
      bar.position = CGPoint(x: 150 + 4 * index, y: 27)
      bar.backgroundColor = NSColor.white.cgColor
      bar.bounds.size.height = 3
    }
    layer?.removeAnimation(forKey: "response")
    layer?.removeAnimation(forKey: "close")
    CATransaction.commit()
    if !panel.isVisible || fading {
      let screen =
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
      if let rect = screen?.visibleFrame {
        panel.setFrameOrigin(NSPoint(x: rect.midX - 196, y: rect.minY + 15))
      }
      panel.orderFrontRegardless()
      zoom(0.78, 1, duration: 0.16)
    }
    fading = false
    needsDisplay = true
  }
  func meter(_ text: String, _ level: Float, _ seconds: Int) {
    if label != text || elapsed != seconds { needsDisplay = true }
    label = text
    elapsed = seconds
    levels.removeFirst()
    levels.append(CGFloat(min(level, 1)))
    CATransaction.begin()
    CATransaction.setDisableActions(reduce)
    CATransaction.setAnimationDuration(0.095)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    for (i, bar) in bars.enumerated() {
      let amount = 1 - abs(CGFloat(i) - 8) / 13
      bar.bounds.size.height = 3 + levels[i] * 19 * amount
      bar.opacity = Float(0.5 + 0.5 * amount)
    }
    CATransaction.commit()
  }
  func redact() {
    if elapsed != nil {
      label = ""
      needsDisplay = true
    }
  }
  func formatting() {
    show("Proofreading…")
    activity = .formatting
    let heights: [CGFloat] = [7, 13, 20, 13, 7]
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, height) in heights.enumerated() {
      let bar = bars[index]
      bar.isHidden = false
      bar.position = CGPoint(x: 93 + 5 * index, y: 36)
      bar.bounds.size.height = height
      bar.backgroundColor = Studio.meter.cgColor
      bar.opacity = 1
      if !reduce {
        let wave = CAKeyframeAnimation(keyPath: "transform.scale.y")
        wave.values = [0.48, 1.0, 0.48]
        wave.keyTimes = [0, 0.48, 1]
        wave.timingFunctions = [
          CAMediaTimingFunction(name: .easeInEaseOut),
          CAMediaTimingFunction(name: .easeInEaseOut)
        ]
        wave.duration = 0.8
        wave.beginTime = bar.convertTime(CACurrentMediaTime(), from: nil) + Double(index) * 0.09
        wave.repeatCount = .infinity
        bar.add(wave, forKey: "formatting")
      }
    }
    CATransaction.commit()
    needsDisplay = true
  }

  func receiving() {
    guard activity == .formatting else { return }
    label = "Receiving edits…"
    needsDisplay = true
    if !reduce {
      let transition = CATransition()
      transition.type = .fade
      transition.duration = 0.15
      layer?.add(transition, forKey: "response")
    }
  }

  func saved() {
    show("Saved to History")
    activity = .saved
    scheduleDismissal(after: 1.25)
  }

  func microphoneAccess(buttonTitle: String, action: @escaping () -> Void) {
    show("Microphone access is off")
    activity = .microphone
    permissionButton.title = buttonTitle
    permissionButton.isHidden = false
    microphoneAction = action
    panel?.ignoresMouseEvents = false
    scheduleDismissal(after: 7)
    needsDisplay = true
  }

  @objc private func openMicrophoneAccess() {
    let action = microphoneAction
    hide()
    action?()
  }

  func hide() {
    guard let panel else { return }
    dismissal?.cancel()
    permissionButton.isHidden = true
    panel.ignoresMouseEvents = true
    microphoneAction = nil
    // Keep the final frame intact during the fade instead of flashing an empty pill.
    for bar in bars { bar.removeAnimation(forKey: "formatting") }
    if reduce {
      label = ""
      elapsed = nil
      panel.orderOut(nil)
      return
    }
    fading = true
    let ticket = generation
    zoom(1, 0.86, duration: 0.105)
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.duration = 0.1
    fade.fillMode = .forwards
    fade.isRemovedOnCompletion = false
    layer?.add(fade, forKey: "close")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in
      guard let self, self.generation == ticket else { return }
      panel.orderOut(nil)
      self.label = ""
      self.elapsed = nil
      self.fading = false
    }
  }
  func notice(_ text: String) {
    show(text)
    scheduleDismissal(after: 2.3)
  }

  private func scheduleDismissal(after seconds: TimeInterval) {
    let ticket = generation
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.generation == ticket else { return }
      self.hide()
    }
    dismissal = work
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  }
  override func draw(_ dirtyRect: NSRect) {
    let live = elapsed != nil
    let expanded = live && !label.isEmpty
    let width: CGFloat
    let height: CGFloat
    switch activity {
    case .saved: (width, height) = (174, 40)
    case .microphone: (width, height) = (368, 58)
    case .formatting: (width, height) = (252, 58)
    case .standard:
      width = expanded ? 370 : live ? 168 : min(380, max(150, CGFloat(label.count) * 7.5 + 44))
      height = expanded ? 80 : 40
    }
    let rect = NSRect(x: (392 - width) / 2, y: 7, width: width, height: height)
    let bg = NSBezierPath(roundedRect: rect, xRadius: 20, yRadius: 20)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
    shadow.shadowBlurRadius = 5
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.set()
    Studio.capsule.setFill()
    bg.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.20).setStroke()
    bg.stroke()
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingHead
    func line(_ text: String, _ box: NSRect, _ size: CGFloat = 13) {
      (text as NSString).draw(
        in: box,
        withAttributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium),
          .foregroundColor: NSColor.white, .paragraphStyle: style,
        ])
    }
    if activity == .formatting || activity == .microphone {
      let x: CGFloat = activity == .formatting ? 128 : 57
      if activity == .microphone {
        microphoneIcon?.draw(in: NSRect(x: 28, y: 28, width: 17, height: 17))
      }
      style.alignment = .left
      line(label, NSRect(x: x, y: 37, width: 174, height: 17), 13)
      let hint = activity == .formatting ? "Fn to use original" : "Allow access to dictate."
      (hint as NSString).draw(in: NSRect(x: x, y: 19, width: 166, height: 16), withAttributes: [
        .font: NSFont.systemFont(ofSize: 11),
        .foregroundColor: NSColor.white.withAlphaComponent(0.65),
        .paragraphStyle: style
      ])
      return
    }
    guard let elapsed else {
      if activity == .saved {
        NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(paletteColors: [Studio.meter]))?
          .draw(in: NSRect(x: rect.minX + 16, y: 19, width: 16, height: 16))
        line(label, rect.insetBy(dx: 12, dy: 11).offsetBy(dx: 11, dy: 0))
        return
      }
      line(label, rect.insetBy(dx: 12, dy: 11))
      return
    }
    if expanded {
      style.lineBreakMode = .byWordWrapping
      line(String(label.suffix(82)), NSRect(x: 24, y: 46, width: 344, height: 34))
      style.lineBreakMode = .byTruncatingHead
    }
    if locked {
      lockIcon?.draw(in: NSRect(x: 126, y: 20, width: 12, height: 14))
    } else {
      Studio.meter.setFill()
      NSBezierPath(ovalIn: NSRect(x: 128, y: 23, width: 8, height: 8)).fill()
    }
    NSColor.white.withAlphaComponent(0.22).setFill()
    NSRect(x: 225, y: 20, width: 1, height: 14).fill()
    line(
      String(format: "%d:%02d", elapsed / 60, elapsed % 60),
      NSRect(x: 229, y: 18.5, width: 45, height: 17), 12)
  }
}

struct Library: View {
  @ObservedObject var app: Murmur
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var settings = false
  @State private var vocabulary = false
  @State private var query = ""
  @State private var loadedQuery: String?
  @State private var rows: [Record] = []
  @State private var more = false
  @State private var confirm = false
  @State private var note = ""
  @State private var summary = ""
  @FocusState private var searching: Bool

  private var recording: Bool { app.phase == .listening || app.phase == .starting }
  private var setupNeeded: Bool { !app.ready || !app.shortcutReady }
  private func totals() {
    let total = app.history?.totals() ?? (seconds: 0, count: 0)
    let time =
      total.seconds < 60
      ? "\(total.seconds)s"
      : total.seconds < 3600
        ? "\(total.seconds/60) min" : "\(total.seconds/3600)h \(total.seconds%3600/60)m"
    let unit = total.count == 1 ? "entry" : "entries"
    summary =
      total.count == 0
      ? "No entries yet" : "\(total.count.formatted()) \(unit) · \(time) of audio"
  }
  private func reload(append: Bool = false) {
    loadedQuery = query
    let page = app.history?.page(query, before: append ? rows.last?.id ?? .max : .max) ?? []
    more = page.count == 40
    rows = append ? rows + page : page
  }
  private func navigate(_ toSettings: Bool) {
    app.permissions()
    if toSettings { app.refreshLoginStatus() }
    withAnimation(reduced ? nil : .easeInOut(duration: 0.20)) { settings = toSettings }
  }
  private var toolbar: some View {
    HStack(spacing: 10) {
      HStack(spacing: 7) {
        VoiceMark(signal: app.signal, live: recording).scaleEffect(0.85)
        Text("Murmur").font(Studio.brand).tracking(-0.45)
      }
      Spacer()
      if !settings {
        Picker("Page", selection: $vocabulary) {
          Text("History").tag(false)
          Text("Vocabulary").tag(true)
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
        Spacer()
      }
      if settings {
        Button("Done") { navigate(false) }.keyboardShortcut(.cancelAction)
      } else {
        Button {
          navigate(true)
        } label: {
          Image(systemName: "gearshape").font(.system(size: 15, weight: .medium)).frame(
            width: 32, height: 32)
        }.buttonStyle(Press()).help("Settings").accessibilityLabel("Settings").keyboardShortcut(
          ",", modifiers: .command)
      }
    }.padding(.leading, 81).padding(.trailing, 18).frame(height: 32)
  }
  var body: some View {
    VStack(spacing: 0) {
      toolbar
      if !app.rescue.isEmpty {
        HStack {
          Text("History couldn’t be saved.")
          Button("Copy transcript") {
            Clipboard.copy(app.rescue)
            app.rescue = ""
          }
        }.padding(8)
      }
      if !note.isEmpty { Text(note).font(Studio.meta).padding(8) }
      if settings {
        preferences.transition(.opacity)
      } else {
        if vocabulary { VocabularyPage(chatGPT: app.chatGPT) } else { library }
        footer
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .background(scheme == .dark ? Studio.graphite : Studio.paper)
      .ignoresSafeArea(.container, edges: .top)
      .onAppear {
        settings = setupNeeded
        totals()
        reload()
      }
      .onChange(of: app.revision) {
        totals()
        reload()
      }
      .onChange(of: app.ready) { if $1 && app.shortcutReady { settings = false } }
      .task(id: query) {
        guard loadedQuery != query else { return }
        if !query.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        if !Task.isCancelled { reload() }
      }
      .alert("Delete all dictations and text edits?", isPresented: $confirm) {
        Button("Delete All", role: .destructive) {
          if app.history?.delete(nil) == true {
            totals()
            reload()
          } else {
            note = "Couldn’t delete transcripts"
          }
        }
        Button("Cancel", role: .cancel) {}
      }
  }
  private func key(_ value: String) -> some View {
    Text(value).font(Studio.key).frame(minWidth: 13).padding(.horizontal, 5).frame(height: 20)
      .background(Color.primary.opacity(0.048), in: RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.15)))
  }
  private var footer: some View {
    let preview = app.phase == .preview
    let editing = app.phase == .editing
    return HStack(spacing: 5) {
      if setupNeeded {
        Text("Dictation needs permission")
      } else if recording {
        Text(app.handsFree ? "Tap fn to finish" : "Release fn to finish").foregroundStyle(.primary)
        Divider().frame(height: 14).padding(.horizontal, 8)
        key("esc")
        Text("Cancel")
      } else if app.phase == .preview {
        key("fn")
        Text("Copy edit")
        key("esc")
        Text("Dismiss")
      } else if app.phase == .editing {
        Text("Proofreading selection…")
        key("esc")
        Text("Cancel")
      } else if app.formatting {
        Image(systemName: "text.badge.checkmark").foregroundStyle(scheme == .dark ? Studio.live : Studio.liveInk)
        Text("Proofreading…")
        Divider().frame(height: 14).padding(.horizontal, 8)
        key("fn")
        Text("Use original")
      } else if app.phase != .idle {
        Text(app.phase == .finishing ? "Finishing…" : app.message)
      } else {
        Text("Hold")
        key("fn")
        Text("to talk or double-tap for hands-free")
      }
      Spacer()
      Button {
        if setupNeeded { navigate(true) } else { app.toggle() }
      } label: {
        Label(
          setupNeeded ? "Finish setup" : preview ? "Copy edit" : editing ? "Cancel" : app.formatting ? "Use original" : recording ? "Finish" : "Dictate",
          systemImage: preview ? "doc.on.doc" : editing ? "xmark" : app.formatting ? "forward.end.fill" : recording ? "stop.fill" : "mic.fill"
        )
        .font(Studio.label).padding(.horizontal, 15).frame(height: 34)
        .foregroundStyle(scheme == .dark ? Studio.graphite : Studio.cream)
        .background(
          recording ? Studio.live : scheme == .dark ? Studio.cream : Studio.graphite,
          in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(Press())
        .disabled(!setupNeeded && !preview && !editing && !app.formatting && app.phase != .listening && app.phase != .idle)
        .help(setupNeeded ? "Finish setup" : preview ? "Copy edit" : editing ? "Cancel" : app.formatting ? "Skip proofreading" :
          recording ? "Finish dictation" : "Dictate to History")
        .animation(reduced ? nil : Studio.ease, value: app.formatting)
    }.font(Studio.meta).foregroundStyle(.secondary)
      .padding(.horizontal, Studio.inset).frame(height: 63)
      .overlay(alignment: .top) { Divider() }
  }
  private func day(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return "Today" }
    if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
    return date.formatted(date: .abbreviated, time: .omitted)
  }
  private var library: some View {
    VStack(spacing: 0) {
      HStack {
        Text("History").font(Studio.title).tracking(-0.45)
        Spacer()
        HStack(spacing: 7) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Search history", text: $query).textFieldStyle(.plain).focused($searching)
            .onExitCommand {
              if query.isEmpty { searching = false } else { query = "" }
            }
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain)
          }
          Button("⌘F") { searching = true }.buttonStyle(.plain).foregroundStyle(.secondary)
            .font(Studio.key).keyboardShortcut("f", modifiers: .command)
            .frame(width: query.isEmpty ? 22 : 0).clipped().opacity(query.isEmpty ? 1 : 0)
        }.padding(.horizontal, 10).frame(width: 185, height: 30)
          .background(Color.primary.opacity(0.052), in: RoundedRectangle(cornerRadius: 8))
          .overlay(
            RoundedRectangle(cornerRadius: 8).stroke(
              searching ? Color.accentColor : Color.primary.opacity(0.07),
              lineWidth: searching ? 2 : 1))
      }.padding(.horizontal, Studio.inset).padding(.top, 20).padding(.bottom, 17)
      if app.history == nil {
        Text("Can’t open local history. Check available disk space, then reopen Murmur.").padding()
          .frame(maxHeight: .infinity)
      } else if rows.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: query.isEmpty ? "waveform" : "magnifyingglass")
            .font(.system(size: 29, weight: .medium))
            .foregroundStyle(scheme == .dark ? Studio.live : Studio.liveInk)
            .padding(.bottom, 6)
          Text(query.isEmpty ? "No history yet" : "No results").font(Studio.label)
          Text(
            query.isEmpty
              ? "Hold fn, say a few words, then release." : "Try a different word or app name."
          ).font(Studio.meta).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
              if index == 0 || !Calendar.current.isDate(rows[index - 1].date, inSameDayAs: row.date)
              {
                HStack(spacing: 12) {
                  Text(day(row.date)).font(Studio.label).foregroundStyle(.secondary)
                  Rectangle().fill(Color.primary.opacity(0.09)).frame(height: 1)
                }.padding(.horizontal, 11).padding(.top, index == 0 ? 1 : 20).padding(.bottom, 3)
              }
              Entry(row: row, app: app, loadCleanup: { app.history?.cleanup(for: row.id) }) {
                if app.history?.delete(row.id) == true {
                  withAnimation(reduced ? nil : Studio.ease) { rows.removeAll { $0.id == row.id } }
                  totals()
                  if rows.isEmpty { reload() }
                } else {
                  note = "Couldn’t delete transcript"
                }
              }
            }
            if more { Button("Load earlier") { reload(append: true) }.disabled(loadedQuery != query).padding() }
          }.padding(.horizontal, Studio.inset - 11).padding(.bottom, 14)
        }
      }
    }
  }
  private var preferences: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .firstTextBaseline) {
          Text("Settings").font(Studio.title)
          Spacer()
          if let version = Murmur.version {
            Text("Version \(version) · Build \(Murmur.build)")
              .font(Studio.meta).foregroundStyle(.secondary).monospacedDigit().textSelection(.enabled)
          }
        }
        if setupNeeded { permissionsCard }
        SettingsCard("General", icon: "slider.horizontal.3") {
          SettingSwitch("Launch at login", isOn: Binding(
            get: { app.loginRegistered }, set: { app.setLaunchAtLogin($0) }))
            .disabled(app.loginUpdating)
          if app.loginUpdating { ProgressView().controlSize(.small) }
          if let message = app.loginMessage {
            Text(message).font(Studio.meta).foregroundStyle(.secondary)
            HStack {
              Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
              if app.loginStatus != .requiresApproval {
                Button("Show Murmur in Finder") {
                  NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
              }
            }
          }
          Divider()
          SettingSwitch("Show live transcript while recording", isOn: $app.showPreview)
          Divider()
          SettingSwitch("Use writing context", isOn: $app.useContext,
            detail: "Use the app, window title and nearby text to improve dictation. ChatGPT receives this context when dictation cleanup is on.")
        }
        ChatGPTSettings(chatGPT: app.chatGPT)
        SettingsCard("Shortcuts", icon: "keyboard", collapsible: true) {
          shortcutRow("Push to talk", "Hold fn")
          shortcutRow("Hands-free dictation", "Double-tap fn")
          shortcutRow("Finish hands-free dictation", "Tap fn")
          shortcutRow("Proofread selection", "Control + fn")
          shortcutRow("Copy completed edit", "Tap fn")
          shortcutRow("Cancel or dismiss", "esc")
          shortcutRow("Paste last dictation", "⌃⌥⌘V")
          Divider()
          Text(app.shortcutReady ? app.lastGesture : "Shortcut unavailable").font(Studio.meta)
            .foregroundStyle(.secondary)
          HStack {
            Text("If Globe opens Emoji, set it to Do Nothing.").font(Studio.meta)
            Spacer()
            Button("Keyboard Settings") {
              NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
            }
          }
        }
        if !setupNeeded { permissionsCard }
        SettingsCard("Advanced", icon: "cpu", collapsible: true) {
          tuning("Beam width", "Wider searches consider more possible transcriptions.",
            $app.beam, 1...16)
          Divider()
          tuning("CPU threads", "More threads can speed up decoding and use more power.",
            $app.threads, 1...Murmur.threadLimit)
          Divider()
          Button("Restore defaults") { app.beam = 4; app.threads = 1 }
            .disabled(app.beam == 4 && app.threads == 1)
        }
        SettingsCard("History", icon: "clock.arrow.circlepath") {
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text(summary)
              Text("Dictations and text edits stay on this Mac until deleted.")
                .font(Studio.meta).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Clear history…", role: .destructive) { confirm = true }
          }
        }
      }.padding(.horizontal, Studio.inset).padding(.top, 18).padding(.bottom, 28)
    }
  }

  private func tuning(_ name: String, _ detail: String, _ value: Binding<Int>,
    _ range: ClosedRange<Int>) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(name)
        Text(detail).font(Studio.meta).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Text(String(value.wrappedValue)).monospacedDigit()
      Stepper(name, value: value, in: range).labelsHidden()
        .accessibilityValue(String(value.wrappedValue))
    }
  }

  private func shortcutRow(_ name: String, _ shortcut: String) -> some View {
    HStack { Text(name); Spacer(); key(shortcut) }
  }

  private var permissionsCard: some View {
    SettingsCard("Permissions", icon: "hand.raised", collapsible: !setupNeeded) {
      HStack {
        Label("Microphone", systemImage: "mic")
        Spacer()
        if app.mic == .authorized {
          Label("Allowed", systemImage: "checkmark").foregroundStyle(.secondary)
        } else {
          Button("Allow Microphone") { app.askMic() }
        }
      }
      Divider()
      HStack {
        Label("Accessibility", systemImage: "accessibility")
        Spacer()
        if app.trusted {
          Label("Allowed", systemImage: "checkmark").foregroundStyle(.secondary)
        } else {
          Button("Open Accessibility") { app.settings("Privacy_Accessibility") }
        }
      }
      if !app.trusted {
        Text("If Murmur is already enabled, remove it with − and use + to add this copy.").font(
          Studio.meta
        ).foregroundStyle(.secondary)
        HStack {
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
          }
          Button("Check again") { app.permissions() }
        }
      }
    }
  }
}

private struct SettingsCard<Content: View>: View {
  let title: String
  let icon: String
  let collapsible: Bool
  let content: Content
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.colorScheme) private var scheme

  init(_ title: String, icon: String, collapsible: Bool = false, @ViewBuilder content: () -> Content) {
    self.title = title
    self.icon = icon
    self.collapsible = collapsible
    self.content = content()
  }

  private var heading: some View {
    HStack(spacing: 8) {
      Image(systemName: icon).foregroundStyle(scheme == .dark ? Studio.live : Studio.liveInk)
        .frame(width: 18)
      Text(title).font(Studio.label)
      Spacer()
      if collapsible {
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
          .rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 16).frame(height: 46).contentShape(Rectangle())
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if collapsible {
        Button {
          withAnimation(reduced ? nil : Studio.ease) { expanded.toggle() }
        } label: { heading }
          .buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
      } else { heading }
      if expanded || !collapsible {
        VStack(alignment: .leading, spacing: 12) {
          Divider()
          content
        }.frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 16).padding(.bottom, 16)
      }
    }.background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
  }
}

private struct SettingSwitch: View {
  let title: String
  @Binding var isOn: Bool
  let detail: String?

  init(_ title: String, isOn: Binding<Bool>, detail: String? = nil) {
    self.title = title
    _isOn = isOn
    self.detail = detail
  }

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
        if let detail {
          Text(detail).font(Studio.meta).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
      Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
    }
  }
}

private struct ChatGPTSettings: View {
  @ObservedObject var chatGPT: ChatGPT

  var body: some View {
    SettingsCard("ChatGPT cleanup", icon: "sparkles") {
      Text("OpenAI receives the text and your vocabulary for cleanup. Audio stays on your Mac.")
        .font(Studio.meta).foregroundStyle(.secondary)
      if let notice = Bundle.main.url(forResource: "PRIVACY", withExtension: "md") {
        Button("Read privacy notice") { NSWorkspace.shared.open(notice) }
          .buttonStyle(.link).font(Studio.meta)
      }
      if let account = chatGPT.account {
        Text(account).font(Studio.meta).foregroundStyle(.secondary)
        if !chatGPT.models.isEmpty {
          Picker("ChatGPT model", selection: $chatGPT.model) {
            ForEach(chatGPT.models, id: \.slug) { model in
              Text(model.display_name).tag(model.slug)
            }
          }
        }
        Divider()
        SettingSwitch("Proofread selected text with Control + Fn", isOn: $chatGPT.selectionEnabled,
          detail: "Tap Fn to copy or Esc to dismiss. History saves the original and edit. Some apps need temporary clipboard access.")
        Divider()
        SettingSwitch("Clean up dictation", isOn: $chatGPT.enabled)
        if chatGPT.enabled {
          Divider()
          SettingSwitch("Instant replies", isOn: $chatGPT.instantReplies,
            detail: "Keep dictations of five words or fewer local. Vocabulary hints still apply.")
        }
        Divider()
        HStack {
          Button("Refresh models") { chatGPT.reloadModels() }
          Button("Reconnect") { chatGPT.connect() }
          Button("Disconnect") { chatGPT.disconnect() }
        }.disabled(chatGPT.busy)
        Link("Manage ChatGPT usage", destination: URL(string: "https://chatgpt.com/#settings/Usage")!)
          .font(Studio.meta)
      } else {
        Button("Continue with ChatGPT") { chatGPT.connect() }.disabled(chatGPT.busy)
      }
      if chatGPT.busy {
        HStack {
          ProgressView().controlSize(.small)
          if chatGPT.signInPending {
            Button("Cancel sign-in") { chatGPT.cancelSignIn() }
          }
        }
      }
      if !chatGPT.status.isEmpty {
        Text(chatGPT.status).font(Studio.meta).foregroundStyle(.secondary)
      }
    }
  }
}

private struct TranscriptDetails: View {
  let row: Record
  let cleanup: CleanupDetails?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text(row.isSelection ? "Text edit details" : "Transcript details").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if let cleanup {
            VStack(alignment: .leading, spacing: 6) {
              Text(cleanup.outcome).font(Studio.label)
              if !cleanup.requestedModel.isEmpty { field("Requested model", cleanup.requestedModel) }
              if let model = cleanup.returnedModel { field("Reported model", model) }
              if let http = cleanup.httpStatus { field("HTTP status", String(http)) }
              if let ms = cleanup.finalizationMilliseconds {
                field("Finish recording to transcript", "\(ms) ms")
              }
              if let ms = cleanup.headersMilliseconds { field("Response headers", "\(ms) ms") }
              if let ms = cleanup.firstTextMilliseconds { field("First response text", "\(ms) ms") }
              if let ms = cleanup.milliseconds { field("Request time", "\(ms) ms") }
              if let effort = cleanup.reportedEffort { field("Reported reasoning effort", effort) }
              if let id = cleanup.requestID { field("Request ID", id) }
              if let id = cleanup.responseID { field("Response ID", id) }
              if let error = cleanup.errorCode { field("Error code", error) }
            }
            if !cleanup.requestedModel.isEmpty {
              VStack(alignment: .leading, spacing: 6) {
                Text("Token usage").font(Studio.label)
                if let usage = cleanup.usage {
                  if let input = usage.input_tokens { field("Input", input.formatted()) }
                  if let output = usage.output_tokens { field("Output", output.formatted()) }
                  if let total = usage.total_tokens { field("Total", total.formatted()) }
                  if let cached = usage.input_tokens_details?.cached_tokens {
                    field("Cached input", cached.formatted())
                  }
                  if let reasoning = usage.output_tokens_details?.reasoning_tokens {
                    field("Reasoning", reasoning.formatted())
                  }
                } else {
                  Text("OpenAI didn’t report token usage.").foregroundStyle(.secondary)
                }
              }
              section(row.isSelection ? "Original selection" : "Original transcript", cleanup.original)
              section("ChatGPT response", cleanup.returnedText ?? "No response text received.")
            } else {
              section("Local transcript", cleanup.original)
            }
            if let prompt = cleanup.prompt { section("Cleanup prompt", prompt) }
          } else {
            Text("No cleanup details were recorded for this dictation.").foregroundStyle(.secondary)
            section("Saved transcript", row.text)
          }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
      }
    }.frame(width: 560, height: 510)
  }

  private func field(_ label: String, _ value: String) -> some View {
    LabeledContent(label, value: value).font(Studio.meta)
  }

  private func section(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(label).font(Studio.label)
      Text(value).font(Studio.text).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct Entry: View {
  let row: Record
  @ObservedObject var app: Murmur
  @State private var editing = false
  @State private var draft = ""
  @State private var message = ""
  @State private var processing = false
  @State private var proposed: CleanupDetails?
  @State private var selection = ""

  private func edit() {
    selection = ""
    draft = row.text
    proposed = nil
    message = ""
    editing = true
  }

  private func retry() {
    let original = loadCleanup()?.original ?? row.text
    processing = true
    message = ""
    Task {
      let result = await app.chatGPT.clean(original,
        context: app.useContext ? WritingContext(app: row.app) : nil, mode: row.isSelection ? .selection : .retry)
      processing = false
      guard result.completed else {
        message = result.details?.outcome ?? "Enable ChatGPT in Settings."
        return
      }
      selection = ""
      draft = result.text
      proposed = result.details
      editing = true
    }
  }

  let loadCleanup: () -> CleanupDetails?
  let remove: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var hovered = false
  @State private var copied = false
  @State private var ask = false
  @State private var showDetails = false
  @State private var cleanup: CleanupDetails?

  private func openDetails() {
    cleanup = loadCleanup()
    showDetails = true
  }
  @FocusState private var focused: Bool
  @State private var icon: NSImage?
  @ViewBuilder private var commands: some View {
    Button("Copy transcript") {
      Clipboard.copy(row.text)
      copied = true
    }
    Button("Copy original") {
      Clipboard.copy(loadCleanup()?.original ?? row.text)
      copied = true
    }
    Button(row.isSelection ? "Edit text" : "Edit transcript", action: edit).disabled(processing || editing)
    Button("Reprocess original with ChatGPT…", action: retry)
      .disabled(processing || editing || !(row.isSelection ? app.chatGPT.selectionEnabled : app.chatGPT.enabled))
    Button(row.isSelection ? "Text edit details…" : "Transcript details…", action: openDetails)
    Divider()
    Button("Delete…", role: .destructive) { ask = true }
  }

  private var actions: some View {
    HStack(spacing: 2) {
      if copied {
        Text("Copied").font(Studio.meta).transition(.opacity)
      } else if hovered, let duration = row.duration {
        Text(String(format: "%d:%02d", duration / 60, duration % 60))
          .monospacedDigit().font(Studio.meta)
      }
      Button {
        Clipboard.copy(row.text)
        copied = true
      } label: {
        Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
          .foregroundStyle(copied ? Color.accentColor : Color.secondary)
          .symbolEffect(.bounce, options: .nonRepeating, value: copied && !reduced)
          .frame(width: 29, height: 28)
      }.buttonStyle(Press()).help("Copy").accessibilityLabel("Copy transcript")
        .task(id: copied) {
          guard copied else { return }
          try? await Task.sleep(for: .seconds(1.3))
          if !Task.isCancelled { copied = false }
        }
      Button(action: edit) { Image(systemName: "pencil").frame(width: 26, height: 28) }
        .buttonStyle(Press()).help("Edit transcript").disabled(editing || processing)
      Menu { commands } label: {
        Image(systemName: "ellipsis").frame(width: 25, height: 28)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
    }.focused($focused).foregroundStyle(.secondary).opacity(
      hovered || focused || copied ? 1 : 0.001
    )
    .animation(reduced ? nil : Studio.ease, value: hovered)
    .animation(reduced ? nil : Studio.ease, value: copied)
  }
  var body: some View {
    HStack(alignment: .top, spacing: 13) {
      Group {
        if let icon {
          Image(nsImage: icon).resizable()
        } else {
          Image(systemName: "waveform").font(.title3).foregroundStyle(.secondary)
        }
      }.frame(width: 32, height: 32).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 10) {
          Text(row.app).font(Studio.label).lineLimit(1)
          if row.isSelection { Text("Text edit").font(Studio.key).foregroundStyle(.secondary) }
          Text(row.date, format: .dateTime.hour().minute()).font(Studio.meta).foregroundStyle(
            .secondary)
          Spacer(minLength: 0)
          actions
        }.frame(height: 28)
        if editing {
          HistoryEditor(text: $draft, selection: $selection)
            .frame(height: 114).padding(6).background(.background, in: RoundedRectangle(cornerRadius: 7))
          HStack {
            Button("Add selection to Vocabulary") {
              let terms = Vocabulary.entries(app.chatGPT.dictionary + "\n" + selection)
              app.chatGPT.dictionary = terms.joined(separator: "\n")
              message = "Saved to Vocabulary"
            }.disabled(selection.isEmpty || selection.count > 80 || selection.contains(where: \.isNewline))
            Spacer()
            Button("Cancel") { editing = false; message = "" }
            Button("Save") {
              if app.history?.update(row, text: draft, details: proposed) == true {
                editing = false
                message = ""
                app.revision += 1
              } else { message = "Couldn’t save the edit." }
            }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        } else {
          Text(row.text).font(Studio.text).lineSpacing(4).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        if processing { ProgressView("Proofreading…").controlSize(.small) }
        if !message.isEmpty { Text(message).font(Studio.meta).foregroundStyle(.secondary) }
      }
    }.padding(.horizontal, 11).padding(.top, 9).padding(.bottom, 14)
      .background(
        Color.primary.opacity(hovered ? 0.038 : 0), in: RoundedRectangle(cornerRadius: 10)
      )
      .contentShape(Rectangle())
      .onHover { hovered = $0 }
      .onAppear { icon = AppIcons.icon(row.app) }
      .help(row.duration.map { "\($0) seconds" } ?? "Text edit")
      .contextMenu { commands }
      .sheet(isPresented: $showDetails) { TranscriptDetails(row: row, cleanup: cleanup) }
      .alert(row.isSelection ? "Delete this text edit?" : "Delete this transcript?", isPresented: $ask) {
        Button("Delete", role: .destructive, action: remove)
        Button("Cancel", role: .cancel) {}
      }
  }
}

private struct VocabularyPage: View {
  @ObservedObject var chatGPT: ChatGPT
  @State private var draft = ""
  @State private var original: String?
  @State private var error = ""
  @FocusState private var focused: Bool

  private var terms: [String] { Vocabulary.entries(chatGPT.dictionary) }

  private func reset() {
    original = nil
    draft = ""
    error = ""
  }

  private func save() {
    let additions = Vocabulary.entries(draft)
    guard !additions.isEmpty else { return }
    guard additions.allSatisfy({ $0.count <= 80 }) else {
      error = "Use up to 80 characters per entry."
      return
    }
    var updated = terms
    if let original, let index = updated.firstIndex(of: original) {
      updated.replaceSubrange(index...index, with: additions)
    } else {
      updated.insert(contentsOf: additions, at: 0)
    }
    chatGPT.dictionary = Vocabulary.entries(updated.joined(separator: "\n")).joined(separator: "\n")
    reset()
    focused = true
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Vocabulary").font(Studio.title).tracking(-0.45)
      HStack {
        TextField("Add a name, phrase or alias", text: $draft, axis: .vertical)
          .lineLimit(1...4).textFieldStyle(.plain).focused($focused)
          .onKeyPress(.return) { save(); return .handled }
        if original != nil { Button("Cancel", action: reset) }
        Button(original == nil ? "Add" : "Save", action: save)
          .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(10).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
      Text("Paste one entry per line. For aliases, use Marmer → Murmur. TinyASR gets up to 32 hints and ChatGPT gets up to 100 entries.")
        .font(Studio.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(terms, id: \.self) { term in
            HStack {
              Button {
                original = term
                draft = term
                error = ""
                focused = true
              } label: {
                Text(term).font(Studio.text).frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).help("Edit entry")
              Button {
                chatGPT.dictionary = terms.filter { $0 != term }.joined(separator: "\n")
                if original == term { reset() }
              } label: {
                Image(systemName: "xmark.circle").frame(width: 28, height: 28)
              }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove \(term)")
            }.padding(.vertical, 5)
            Divider()
          }
        }
      }
    }.padding(.horizontal, Studio.inset).padding(.top, 20)
  }
}

private struct HistoryEditor: NSViewRepresentable {
  @Binding var text: String
  @Binding var selection: String

  final class Coordinator: NSObject, NSTextViewDelegate {
    let editor: HistoryEditor
    init(_ editor: HistoryEditor) { self.editor = editor }
    func textDidChange(_ notification: Notification) {
      if let view = notification.object as? NSTextView { editor.text = view.string }
    }
    func textViewDidChangeSelection(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      editor.selection = (view.string as NSString).substring(with: view.selectedRange())
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSTextView.scrollableTextView()
    if let view = scroll.documentView as? NSTextView {
      view.isRichText = false
      view.allowsUndo = true
      view.font = .systemFont(ofSize: 14)
      view.string = text
      view.delegate = context.coordinator
    }
    return scroll
  }

  func updateNSView(_ view: NSScrollView, context: Context) {}
}
