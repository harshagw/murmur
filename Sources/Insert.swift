import AppKit
import Carbon.HIToolbox

struct Destination {
  let app: NSRunningApplication
  let field: AXUIElement?
  private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
  }
  static func current() -> Destination? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid()
    else { return nil }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 0.09)
    let raw = attribute(ax, kAXFocusedUIElementAttribute)
    let field: AXUIElement? = raw.flatMap {
      guard CFGetTypeID($0) == AXUIElementGetTypeID() else { return nil }
      return ($0 as! AXUIElement)
    }
    return Destination(app: app, field: field)
  }
  var secure: Bool {
    IsSecureEventInputEnabled()
      || field.map { Self.attribute($0, kAXSubroleAttribute) as? String == "AXSecureTextField" }
        == true
  }
  func matches(_ other: Destination?) -> Bool {
    guard let other, app.processIdentifier == other.app.processIdentifier else { return false }
    switch (field, other.field) {
    case let (a?, b?): return CFEqual(a, b)
    case (nil, nil): return true
    default: return false
    }
  }

  private func selectionRange() -> CFRange? {
    guard let field, let raw = Self.attribute(field, kAXSelectedTextRangeAttribute),
      CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    guard AXValueGetValue(raw as! AXValue, .cfRange, &range),
      range.location >= 0, range.length >= 0, range.location < Int.max - range.length else { return nil }
    return range
  }

  // Web views can recreate their AX element on focus changes. For a read,
  // resolve the current element and check the app again before each copy.
  private func activeTarget() -> Destination? {
    guard AXIsProcessTrusted(), app.isActive, !secure, let target = Self.current(),
      target.app.processIdentifier == app.processIdentifier, !target.secure else { return nil }
    return target
  }

  private func selectedText() -> String? {
    guard let field else { return nil }
    if let text = Self.attribute(field, kAXSelectedTextAttribute) as? String, !text.isEmpty {
      return text
    }
    guard var range = selectionRange(), range.length > 0,
      let parameter = AXValueCreate(.cfRange, &range) else { return nil }
    var value: CFTypeRef?
    AXUIElementCopyParameterizedAttributeValue(field,
      kAXStringForRangeParameterizedAttribute as CFString, parameter, &value)
    if let text = value as? String, !text.isEmpty { return text }
    // Native controls may only expose the backing string and UTF-16 range.
    if let body = Self.attribute(field, kAXValueAttribute) as? String,
      let slice = Range(NSRange(location: range.location, length: range.length), in: body) {
      return String(body[slice])
    }
    return nil
  }

  @MainActor func readSelection(unchanged: () -> Bool) async -> String? {
    guard unchanged(), let target = activeTarget() else { return nil }
    if let text = target.selectedText() { return text }
    // Some editors copy the whole line at an empty caret.
    if target.selectionRange()?.length == 0, let field = target.field,
      let role = Self.attribute(field, kAXRoleAttribute) as? String,
      ["AXTextField", "AXTextArea", "AXSearchField"].contains(role),
      app.bundleIdentifier != "com.tinyspeck.slackmacgap" { return nil }

    let copied = await Clipboard.readCopy(confirm: true, unchanged: unchanged) {
      guard self.activeTarget() != nil, unchanged(), !Task.isCancelled else { return false }
      return Clipboard.command(key: 8, app: self.app, tag: Clipboard.copyTag)
    }
    guard unchanged(), activeTarget() != nil else { return nil }
    return copied
  }

  func context() -> WritingContext {
    var result = WritingContext(app: app.localizedName ?? "Dictation")
    guard let field, !secure else { return result }
    AXUIElementSetMessagingTimeout(field, 0.04)
    if let window = Self.attribute(field, kAXWindowAttribute),
      CFGetTypeID(window) == AXUIElementGetTypeID(),
      let title = Self.attribute(window as! AXUIElement, kAXTitleAttribute) as? String {
      result.title = String(title.prefix(160))
    }
    guard let range = selectionRange(),
      let count = Self.attribute(field, kAXNumberOfCharactersAttribute) as? Int,
      range.location + range.length <= count else { return result }
    func slice(_ start: Int, _ length: Int) -> String {
      var span = CFRange(location: start, length: length)
      guard length > 0, let param = AXValueCreate(.cfRange, &span) else { return "" }
      var value: CFTypeRef?
      AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString, param, &value)
      return String(((value as? String) ?? "").prefix(length))
    }
    let prior = min(range.location, 400)
    result.before = slice(range.location - prior, prior)
    result.selection = slice(range.location, min(range.length, 200))
    let end = range.location + range.length
    result.after = slice(end, min(count - end, 200))
    return result
  }

  func insert(_ text: String, spacing: Bool = false) -> Bool {
    guard !text.isEmpty, AXIsProcessTrusted(),
      let latest = Self.current(), latest.app.processIdentifier == app.processIdentifier,
      !latest.secure, !secure
    else { return false }
    guard matches(latest) else { return false }
    if let current = latest.field,
      (Self.attribute(current, kAXEnabledAttribute) as? Bool) == false
    { return false }
    var insertion = text
    if spacing, let first = text.first, let last = text.last {
      let context = latest.context()
      if let previous = context.before.last, previous.isLetter || previous.isNumber,
        first.isLetter || first.isNumber { insertion = " " + insertion }
      if let next = context.after.first, next.isLetter || next.isNumber,
        last.isLetter || last.isNumber { insertion += " " }
    }
    guard app.isActive, !IsSecureEventInputEnabled() else { return false }
    if let field = latest.field, latest.selectionRange() != nil {
      var writable = DarwinBoolean(false)
      let attribute = kAXSelectedTextAttribute as CFString
      if AXUIElementIsAttributeSettable(field, attribute, &writable) == .success, writable.boolValue {
        let status = AXUIElementSetAttributeValue(field, attribute, insertion as CFString)
        if status == .success { return true }
        if status == .cannotComplete { return false }
      }
    }
    return Clipboard.paste(insertion, into: app)
  }
}

enum Clipboard {
  @discardableResult static func copy(_ value: String, board: NSPasteboard = .general) -> Bool {
    board.clearContents()
    return board.setString(value, forType: .string)
  }
  static let copyTag: Int64 = 0x4D555243
  static func command(key: CGKeyCode, app: NSRunningApplication, tag: Int64 = 0) -> Bool {
    guard app.isActive, !IsSecureEventInputEnabled(),
      let source = CGEventSource(stateID: .hidSystemState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
    else { return false }
    for event in [down, up] {
      event.flags = .maskCommand
      event.setIntegerValueField(.eventSourceUserData, value: tag)
      event.post(tap: .cghidEventTap)
    }
    return true
  }

  // Copy is asynchronous. Never read the pre-existing clipboard as input.
  @MainActor static func readCopy(board: NSPasteboard = .general, confirm: Bool = false,
    unchanged: () -> Bool, post: () -> Bool
  ) async -> String? {
    guard let first = await copyOnce(board, unchanged: unchanged, post: post) else { return nil }
    // A clipboard change alone cannot identify the writer. Require two matching
    // copies before upload.
    if confirm {
      guard !Task.isCancelled, unchanged(),
        let second = await copyOnce(board, unchanged: unchanged, post: post),
        first.utf8.elementsEqual(second.utf8) else { return nil }
    }
    return first
  }

  @MainActor private static func copyOnce(_ board: NSPasteboard, unchanged: () -> Bool,
    post: () -> Bool
  ) async -> String? {
    let original = board.changeCount
    guard let saved = snapshot(board, forSelection: true), board.changeCount == original, post() else { return nil }
    // Even after cancellation, finish restoring an in-flight copy.
    for _ in 0..<48 {
      await withCheckedContinuation { continuation in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { continuation.resume() }
      }
      let token = board.changeCount
      guard token != original else { continue }
      guard unchanged() else { return nil }
      // clearContents and the actual write can arrive on separate turns.
      if board.types?.isEmpty != false { continue }
      let text = board.string(forType: .string)
      let types = board.types ?? []
      guard board.changeCount == token else { return nil }
      restore(saved, board: board, token: token)
      guard !types.contains(.init("org.nspasteboard.ConcealedType")),
        !types.contains(.init("org.nspasteboard.TransientType")) else { return nil }
      return text
    }
    return nil
  }

  static func restore(_ saved: [NSPasteboardItem], board: NSPasteboard, token: Int) {
    guard board.changeCount == token else { return }
    board.clearContents()
    if !saved.isEmpty { board.writeObjects(saved) }
  }

  // Called only by an explicit user click after automatic capture fails.
  static func manualText(_ board: NSPasteboard = .general) -> String? {
    let token = board.changeCount
    guard let types = board.types, !types.contains(.init("org.nspasteboard.ConcealedType")),
      !types.contains(.init("org.nspasteboard.TransientType")),
      let text = board.string(forType: .string), board.changeCount == token else { return nil }
    return text
  }

  private static func snapshot(_ board: NSPasteboard, forSelection: Bool = false) -> [NSPasteboardItem]? {
    var saved: [NSPasteboardItem] = []
    var bytes = 0
    for item in board.pasteboardItems ?? [] {
      let clone = NSPasteboardItem()
      for type in item.types {
        guard
          type.rawValue != "org.nspasteboard.ConcealedType",
          forSelection || !["public.tiff", "public.png"].contains(type.rawValue),
          let data = item.data(forType: type)
        else { return nil }
        bytes += data.count
        guard bytes <= (forSelection ? 64_000_000 : 2_000_000), clone.setData(data, forType: type) else { return nil }
      }
      saved.append(clone)
    }
    return saved
  }

  static func paste(_ value: String, into app: NSRunningApplication) -> Bool {
    let board = NSPasteboard.general
    let original = board.changeCount
    guard let saved = snapshot(board), board.changeCount == original,
      app.isActive, !IsSecureEventInputEnabled() else { return false }
    let transient = NSPasteboardItem()
    transient.setString(value, forType: .string)
    transient.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
    transient.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
    board.clearContents()
    guard board.writeObjects([transient]) else {
      board.writeObjects(saved)
      return false
    }
    let token = board.changeCount
    guard command(key: 9, app: app) else {
      restore(saved, board: board, token: token)
      return false
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      restore(saved, board: board, token: token)
    }
    return true
  }
}
