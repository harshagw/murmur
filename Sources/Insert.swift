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
    guard let latest = Self.current(), latest.app.processIdentifier == app.processIdentifier,
      !latest.secure, let field, let current = latest.field, CFEqual(field, current)
    else { return false }
    let role = Self.attribute(field, kAXRoleAttribute) as? String ?? ""
    let editable = Self.attribute(field, "AXEditable") as? Bool
    guard (Self.attribute(field, kAXEnabledAttribute) as? Bool) != false else { return false }
    var writable = DarwinBoolean(false)
    AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &writable)
    var valueWritable = DarwinBoolean(false)
    if !writable.boolValue {
      AXUIElementIsAttributeSettable(field, kAXValueAttribute as CFString, &valueWritable)
    }
    guard
      acceptsText(
        role: role, editable: editable, selectionWritable: writable.boolValue,
        valueWritable: valueWritable.boolValue, bundle: app.bundleIdentifier)
    else { return false }
    if writable.boolValue {
      let status = AXUIElementSetAttributeValue(
        field, kAXSelectedTextAttribute as CFString, text as CFString)
      if status == .success { return true }
      if status == .cannotComplete { return false }
    }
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
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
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
    down.postToPid(app.processIdentifier)
    up.postToPid(app.processIdentifier)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
      guard board.changeCount == token else { return }
      board.clearContents()
      if !saved.isEmpty { board.writeObjects(saved) }
    }
    return true
  }
}
