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
