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
  static func copy(_ value: String) {
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(value, forType: .string)
  }
  static func paste(_ value: String, into app: NSRunningApplication) -> Bool {
    let board = NSPasteboard.general
    let original = board.changeCount
    var saved: [NSPasteboardItem] = []
    var bytes = 0
    for item in board.pasteboardItems ?? [] {
      let clone = NSPasteboardItem()
      for type in item.types {
        guard
          !["public.tiff", "public.png", "org.nspasteboard.ConcealedType"].contains(type.rawValue),
          let data = item.data(forType: type)
        else { return false }
        bytes += data.count
        guard bytes <= 2_000_000, clone.setData(data, forType: type) else { return false }
      }
      saved.append(clone)
    }
    guard board.changeCount == original, app.isActive, !IsSecureEventInputEnabled(),
      let source = CGEventSource(stateID: .hidSystemState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
    else { return false }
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
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      guard board.changeCount == token else { return }
      board.clearContents()
      if !saved.isEmpty { board.writeObjects(saved) }
    }
    return true
  }
}
