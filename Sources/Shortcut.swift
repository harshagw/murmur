import AppKit

// AppKit delivers to the local monitor in Murmur and the global one elsewhere.
// Do not swallow modifier transitions. The Globe action belongs to Keyboard settings.
final class Shortcut {
  private var local: Any?
  private var global: Any?
  private var timer: DispatchWorkItem?
  private var gesture = Taps()
  var action: ((Taps.Action) -> Void)?
  private(set) var inputRevision = 0
  private var pendingEdit = false
  var editSelection: (() -> Void)?
  var pasteLast: (() -> Void)?
  var feedback: ((String) -> Void)?

  func install(trusted: Bool) -> Bool {
    let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
    if local == nil {
      local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
        if self?.handle(event) == true { return nil }
        return event
      }
    }
    if trusted && global == nil {
      global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
        _ = self?.handle(event)
      }
    }
    if !trusted, let token = global {
      NSEvent.removeMonitor(token)
      global = nil
    }
    return global != nil && local != nil
  }
  func reset() {
    pendingEdit = false
    timer?.cancel()
    timer = nil
    gesture.reset()
  }
  func lock() {
    reset()
    gesture.lock()
  }
  @discardableResult
  func handle(_ event: NSEvent) -> Bool {
    if event.type != .flagsChanged {
      if event.type == .keyDown && event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Clipboard.copyTag {
        return false
      }
      inputRevision &+= 1
      if event.type != .keyDown {
        pendingEdit = false
        return false
      }
    }
    if event.type == .keyDown, event.keyCode == 9,
      event.modifierFlags.intersection([.command, .option, .shift, .control]) == [.command, .option, .control] {
      if !event.isARepeat { pasteLast?() }
      return true
    }
    return receive(
      type: event.type, code: event.keyCode, flags: event.modifierFlags, time: event.timestamp)
  }
  @discardableResult
  func receive(
    type: NSEvent.EventType, code: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval
  ) -> Bool {
    let modifiers = flags.intersection([.shift, .command, .control, .option])
    let chord = !modifiers.isEmpty
    // Wait for release so Ctrl-Fn-arrow and other chords never send text.
    if pendingEdit {
      if type == .flagsChanged && (code == 59 || code == 62) && modifiers.isEmpty {
        return false
      }
      pendingEdit = false
      if type == .flagsChanged && code == 63 && !flags.contains(.function)
        && (modifiers.isEmpty || modifiers == .control) {
        editSelection?()
        return false
      }
    }
    if type == .flagsChanged && code == 63 {
      let down = flags.contains(.function)
      if down && chord {
        _ = gesture.other(escape: false)
        pendingEdit = modifiers == .control && gesture.state == .idle
        return false
      }
      if !down {
        timer?.cancel()
        timer = nil
      }
      let result = gesture.fn(down, time: time)
      if case .pressed(let start) = gesture.state, timer == nil {
        let item = DispatchWorkItem { [weak self] in
          guard let self, let result = self.gesture.held(since: start) else { return }
          self.feedback?("Hold detected")
          self.action?(result)
        }
        timer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Taps.holdDelay, execute: item)
      }
      if case .tapped = gesture.state { feedback?("Single tap detected") }
      if let result {
        feedback?(result == .lock ? "Double tap detected" : "Finished")
        action?(result)
      }
      return false
    }
    // Do not interpret an arrow key's synthetic .function flag as a physical Fn.
    if let result = gesture.other(escape: type == .keyDown && code == 53 && !chord) {
      feedback?("Cancelled")
      action?(result)
      return true
    }
    return false
  }
  deinit {
    if let global { NSEvent.removeMonitor(global) }
    if let local { NSEvent.removeMonitor(local) }
    timer?.cancel()
  }
}
