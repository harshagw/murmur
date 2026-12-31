import Foundation
import SQLite3

// Timings come from the event, independent of the speed of the microphone or UI.
struct Taps {
  enum Action: Equatable { case hold, lock, finish, cancel }
  enum State: Equatable {
    case idle
    case pressed(Double)
    case tapped(Double)
    case holding, lockedDown, locked, finishingDown
  }
  static let holdDelay = 0.18
  static let doubleGap = 0.46
  private(set) var state: State = .idle

  mutating func reset() { state = .idle }
  mutating func lock() { state = .locked }

  mutating func held(since start: Double) -> Action? {
    guard state == .pressed(start) else { return nil }
    state = .holding
    return .hold
  }
  mutating func fn(_ pressed: Bool, time: Double) -> Action? {
    switch (state, pressed) {
    case (.tapped(let up), true) where time >= up && time - up <= Self.doubleGap:
      state = .lockedDown
      return .lock
    case (.idle, true), (.tapped, true):
      state = .pressed(time)
    case (.pressed(let down), false):
      state = time - down <= 0.32 ? .tapped(time) : .idle
    case (.holding, false), (.finishingDown, false):
      reset()
      return .finish
    case (.lockedDown, false): state = .locked
    case (.locked, true): state = .finishingDown
    default: break
    }
    return nil
  }
  mutating func other(escape: Bool) -> Action? {
    switch state {
    case .pressed, .tapped: reset()
    case .holding, .lockedDown, .locked, .finishingDown:
      if escape {
        reset()
        return .cancel
      }
      if state == .finishingDown { state = .locked }
    default: break
    }
    return nil
  }
}

enum SelectionEdit {
  static let byteLimit = 12_000

  static func accepts(_ text: String) -> Bool {
    text.utf8.count <= byteLimit && text.contains(where: { !$0.isWhitespace })
  }

  static func result(_ output: String) -> String? {
    let body = output.trimmingCharacters(in: .whitespacesAndNewlines)
    return body.isEmpty ? nil : body
  }
}

struct Transcript {
  struct Word: Decodable {
    let text: String
    let join: Bool?
  }
  // When preview is hidden, leave the partial word arrays undecoded.
  struct FinalEvent: Decodable {
    let type: String
    let words: [Word]?
  }
  struct Event: Decodable {
    let type: String
    let words, open, tail: [Word]?
  }
  var final = ""
  var draft = ""
  private let decoder = JSONDecoder()
  private func append(_ words: [Word]?, to text: inout String) {
    for word in words ?? [] {
      if !text.isEmpty && word.join != true { text += " " }
      text += word.text
    }
  }
  mutating func accept(_ data: Data, preview: Bool = true) throws {
    if !preview {
      draft = ""
      for e in try decoder.decode([FinalEvent].self, from: data)
        where e.type == "replace" || e.type == "commit" {
        if e.type == "replace" { final = "" }
        append(e.words, to: &final)
      }
      return
    }
    for e in try decoder.decode([Event].self, from: data) {
      switch e.type {
      case "replace", "commit":
        if e.type == "replace" { final = "" }
        append(e.words, to: &final)
        draft = ""
      case "partial":
        draft = ""
        append(e.open, to: &draft)
        append(e.tail, to: &draft)
      default: break
      }
    }
  }
  var preview: String {
    String((String(final.suffix(120)) + " " + draft).suffix(120)).trimmingCharacters(
      in: .whitespaces)
  }
}

enum CleanupPolicy {
  static func isShortReply(_ text: String) -> Bool {
    text.split(maxSplits: 5, whereSeparator: { $0.isWhitespace }).count <= 5
  }

  static func spokenCommand(_ text: String, in context: WritingContext?) -> String? {
    guard context?.isNativeTerminal == true, !text.contains(where: \.isNewline) else { return nil }
    var phrase = text.trimmingCharacters(in: .whitespaces).lowercased()
    if phrase.last == "." { phrase.removeLast() }
    let words = phrase.split(whereSeparator: \.isWhitespace)
    guard let first = words.first, first == "git" || first == "get" else { return nil }
    // Match the entire utterance. Longer commands and dictated arguments go through cleanup.
    switch words.dropFirst().joined(separator: " ") {
    case "commit dash m": return "git commit -m"
    case "status dash dash short", "status double dash short", "status two dashes short":
      return "git status --short"
    case "diff dash dash name only", "diff double dash name only", "diff two dashes name only":
      return "git diff --name-only"
    default: return nil
    }
  }
}

struct CleanupDetails: Codable {
  struct Usage: Codable {
    struct OutputDetails: Codable { let reasoning_tokens: Int? }
    struct InputDetails: Codable { let cached_tokens: Int? }
    let input_tokens, output_tokens, total_tokens: Int?
    let input_tokens_details: InputDetails?
    let output_tokens_details: OutputDetails?
  }

  let original, requestedModel: String
  var outcome: String
  var prompt, returnedText, returnedModel, requestID, responseID, errorCode: String?
  var httpStatus, milliseconds: Int?
  var headersMilliseconds, firstTextMilliseconds, finalizationMilliseconds: Int?
  var reportedEffort: String?
  var usage: Usage?
}

struct Record: Identifiable {
  let id: Int64
  let date: Date
  let app, text: String
  let duration: Int?
  var isSelection: Bool { duration == nil }
}

final class History {
  private var db: OpaquePointer?
  private let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  init(_ root: URL) throws {
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard sqlite3_open(root.appendingPathComponent("history.sqlite").path, &db) == SQLITE_OK,
      sqlite3_exec(
        db,
        """
        PRAGMA secure_delete=ON;
        PRAGMA cache_size=-512;
        CREATE TABLE IF NOT EXISTS notes(id INTEGER PRIMARY KEY, stamp REAL, app TEXT, body TEXT, seconds INTEGER);
        """, nil, nil, nil) == SQLITE_OK
    else {
      sqlite3_close(db)
      db = nil
      throw CocoaError(.fileWriteUnknown)
    }
    if !hasCleanupColumn(),
      sqlite3_exec(db, "ALTER TABLE notes ADD COLUMN cleanup TEXT", nil, nil, nil) != SQLITE_OK,
      !hasCleanupColumn()
    {
      sqlite3_close(db)
      db = nil
      throw CocoaError(.fileWriteUnknown)
    }
  }

  private func hasCleanupColumn() -> Bool {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT cleanup FROM notes LIMIT 0", -1, &statement, nil)
      == SQLITE_OK
    else { return false }
    sqlite3_finalize(statement)
    return true
  }

  deinit { sqlite3_close(db) }
  func add(_ body: String, app: String, duration: Int?, cleanup: CleanupDetails? = nil) -> Bool {
    var s: OpaquePointer?
    guard sqlite3_prepare_v2(db, "INSERT INTO notes(stamp,app,body,seconds,cleanup) VALUES(?,?,?,?,?)", -1, &s, nil) == SQLITE_OK
    else { return false }
    defer { sqlite3_finalize(s) }
    sqlite3_bind_double(s, 1, Date().timeIntervalSince1970)
    sqlite3_bind_text(s, 2, app, -1, copy)
    sqlite3_bind_text(s, 3, body, -1, copy)
    // An unbound seconds column is NULL for text edits. Zero is a valid voice duration.
    if let duration { sqlite3_bind_int64(s, 4, Int64(duration)) }
    if let cleanup, let data = try? JSONEncoder().encode(cleanup) {
      sqlite3_bind_text(s, 5, String(decoding: data, as: UTF8.self), -1, copy)
    }
    return sqlite3_step(s) == SQLITE_DONE
  }
  func page(_ query: String, before: Int64 = .max, voiceOnly: Bool = false) -> [Record] {
    var s: OpaquePointer?
    let sql =
      "SELECT id, stamp, app, body, seconds FROM notes WHERE id < ? AND \(voiceOnly ? "seconds IS NOT NULL AND " : "")(? = '' OR instr(lower(body),lower(?)) OR instr(lower(app),lower(?))) ORDER BY id DESC LIMIT 40"
    guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(s) }
    sqlite3_bind_int64(s, 1, before)
    for i: Int32 in 2...4 { sqlite3_bind_text(s, i, query, -1, copy) }
    var rows: [Record] = []
    while sqlite3_step(s) == SQLITE_ROW {
      rows.append(
        Record(
          id: sqlite3_column_int64(s, 0),
          date: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
          app: String(cString: sqlite3_column_text(s, 2)),
          text: String(cString: sqlite3_column_text(s, 3)),
          duration: sqlite3_column_type(s, 4) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, 4))))
    }
    return rows
  }
  func cleanup(for id: Int64) -> CleanupDetails? {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT cleanup FROM notes WHERE id = ?", -1, &statement, nil)
      == SQLITE_OK
    else { return nil }
    defer { sqlite3_finalize(statement) }
    sqlite3_bind_int64(statement, 1, id)
    guard sqlite3_step(statement) == SQLITE_ROW, let value = sqlite3_column_text(statement, 0)
    else { return nil }
    return try? JSONDecoder().decode(CleanupDetails.self, from: Data(String(cString: value).utf8))
  }

  func update(_ row: Record, text: String, details: CleanupDetails? = nil) -> Bool {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    let original = cleanup(for: row.id)
    let saved = details ?? original ?? CleanupDetails(
      original: row.text, requestedModel: "", outcome: "Edited in History")
    guard let data = try? JSONEncoder().encode(saved) else { return false }
    var statement: OpaquePointer?
    let sql = "UPDATE notes SET body=?, cleanup=? WHERE id=? AND body=?"
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
    defer { sqlite3_finalize(statement) }
    sqlite3_bind_text(statement, 1, text, -1, copy)
    sqlite3_bind_text(statement, 2, String(decoding: data, as: UTF8.self), -1, copy)
    sqlite3_bind_int64(statement, 3, row.id)
    sqlite3_bind_text(statement, 4, row.text, -1, copy)
    return sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(db) == 1
  }

  func delete(_ id: Int64?) -> Bool {
    sqlite3_exec(db, "DELETE FROM notes" + (id.map { " WHERE id = \($0)" } ?? ""), nil, nil, nil)
      == SQLITE_OK
  }
}

// A browser page or an editor window alone is not proof that the caret is in a text field.
func acceptsText(
  role: String, editable: Bool?, selectionWritable: Bool, valueWritable: Bool, bundle: String?
) -> Bool {
  if editable == true || selectionWritable { return true }
  if role == "AXTextArea", ["com.apple.Terminal", "com.googlecode.iterm2"].contains(bundle ?? "") {
    return true
  }
  guard editable != false else { return false }
  return valueWritable
    && ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"].contains(role)
}

extension History {
  func totals() -> (seconds: Int, count: Int) {
    var s: OpaquePointer?
    guard
      sqlite3_prepare_v2(db, "SELECT sum(seconds),count(*) FROM notes", -1, &s, nil) == SQLITE_OK
    else { return (0, 0) }
    defer { sqlite3_finalize(s) }
    guard sqlite3_step(s) == SQLITE_ROW else { return (0, 0) }
    return (Int(sqlite3_column_int64(s, 0)), Int(sqlite3_column_int64(s, 1)))
  }
}

enum Vocabulary {
  static var saved: String {
    get { UserDefaults.standard.string(forKey: "chatGPTDictionary") ?? "" }
    set { UserDefaults.standard.set(newValue, forKey: "chatGPTDictionary") }
  }

  static func entries(_ text: String) -> [String] {
    var seen = Set<String>()
    return text.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
  }

  static func hints(_ text: String, matching context: String) -> String {
    let terms = entries(text).filter { $0.count <= 80 }.compactMap {
      $0.components(separatedBy: "→").last?.trimmingCharacters(in: .whitespaces)
    }
    var matched = [String]()
    var others = [String]()
    for term in entries(terms.joined(separator: "\n")) {
      if context.localizedCaseInsensitiveContains(term) { matched.append(term) }
      else { others.append(term) }
    }
    return (matched + others).prefix(32).joined(separator: "\n")
  }
}

struct WritingContext: Encodable {
  private static let terminalApps = ["terminal", "iterm", "iterm2", "warp", "ghostty"]
  var app: String
  var title = ""
  var before = ""
  var selection = ""
  var after = ""

  var nearby: String { [before, selection, after].joined(separator: " ") }
  var isNativeTerminal: Bool { Self.terminalApps.contains(app.lowercased()) }

  var style: String {
    let name = app.lowercased()
    let browser = ["chrome", "safari", "firefox", "edge", "arc", "brave", "zen", "orion"]
      .contains { name.contains($0) }
    let source = browser ? title.lowercased() : name
    func matches(_ apps: [String]) -> Bool {
      apps.contains { source == $0 || source.hasSuffix(" - " + $0)
        || source.hasSuffix(" — " + $0) || source.hasPrefix($0 + " - ")
        || source.hasPrefix($0 + " | ") || source.hasSuffix(" | " + $0) }
    }
    if matches(Self.terminalApps) {
      return "Terminal. Keep literal commands, case, flags and paths. Avoid added sentence punctuation on commands."
    }
    if matches(["codex", "chatgpt", "claude", "gemini"]) {
      return "AI prompt. Keep the speaker's requests, constraints and questions precise. Never answer them."
    }
    if matches(["cursor", "code", "visual studio code", "xcode", "windsurf", "github"]) {
      return "Development. Preserve identifiers, filenames, syntax and technical phrasing."
    }
    if matches(["mail", "gmail", "outlook", "microsoft outlook"]) {
      return "Email. Use polished, professional paragraphs. Avoid adding greetings or signatures."
    }
    if matches(["messages", "slack", "whatsapp", "discord", "telegram", "teams"]) {
      return "Chat. Keep it conversational and concise. Preserve casual phrasing."
    }
    if matches(["notes", "notion", "pages", "google docs", "word", "microsoft word"]) {
      return "Document. Use readable paragraphs and format clearly spoken lists."
    }
    return "General. Preserve the speaker's natural tone."
  }
}
