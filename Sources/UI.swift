import ServiceManagement
import SwiftUI

// A nonactivating panel. Layer animations have no polling loop, and never delay paste.
final class HUD: NSView {
  private var panel: NSPanel?
  private var label = ""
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
    if panel == nil { create() }
    guard let panel else { return }
    reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    levels = levels.map { _ in 0 }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    bars.forEach {
      $0.isHidden = !text.isEmpty
      $0.bounds.size.height = 3
    }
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
  func hide() {
    guard let panel else { return }
    label = ""
    needsDisplay = true
    if reduce {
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
      self.fading = false
    }
  }
  func notice(_ text: String) {
    show(text)
    let work = DispatchWorkItem { [weak self] in self?.hide() }
    dismissal = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.3, execute: work)
  }
  override func draw(_ dirtyRect: NSRect) {
    let live = elapsed != nil
    let expanded = live && !label.isEmpty
    let width: CGFloat =
      expanded ? 370 : live ? 168 : min(380, max(150, CGFloat(label.count) * 7.5 + 44))
    let rect = NSRect(x: (392 - width) / 2, y: 7, width: width, height: expanded ? 80 : 40)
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
    guard let elapsed else {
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
  @State private var query = ""
  @State private var rows: [Record] = []
  @State private var more = false
  @State private var confirm = false
  @State private var note = ""
  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var summary = ""
  @State private var formatterKey = ""
  @State private var formatterKeyStatus = ""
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
    let unit = total.count == 1 ? "dictation" : "dictations"
    summary =
      total.count == 0
      ? "Private English dictation" : "\(total.count.formatted()) \(unit) lasting \(time)"
  }
  private func reload(append: Bool = false) {
    let page = app.history?.page(query, before: append ? rows.last?.id ?? .max : .max) ?? []
    more = page.count == 40
    rows = append ? rows + page : page
  }
  private func navigate(_ toSettings: Bool) {
    app.permissions()
    withAnimation(reduced ? nil : .easeInOut(duration: 0.20)) { settings = toSettings }
  }
  private var toolbar: some View {
    HStack(spacing: 10) {
      HStack(spacing: 7) {
        VoiceMark(signal: app.signal, live: recording).scaleEffect(0.85)
        Text("Murmur").font(Studio.brand).tracking(-0.45)
      }
      Spacer()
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
        library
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
        query = ""
        totals()
        reload()
      }
      .onChange(of: app.ready) { if $1 && app.shortcutReady { settings = false } }
      .task(id: query) {
        try? await Task.sleep(for: .milliseconds(100))
        if !Task.isCancelled { reload() }
      }
      .alert("Delete all transcripts?", isPresented: $confirm) {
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
    HStack(spacing: 5) {
      if setupNeeded {
        Text("Dictation needs permission")
      } else if recording {
        Text(app.handsFree ? "Tap fn to finish" : "Release fn to finish").foregroundStyle(.primary)
        Divider().frame(height: 14).padding(.horizontal, 8)
        key("esc")
        Text("Cancel")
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
          setupNeeded ? "Finish setup" : recording ? "Finish" : "Dictate",
          systemImage: recording ? "stop.fill" : "mic.fill"
        )
        .font(Studio.label).padding(.horizontal, 15).frame(height: 34)
        .foregroundStyle(scheme == .dark ? Studio.graphite : Studio.cream)
        .background(
          recording ? Studio.live : scheme == .dark ? Studio.cream : Studio.graphite,
          in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(Press()).help(recording ? "Finish dictation" : "Dictate to History")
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
          if !query.isEmpty {
            Button {
              query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain)
          } else {
            Button("⌘F") { searching = true }.buttonStyle(.plain).foregroundStyle(.secondary)
              .font(Studio.key).keyboardShortcut("f", modifiers: .command)
          }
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
          Text(query.isEmpty ? "No dictations yet" : "No results").font(Studio.label)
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
              Entry(row: row) {
                if app.history?.delete(row.id) == true {
                  withAnimation(reduced ? nil : Studio.ease) { rows.removeAll { $0.id == row.id } }
                  totals()
                  if rows.isEmpty { reload() }
                } else {
                  note = "Couldn’t delete transcript"
                }
              }
            }
            if more { Button("Load earlier") { reload(append: true) }.padding() }
          }.padding(.horizontal, Studio.inset - 11).padding(.bottom, 14)
        }
      }
    }
  }
  private var preferences: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text("Settings").font(Studio.title)
        VStack(alignment: .leading, spacing: 13) {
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
        }.padding(16).background(
          Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("Shortcuts").font(Studio.label)
            Spacer()
            Text(app.shortcutReady ? app.lastGesture : "Shortcut unavailable").font(Studio.meta)
              .foregroundStyle(.secondary)
          }
          HStack {
            Text("Push to talk")
            Spacer()
            Text("Hold")
            key("fn")
          }
          HStack {
            Text("Hands-free")
            Spacer()
            Text("Double-tap")
            key("fn")
          }
          HStack {
            Text("Cancel")
            Spacer()
            key("esc")
          }
          DisclosureGroup("Globe key opens Emoji?") {
            HStack {
              Text("Set the Globe key to Do Nothing.").font(Studio.meta)
              Spacer()
              Button("Keyboard Settings") {
                NSWorkspace.shared.open(
                  URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
              }
            }.padding(.top, 8)
          }.font(Studio.meta).foregroundStyle(.secondary)
        }.padding(.horizontal, 2)
        VStack(spacing: 12) {
          HStack {
            Text("Show live transcript while recording")
            Spacer()
            Toggle("Live transcript", isOn: $app.showPreview).labelsHidden()
          }
          Divider()
          HStack {
            Text("Launch at login")
            Spacer()
            Toggle(
              "Launch at login",
              isOn: Binding(
                get: { login },
                set: { value in
                  do {
                    if value {
                      try SMAppService.mainApp.register()
                    } else {
                      try SMAppService.mainApp.unregister()
                    }
                    login = SMAppService.mainApp.status == .enabled
                    note = value && !login ? "Check Login Items in Settings" : ""
                  } catch { note = error.localizedDescription }
                })
            ).labelsHidden()
          }
        }.toggleStyle(.switch).padding(16).background(
          Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        VStack(alignment: .leading, spacing: 12) {
          Toggle("AI formatting (OpenRouter)", isOn: $app.formattingEnabled)
          Text("Optional: sends dictated text to OpenRouter and its model provider. If unavailable, the original transcript is used.")
            .font(Studio.meta).foregroundStyle(.secondary)
          if app.formattingEnabled {
            Text("API key").font(Studio.label)
            HStack {
              SecureField("sk-or-v1-…", text: $formatterKey)
              Button("Paste") {
                if let key = NSPasteboard.general.string(forType: .string) {
                  formatterKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                }
              }
              Button("Save") {
                if FormatterKeychain.save(formatterKey) {
                  formatterKey = ""
                  formatterKeyStatus = "API key saved"
                } else {
                  formatterKeyStatus = "Could not save API key"
                }
              }.disabled(formatterKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              Button("Remove") {
                if FormatterKeychain.save("") {
                  formatterKey = ""
                  formatterKeyStatus = "API key removed"
                } else {
                  formatterKeyStatus = "Could not remove API key"
                }
              }
            }
            Text(formatterKeyStatus).font(Studio.meta).foregroundStyle(.secondary)
            Text("Model ID").font(Studio.label)
            TextField(TranscriptFormatter.defaultModel, text: $app.formattingModel)
            Text("Formatting prompt").font(Studio.label)
            TextEditor(text: $app.formattingPrompt)
              .font(.system(size: 12)).frame(minHeight: 120)
            Button("Reset defaults") {
              app.formattingModel = TranscriptFormatter.defaultModel
              app.formattingPrompt = TranscriptFormatter.defaultPrompt
            }
            Link("Get an OpenRouter API key", destination: URL(string: "https://openrouter.ai/keys")!)
          }
        }.padding(16).background(
          Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12)
        ).onAppear {
          formatterKeyStatus = FormatterKeychain.read().isEmpty ? "No API key saved" : "API key saved"
        }
        HStack {
          VStack(alignment: .leading, spacing: 5) {
            Text(summary).font(Studio.label)
            Text(app.formattingEnabled ? "History is stored locally. AI formatting uses OpenRouter." : "Only text is saved on this Mac.").font(Studio.meta).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Clear history…", role: .destructive) { confirm = true }
        }
      }.padding(.horizontal, Studio.inset).padding(.top, 18).padding(.bottom, 28)
    }
  }
}

private struct Entry: View {
  let row: Record
  let remove: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var hovered = false
  @State private var copied = false
  @State private var ask = false
  @FocusState private var focused: Bool
  @State private var icon: NSImage?
  private var actions: some View {
    HStack(spacing: 2) {
      if copied { Text("Copied").font(Studio.meta) }
      Button {
        Clipboard.copy(row.text)
        copied = true
      } label: {
        Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 29, height: 28)
      }.buttonStyle(Press()).help("Copy").accessibilityLabel("Copy transcript")
        .task(id: copied) {
          guard copied else { return }
          try? await Task.sleep(for: .seconds(1.3))
          if !Task.isCancelled { copied = false }
        }
      Menu {
        Button("Copy transcript") {
          Clipboard.copy(row.text)
          copied = true
        }
        Divider()
        Button("Delete…", role: .destructive) { ask = true }
      } label: {
        Image(systemName: "ellipsis").frame(width: 25, height: 28)
      }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
    }.focused($focused).foregroundStyle(.secondary).opacity(
      hovered || focused || copied ? 1 : 0.001
    )
    .animation(reduced ? nil : Studio.ease, value: hovered)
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
          Text(row.date, format: .dateTime.hour().minute()).font(Studio.meta).foregroundStyle(
            .secondary)
          Spacer(minLength: 0)
          actions
        }.frame(height: 28)
        Text(row.text).font(Studio.text).lineSpacing(4).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).fixedSize(
            horizontal: false, vertical: true)
      }
    }.padding(.horizontal, 11).padding(.top, 9).padding(.bottom, 14)
      .background(
        Color.primary.opacity(hovered ? 0.038 : 0), in: RoundedRectangle(cornerRadius: 10)
      )
      .contentShape(Rectangle())
      .onHover { hovered = $0 }
      .onAppear { icon = AppIcons.icon(row.app) }
      .help("\(row.duration) seconds")
      .contextMenu {
        Button("Copy transcript") {
          Clipboard.copy(row.text)
          copied = true
        }
        Button("Delete…", role: .destructive) { ask = true }
      }
      .alert("Delete this transcript?", isPresented: $ask) {
        Button("Delete", role: .destructive, action: remove)
        Button("Cancel", role: .cancel) {}
      }
  }
}
