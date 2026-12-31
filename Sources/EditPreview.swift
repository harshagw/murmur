import SwiftUI

// One nonactivating panel per request. Resizing keeps the controls anchored
// above the Dock while the first lines of the response arrive.
final class EditPreview: ObservableObject {
  @Published private(set) var text = ""
  @Published private(set) var ready = false
  @Published private(set) var unchanged = false
  @Published private(set) var scrollable = false
  @Published private(set) var failedCopy = false
  @Published var saveFailed = false
  @Published var manualCopy: (() -> Void)?

  func requestCopy(_ action: @escaping () -> Void) {
    manualCopy = action
    update("This app didn’t share the selection. Press ⌘C, then choose Proofread Clipboard to send the copied text to ChatGPT.")
  }

  private var panel: NSPanel?
  private var area = NSRect.zero
  private var height: CGFloat = 0

  func present(copy: @escaping () -> Void, dismiss: @escaping () -> Void) {
    let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
    let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    window.hidesOnDeactivate = false
    window.backgroundColor = .clear
    window.isOpaque = false
    window.hasShadow = true
    window.isReleasedWhenClosed = false
    let host = PreviewHost(rootView: EditCard(model: self, copy: copy, dismiss: dismiss))
    host.sizingOptions = []
    host.wantsLayer = true
    window.contentView = host
    panel = window
    update("")
    window.orderFrontRegardless()
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.16
      host.layer?.add(fade, forKey: "appear")
    }
  }

  func update(_ value: String, complete: Bool = false, unchanged: Bool = false) {
    text = value
    self.unchanged = unchanged
    ready = complete
    let width = min(478, area.width - 32)
    let cap = min(360, area.height * 0.42)
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 4
    let measured = (value as NSString).boundingRect(
      with: NSSize(width: width - 56, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 15), .paragraphStyle: style])
    scrollable = measured.height + 10 >= cap
    let next = 108 + min(cap, max(28, ceil(measured.height) + 10))
    guard height != next else { return }
    height = next
    panel?.setFrame(NSRect(x: floor(area.midX - width / 2), y: area.minY + 24,
      width: width, height: next), display: true)
  }

  func copy() -> Bool {
    guard ready else { return false }
    failedCopy = !Clipboard.copy(text)
    return !failedCopy
  }

  func close() {
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
  }
}

private final class PreviewHost: NSHostingView<EditCard> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct EditCard: View {
  @ObservedObject var model: EditPreview
  let copy: () -> Void
  let dismiss: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        if model.manualCopy != nil {
          Image(systemName: "clipboard").foregroundStyle(Studio.live)
        } else if model.ready {
          Image(systemName: model.unchanged ? "checkmark.circle.fill" : "sparkles")
            .foregroundStyle(Studio.live)
        } else {
          ProgressView().controlSize(.small)
        }
        Text(model.manualCopy != nil ? "Copy the selection" : model.ready ? (model.unchanged ? "Looks good as is" : "Ready to copy") : "Proofreading…")
          .font(Studio.label)
        Spacer()
        Button(action: dismiss) {
          HStack(spacing: 6) {
            Text("esc").font(Studio.key)
            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
          }.padding(6).contentShape(Rectangle())
        }.foregroundStyle(.secondary).accessibilityLabel("Dismiss preview").help("Dismiss (Esc)")
      }.frame(height: 44)
      ScrollView {
        Text(verbatim: model.text.isEmpty ? "Reading your selection…" : model.text)
          .font(Studio.text).lineSpacing(4)
          .foregroundStyle(model.text.isEmpty ? Color.secondary : Studio.cream)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.trailing, 10)
      }.scrollBounceBehavior(.basedOnSize)
        .padding(.bottom, 7)
      Divider().overlay(.white.opacity(0.08))
      HStack {
        if model.failedCopy {
          Text("Couldn’t copy. Try again.").foregroundStyle(Studio.live)
        } else if model.saveFailed {
          Text("Couldn’t save to History").foregroundStyle(Studio.live)
        } else if model.scrollable {
          Image(systemName: "arrow.up.and.down").imageScale(.small)
          Text("Scroll to read")
        }
        Spacer()
        if let action = model.manualCopy {
          Button(action: action) {
            Text("Proofread Clipboard").font(Studio.label).padding(.horizontal, 14)
              .frame(height: 34).foregroundStyle(Studio.graphite)
              .background(Studio.live, in: Capsule())
          }
        } else {
          Button(action: copy) {
            HStack(spacing: 7) {
              Image(systemName: "doc.on.doc")
              Text("Copy").font(Studio.label)
              Text("fn").font(Studio.key).padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.black.opacity(0.28)))
            }.padding(.horizontal, 13).frame(height: 34)
              .foregroundStyle(Studio.graphite)
              .background(model.ready ? Studio.live : Studio.cream.opacity(0.38), in: Capsule())
          }.disabled(!model.ready).accessibilityLabel("Copy full text").help("Copy full text (Fn)")
        }
      }.font(Studio.meta).foregroundStyle(.secondary).frame(height: 59)
    }
    .buttonStyle(Press()).padding(.horizontal, 18)
    .background(Color(nsColor: Studio.capsule), in: RoundedRectangle(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.13)))
    .environment(\.colorScheme, .dark)
  }
}
