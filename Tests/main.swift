import AVFoundation
import AppKit

let keyboard = Shortcut()
var actions: [Taps.Action] = []
keyboard.action = { actions.append($0) }
func fn(_ down: Bool, _ time: Double) {
  // Local event objects only. Never post test input to other applications.
  let event = NSEvent.keyEvent(
    with: .flagsChanged, location: .zero,
    modifierFlags: down ? .function : [], timestamp: time, windowNumber: 0, context: nil,
    characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 63)!
  precondition(!keyboard.handle(event))
}
func waitForHold() {
  RunLoop.current.run(until: Date(timeIntervalSinceNow: Taps.holdDelay + 0.08))
}
fn(true, 1)
waitForHold()
precondition(actions == [.hold])
fn(false, 2)
precondition(actions == [.hold, .finish])
actions = []
fn(true, 3)
fn(false, 3.08)
fn(true, 3.24)
fn(false, 3.34)
waitForHold()
precondition(actions == [.lock])
fn(true, 6)
fn(false, 6.07)
precondition(actions == [.lock, .finish])
actions = []
fn(true, 7)
fn(false, 7.04)
fn(true, 7.9)
fn(false, 8)
fn(true, 10)
keyboard.receive(type: .keyDown, code: 123, flags: .function, time: 10.05)
waitForHold()
fn(false, 10.7)
precondition(actions.isEmpty)
fn(true, 11)
fn(false, 11.09)
fn(true, 11.25)
fn(false, 11.3)
precondition(keyboard.receive(type: .keyDown, code: 53, flags: [], time: 12))
precondition(actions == [.lock, .cancel])
actions = []
fn(true, 13)
waitForHold()
keyboard.receive(type: .keyDown, code: 53, flags: .function, time: 13.3)
fn(false, 13.5)
precondition(actions == [.hold, .cancel])
actions = []
fn(true, 15)
fn(false, 15.05)
fn(true, 15.4)
waitForHold()
fn(false, 16.5)
precondition(actions == [.lock])
fn(true, 17)
keyboard.receive(type: .keyDown, code: 124, flags: .function, time: 17.04)
fn(false, 17.1)
precondition(actions == [.lock])
fn(true, 18)
fn(false, 18.05)
precondition(actions == [.lock, .finish])
print("PASS • held Fn, release, hands-free latch, single-tap finish, slow taps, Fn-arrow and Esc")

var edits = 0
keyboard.editSelection = { edits += 1 }
actions = []
func controlFn(_ time: Double) {
  keyboard.receive(type: .flagsChanged, code: 59, flags: .control, time: time)
  keyboard.receive(type: .flagsChanged, code: 63, flags: [.control, .function], time: time + 0.01)
}
controlFn(19)
waitForHold()
precondition(edits == 0 && actions.isEmpty)
keyboard.receive(type: .flagsChanged, code: 63, flags: .control, time: 19.4)
keyboard.receive(type: .flagsChanged, code: 59, flags: [], time: 19.5)
precondition(edits == 1)
controlFn(20)
keyboard.receive(type: .flagsChanged, code: 59, flags: .function, time: 20.1)
fn(false, 20.2)
precondition(edits == 2)
controlFn(21)
keyboard.receive(type: .keyDown, code: 123, flags: [.control, .function], time: 21.1)
fn(false, 21.2)
keyboard.receive(type: .flagsChanged, code: 63, flags: [.shift, .control, .function], time: 22)
fn(false, 22.1)
keyboard.lock()
controlFn(23)
fn(false, 23.1)
precondition(edits == 2 && actions.isEmpty)
keyboard.receive(type: .keyDown, code: 53, flags: [], time: 24)
precondition(actions == [.cancel])

precondition(!SelectionEdit.accepts("  \n"))
precondition(SelectionEdit.accepts(String(repeating: "é", count: 6000)))
precondition(!SelectionEdit.accepts(String(repeating: "é", count: 6001)))
precondition(SelectionEdit.result("  \n") == nil)
precondition(SelectionEdit.result("Café.\n\nSecond line.\n") == "Café.\n\nSecond line.")
keyboard.lock()
fn(true, 25)
fn(false, 25.1)
precondition(actions == [.cancel, .finish])
print("PASS • Ctrl-Fn, chord conflicts, preview shortcuts, UTF-8 limit and paragraphs")

// Exercise asynchronous copy on a private pasteboard with no real keystrokes.
var copyTestsDone = false
Task { @MainActor in
  let board = NSPasteboard.withUniqueName()
  defer { board.releaseGlobally() }
  board.clearContents()
  board.setString("original", forType: .string)
  let rich = NSPasteboard.PasteboardType("local.murmur.test")
  board.setData(Data([1, 2, 3]), forType: rich)
  let copied = await Clipboard.readCopy(board: board, unchanged: { true }) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
      board.clearContents()
      board.setString("selected", forType: .string)
    }
    return true
  }
  precondition(copied == "selected" && board.string(forType: .string) == "original")
  precondition(board.data(forType: rich) == Data([1, 2, 3]))
  var attempts = 0
  let mismatch = await Clipboard.readCopy(board: board, confirm: true, unchanged: { true }) {
    attempts += 1
    board.clearContents()
    board.setString(attempts == 1 ? "unrelated" : "selected", forType: .string)
    return true
  }
  precondition(attempts == 2 && mismatch == nil && board.string(forType: .string) == "original")
  let stale = await Clipboard.readCopy(board: board, unchanged: { true }) { true }
  precondition(stale == nil && board.string(forType: .string) == "original")
  let changed = await Clipboard.readCopy(board: board, unchanged: { false }) {
    board.clearContents()
    board.setString("new user copy", forType: .string)
    return true
  }
  precondition(changed == nil && board.string(forType: .string) == "new user copy")
  board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
  let secret = await Clipboard.readCopy(board: board, unchanged: { true }) {
    preconditionFailure("Never overwrite concealed clipboard contents")
  }
  precondition(secret == nil)
  precondition(Clipboard.manualText(board) == nil)
  let imageData = Data(repeating: 42, count: 2_000_001)
  board.clearContents()
  board.setData(imageData, forType: .png)
  var writes = 0
  let imageCopy = await Clipboard.readCopy(board: board, confirm: true, unchanged: { true }) {
    writes += 1
    board.clearContents()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      board.setString("Selection from a web view", forType: .string)
    }
    return true
  }
  precondition(writes == 2 && imageCopy == "Selection from a web view")
  precondition(board.data(forType: .png) == imageData)
  let longEdit = String(repeating: "One paragraph.\n\n", count: 600)
  precondition(Clipboard.copy(longEdit, board: board))
  precondition(board.string(forType: .string) == longEdit)
  precondition(Clipboard.manualText(board) == longEdit)
  copyTestsDone = true
}
let copyDeadline = Date(timeIntervalSinceNow: 4)
while !copyTestsDone && Date() < copyDeadline {
  RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
}
precondition(copyTestsDone)
print("PASS • delayed copy, clipboard restoration, stale text, concurrent copy and concealed data")

for role in ["AXWebArea", "AXGroup", "AXButton", "AXWindow", "AXStaticText", ""] {
  precondition(
    !acceptsText(
      role: role, editable: nil, selectionWritable: false, valueWritable: false,
      bundle: "com.microsoft.VSCode"))
}
precondition(
  acceptsText(
    role: "AXTextField", editable: nil, selectionWritable: false, valueWritable: true, bundle: nil))
precondition(
  acceptsText(
    role: "AXGroup", editable: true, selectionWritable: false, valueWritable: false, bundle: nil))
precondition(
  acceptsText(
    role: "AXTextArea", editable: nil, selectionWritable: false, valueWritable: false,
    bundle: "com.googlecode.iterm2"))
print("PASS • focus rules for editable fields, unfocused windows, web pages and terminals")
precondition(CleanupPolicy.isShortReply("  Yes,  I’ll be there.  "))
precondition(CleanupPolicy.isShortReply("one two three four five"))
precondition(!CleanupPolicy.isShortReply("one two three four five\nsix"))
let terminal = WritingContext(app: "iTerm2")
precondition(CleanupPolicy.spokenCommand("Get commit dash M.", in: terminal) == "git commit -m")
precondition(CleanupPolicy.spokenCommand("git status two dashes short", in: terminal) == "git status --short")
precondition(CleanupPolicy.spokenCommand("get diff double dash name only", in: terminal) == "git diff --name-only")
for line in ["get a commitment before Friday", "get commit dash m quote change log end quote",
             "get commit dash m\nthen open the file", "get commit dash m?", "git commit -m"] {
  precondition(CleanupPolicy.spokenCommand(line, in: terminal) == nil)
}
precondition(CleanupPolicy.spokenCommand("get commit dash m", in: nil) == nil)
precondition(CleanupPolicy.spokenCommand("get commit dash m", in: WritingContext(app: "Chrome", title: "Terminal")) == nil)
var hidden = Transcript()
try hidden.accept(Data(#"[{"type":"partial","open":[{"text":"Hi"}]},{"type":"commit","words":[{"text":"Hello"}]}]"#.utf8), preview: false)
precondition(hidden.final == "Hello" && hidden.draft.isEmpty)
try hidden.accept(Data(#"[{"type":"replace","words":[{"text":"Hi"},{"text":"!","join":true}]}]"#.utf8), preview: false)
precondition(hidden.final == "Hi!")
print("PASS • instant reply boundaries, local spoken commands, and hidden preview corrections")
var t = Transcript()
try t.accept(Data(#"[{"type":"partial","open":[{"text":"Hi"}],"tail":[{"text":"Sam"}]}]"#.utf8))
precondition(t.preview == "Hi Sam" && t.final.isEmpty)
try t.accept(
  Data(
    #"[{"type":"commit","words":[{"text":"Hello"},{"text":"!","join":true}]},{"type":"partial","open":[{"text":"Later"}]}]"#
      .utf8))
precondition(t.preview == "Hello! Later" && t.final == "Hello!")
try t.accept(Data(#"[{"type":"replace","words":[{"text":"Hello, Sam!"}]}]"#.utf8))
precondition(t.final == "Hello, Sam!")
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: dir) }
let h = try History(dir)
for i in 0..<85 { precondition(h.add("test \(i)", app: "Notes", duration: 5)) }
precondition(h.page("").count == 40 && h.page("", before: 6).count == 5)
precondition(h.page("NOTES").count == 40 && h.page("TEST 84").first?.text == "test 84")
let latest = h.page("").first!
precondition(h.update(latest, text: "edited"))
precondition(!h.update(latest, text: "stale"))
precondition(h.page("edited").first?.id == latest.id)
precondition(h.cleanup(for: latest.id)?.original == "test 84")
precondition(h.update(h.page("").first!, text: "edited again"))
precondition(h.cleanup(for: latest.id)?.original == "test 84")
precondition(Vocabulary.entries("DevRev\n devrev \n\nKaze") == ["DevRev", "Kaze"])
precondition(Vocabulary.hints("Kaze\nMarmer → Murmur\nmurmur", matching: "Murmur") == "Murmur\nKaze")
let words = (1...40).map { "term\($0)" }.joined(separator: "\n")
precondition(Vocabulary.hints(words, matching: "").split(separator: "\n").count == 32)
precondition(WritingContext(app: "Safari", title: "Inbox - Gmail").style.hasPrefix("Email"))
precondition(WritingContext(app: "Codex").style.hasPrefix("AI prompt"))
let details = CleanupDetails(original: "hello world", requestedModel: "test", outcome: "Completed.")
precondition(h.add("Hello, world!", app: "Slack", duration: nil, cleanup: details))
let selectionRow = h.page("Slack").first!
precondition(selectionRow.isSelection && h.cleanup(for: selectionRow.id)?.original == "hello world")
precondition(h.page("", voiceOnly: true).first?.id == latest.id)
precondition(h.totals().seconds == 425 && h.totals().count == 86)
precondition(h.update(selectionRow, text: "Hello again"))
precondition(h.page("Hello again").first?.isSelection == true)
precondition(h.delete(selectionRow.id))
precondition(h.delete(85) && h.page("84").isEmpty)
precondition(h.delete(nil) && h.page("").isEmpty)
print("PASS • partials, corrections, history, pagination and delete")
if CommandLine.arguments.count > 1 {
  let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
  let decoder = Decoder()
  let queue = DispatchQueue(label: "test.audio")
  let capture = Capture(queue, decoder)
  decoder.previewEnabled = false
  try decoder.load(URL(fileURLWithPath: "Murmur.app/Contents/Resources"))
  try decoder.begin(beam: 8, threads: 2, title: "Speech", nearby: "Americans", hints: "Kennedy")
  try capture.prepare(file.processingFormat)
  let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4800)!
  var updates = 0
  capture.update = { text, _ in
    precondition(text.isEmpty)
    updates += 1
  }
  while file.framePosition < file.length {
    try file.read(into: input, frameCount: 4800)
    capture.enqueue(input)
    queue.sync {}
  }
  var done = false
  capture.stop(cancel: false) { result in
    let text = try! result.get()
    precondition(text.lowercased().contains("country") && updates > 0)
    precondition(h.add(text, app: "Test", duration: 11))
    precondition(h.page("").first?.text == text)
    print(
      "PASS • \(file.processingFormat.sampleRate) Hz audio → microphone buffer pool → converter → TinyASR → history, preview hidden"
    )
    done = true
  }
  while !done { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03)) }
}
