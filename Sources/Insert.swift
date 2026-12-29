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
  func insert(_ text: String) -> Bool {
    guard !text.isEmpty, AXIsProcessTrusted(),
      let latest = Self.current(), latest.app.processIdentifier == app.processIdentifier,
      !latest.secure, !secure
    else { return false }
    // Some applications do not expose a focused accessibility element.
    if let field, let current = latest.field, !CFEqual(field, current) { return false }
    if let current = latest.field,
      (Self.attribute(current, kAXEnabledAttribute) as? Bool) == false
    { return false }
    return Clipboard.paste(text, into: app)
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
