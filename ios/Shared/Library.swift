import Foundation
import SQLite3

struct Correction: Codable, Equatable {
  var from: String
  var to: String
}
struct Vocabulary: Codable, Equatable {
  var words: [String] = []
  var prompt: [String] = []
  var rules: [Correction] = []
  var phrases: [Correction] = []

  func apply(_ input: String) -> String {
    let trim = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    let spoken = input.trimmingCharacters(in: trim)
    if let exact = phrases.first(where: {
      !$0.from.isEmpty && $0.from.caseInsensitiveCompare(spoken) == .orderedSame
    }) {
      return exact.to
    }
    var output = input
    for rule in rules where !rule.from.isEmpty {
      output = output.replacingOccurrences(of: rule.from, with: rule.to)
    }
    // Restore spelling and capitalization only for full Latin word matches.
    let bank = Set(words.filter { !$0.isEmpty && $0.utf8.count < 100 })
    for token in output.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }) {
      let s = String(token)
      guard s.utf8.allSatisfy({ $0 < 128 }), !bank.contains(s),
        let correct = bank.first(where: { $0.lowercased() == s.lowercased() })
      else { continue }
      let pattern =
        "(?<![a-zA-Z0-9_])" + NSRegularExpression.escapedPattern(for: s) + "(?![a-zA-Z0-9_])"
      output = output.replacingOccurrences(of: pattern, with: correct, options: .regularExpression)
    }
    return output
  }
  static func forInsertion(_ input: String, replacing: Bool, before: String, after: String)
    -> String
  {
    guard replacing || (!before.isEmpty && !after.isEmpty && !after.hasPrefix("\n")) else {
      return input
    }
    return input.trimmingCharacters(in: CharacterSet(charactersIn: "，,。！？!?；;、."))
  }
}

struct Transcript: Codable, Identifiable, Equatable {
  let id: String
  let time: Int64
  let raw: String
  let text: String
  let seconds: Double
  var seq: Int64?
  init(raw: String, text: String, seconds: Double) {
    id = "ios-" + UUID().uuidString
    time = Int64(Date().timeIntervalSince1970 * 1000)
    self.raw = raw
    self.text = text
    self.seconds = seconds
  }
}
struct Change: Decodable {
  let seq: Int64
  let id: String
  let record: Transcript?
  enum CodingKeys: String, CodingKey { case seq, id, deleted }
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    seq = try container.decode(Int64.self, forKey: .seq)
    id = try container.decode(String.self, forKey: .id)
    record =
      try container.decodeIfPresent(Bool.self, forKey: .deleted) == true
      ? nil : Transcript(from: decoder)
  }
}
struct SyncResponse: Decodable {
  let version: Int
  let items: [Change]
  let more: Bool
  let rules: Vocabulary?
}
struct SyncRequest: Encodable {
  let version = 1
  let op = "sync"
  let cursor: Int64
  let items: [Transcript]
  let personal: [String]
}

enum LibraryError: Error { case storage, protocolMismatch }
/// All operations run on the containing app's main actor. A reply advances
/// the cursor and acknowledges exactly the submitted IDs in one transaction.
final class Library {
  private var handle: OpaquePointer?
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()
  init(path: String) throws {
    guard sqlite3_open(path, &handle) == SQLITE_OK else { throw LibraryError.storage }
    try run(
      "CREATE TABLE IF NOT EXISTS entries(id TEXT PRIMARY KEY, stamp INTEGER, payload TEXT, pending INTEGER)"
    )
    try run("CREATE INDEX IF NOT EXISTS chronological ON entries(stamp DESC)")
    try run("CREATE INDEX IF NOT EXISTS pending_upload ON entries(pending,stamp)")
    try run("CREATE TABLE IF NOT EXISTS settings(name TEXT PRIMARY KEY,value TEXT)")
  }
  deinit { sqlite3_close(handle) }
  @discardableResult
  private func run(_ sql: String, _ values: [String] = []) throws -> [String] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
      throw LibraryError.storage
    }
    defer { sqlite3_finalize(statement) }
    for (i, value) in values.enumerated() {
      guard
        sqlite3_bind_text(
          statement, Int32(i + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
          == SQLITE_OK
      else { throw LibraryError.storage }
    }
    var rows = [String]()
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        if let field = sqlite3_column_text(statement, 0) { rows.append(String(cString: field)) }
      default: throw LibraryError.storage
      }
    }
  }
  func setting<T: Decodable>(_ key: String, fallback: T) throws -> T {
    guard let text = try run("SELECT value FROM settings WHERE name=?", [key]).first else {
      return fallback
    }
    return try decoder.decode(T.self, from: Data(text.utf8))
  }
  func save<T: Encodable>(_ key: String, _ value: T) throws {
    try run(
      "INSERT OR REPLACE INTO settings VALUES(?,?)",
      [key, String(decoding: try encoder.encode(value), as: UTF8.self)])
  }
  func save(_ entry: Transcript, pending: Bool = true) throws {
    try run(
      "INSERT OR REPLACE INTO entries VALUES(?,?,?,?)",
      [
        entry.id, String(entry.time), String(decoding: try encoder.encode(entry), as: UTF8.self),
        pending ? "1" : "0",
      ])
  }
  func list(offset: Int = 0, pending: Bool = false) throws -> [Transcript] {
    let sql =
      pending
      ? "SELECT payload FROM entries WHERE pending=1 ORDER BY stamp LIMIT 50"
      : "SELECT payload FROM entries ORDER BY stamp DESC,id LIMIT 50 OFFSET ?"
    return try run(sql, pending ? [] : [String(offset)]).map {
      try decoder.decode(Transcript.self, from: Data($0.utf8))
    }
  }
  func request(personal: [String]) throws -> SyncRequest {
    try SyncRequest(
      cursor: setting("cursor", fallback: Int64(0)), items: list(pending: true), personal: personal)
  }
  func commit(_ reply: SyncResponse, for request: SyncRequest) throws {
    guard reply.version == 1, !reply.more || !reply.items.isEmpty,
      try setting("cursor", fallback: Int64(0)) == request.cursor
    else { throw LibraryError.protocolMismatch }
    try run("BEGIN IMMEDIATE")
    do {
      var cursor = request.cursor
      for row in request.items { try run("UPDATE entries SET pending=0 WHERE id=?", [row.id]) }
      for change in reply.items {
        guard change.seq > cursor else { throw LibraryError.protocolMismatch }
        if let item = change.record {
          try save(item, pending: false)
        } else {
          try run("DELETE FROM entries WHERE id=?", [change.id])
        }
        cursor = change.seq
      }
      if let vocab = reply.rules { try save("rules", vocab) }
      try save("cursor", cursor)
      try run("COMMIT")
    } catch {
      _ = try? run("ROLLBACK")
      throw error
    }
  }
}
