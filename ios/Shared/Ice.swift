import CryptoKit
import Foundation

struct IceOptions: Codable, Equatable {
  var schema: String { "rime_ice" }
  var traditional = false, emoji = false, single = false, wide = false, asciiPunctuation = false
  var mixed = false
  static var current: Self { Group.read("ice-options", as: Self.self) ?? Self() }
}

struct IceBatch: Codable {
  var snapshots = [Data]()
  var phrases = [String]()
  static func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  static func valid(_ data: Data) -> Bool {
    guard
      let head = String(data: data.prefix(512), encoding: .utf8)
        ?? String(data: data, encoding: .utf8)
    else { return false }
    let lines = head.components(separatedBy: .newlines)
    return lines.first == "# Rime user dictionary" && lines.contains("#@/db_name\trime_ice")
      && lines.filter { $0.hasPrefix("#@/db_name") }.count == 1
  }
  static func mergePhrases(_ lists: [String]) -> String {
    var keys = Set<String>()
    var out = [String]()
    for text in lists {
      for row in text.split(whereSeparator: { $0.isNewline }) where !row.hasPrefix("#") {
        var cols = row.split(separator: "\t", omittingEmptySubsequences: false)
        if cols.count == 1 {
          let legacy = row.split(whereSeparator: { $0.isWhitespace })
          if legacy.count == 3 && Int(legacy[2]) != nil { cols = legacy }
        }
        guard (2...3).contains(cols.count), !cols[0].isEmpty, !cols[1].isEmpty,
          keys.insert(cols.prefix(2).joined(separator: "\t")).inserted
        else { continue }
        out.append(cols.joined(separator: "\t"))
      }
    }
    return "# Rime table\n# coding: utf-8\n#@/db_name\tcustom_phrase.txt\n#@/db_type\ttabledb\n"
      + out.joined(separator: "\n") + "\n"
  }
  static func load(_ folder: URL) throws -> Self {
    var batch = Self()
    var seen = Set<String>()
    var error: Error?
    let fm = FileManager.default
    guard
      let files = fm.enumerator(
        at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants],
        errorHandler: { _, e in
          error = e
          return false
        })
    else { throw CocoaError(.fileReadNoPermission) }
    for case let url as URL in files {
      if try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
        files.skipDescendants()
        continue
      }
      let name = url.lastPathComponent
      guard
        name == "custom_phrase.txt" || (name.hasPrefix("rime_ice.userdb") && name.hasSuffix(".txt"))
      else { continue }
      let data = try Data(contentsOf: url)
      guard seen.insert(hash(data)).inserted else { continue }
      if name == "custom_phrase.txt" {
        batch.phrases.append(try String(contentsOf: url, encoding: .utf8))
      } else {
        guard valid(data) else { throw CocoaError(.fileReadCorruptFile) }
        batch.snapshots.append(data)
      }
    }
    if let error { throw error }
    return batch
  }
}
