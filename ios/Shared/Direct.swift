import Foundation
import Security

struct SpeechRequest: Encodable {
  let version = 1
  let op = "voice"
  let audio: Data
}
struct SpeechAnswer: Decodable {
  let version: Int
  let text: String
  let formatted: String?
}

// Use only the pre-existing App Group for the keyboard's revocable Keychain item.
// Never write pairing material to the shared files or to the WebKit page.
enum DirectPair {
  private static var item: [String: Any]? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "SayItGroup") as? String else {
      return nil
    }
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.sayit.keyboard.mac",
      kSecAttrAccount as String: "voice", kSecAttrAccessGroup as String: group,
    ]
  }
  static func update(_ pair: Pairing?) -> Bool {
    guard let query = item else { return false }
    // Reopening the phone app must not briefly disable an unchanged pairing.
    if let pair, load() == pair { return true }
    Group.write(false, "direct-enabled")
    guard let pair else {
      let status = SecItemDelete(query as CFDictionary)
      return status == errSecSuccess || status == errSecItemNotFound
    }
    let fields: [String: Any] = [
      kSecValueData as String: Data(pair.code.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(query.merging(fields) { _, b in b } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { return false }
    return Group.write(true, "direct-enabled")
  }
  static func load() -> Pairing? {
    guard Group.read("direct-enabled", as: Bool.self) == true, var query = item else { return nil }
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
      let data = value as? Data
    else { return nil }
    return Pairing(String(decoding: data, as: UTF8.self))
  }
}
struct StandbyRoute: Codable {
  var id = UUID().uuidString
  var created = Date()
  enum CodingKeys: String, CodingKey { case id, created }
  var link: URL? { URL(string: "shengjian-voice://standby/" + id) }
  func accepts(_ url: URL) -> Bool { url == link && abs(created.timeIntervalSinceNow) < 120 }
}
enum KeyboardHistory {
  static func save(_ record: Transcript) -> Bool {
    Group.write(record, "Library/speech-" + record.id)
  }
  static func collect(_ db: Library) throws -> Bool {
    guard let dir = Group.url?.appendingPathComponent("Library") else { return false }
    var changed = false
    for name in try FileManager.default.contentsOfDirectory(atPath: dir.path)
    where name.hasPrefix("speech-ios-") {
      guard let t = Group.read("Library/" + name, as: Transcript.self), name == "speech-" + t.id
      else { continue }
      try db.save(t)
      try FileManager.default.removeItem(at: dir.appendingPathComponent(name))
      changed = true
    }
    return changed
  }
}

enum KeyboardVoice {
  static func recognize(_ audio: Data, pair: Pairing) async throws -> Transcript {
    guard audio.count >= 1600, audio.count % 2 == 0, DirectPair.load() == pair else {
      throw LinkError.invalid
    }
    return try await exchange(audio, pair: pair)
  }
  static func exchange(_ audio: Data, pair: Pairing) async throws -> Transcript {
    let request = try JSONEncoder().encode(SpeechRequest(audio: audio))
    let reply = try await Wire.exchange(
      request, with: pair, timeout: min(35, 5 + Double(audio.count) / 64000))
    let answer = try JSONDecoder().decode(SpeechAnswer.self, from: reply)
    guard answer.version == 1, !answer.text.isEmpty else { throw LinkError.invalid }
    return Transcript(
      raw: answer.text, text: answer.formatted ?? answer.text, seconds: Double(audio.count) / 32000)
  }
}

// Created only when the user taps "手机转写" after a failed Mac exchange.
struct LocalRescue {
  let id = UUID().uuidString
  let created = Date()
  let pcm: Data
  struct Payload: Codable {
    let id: String
    let created: Date
    let pcm: Data
  }
  static let key = "Library/keyboard-rescue"
  var link: URL? { URL(string: "shengjian-voice://recover/" + id) }
  static func pending() -> Payload? {
    guard let data = Group.read(key, as: Payload.self) else { return nil }
    guard abs(data.created.timeIntervalSinceNow) < 120 else {
      remove()
      return nil
    }
    return data
  }
  static func remove() {
    if let path = Group.url?.appendingPathComponent(key) {
      try? FileManager.default.removeItem(at: path)
    }
  }
  func stage() -> Bool {
    guard abs(created.timeIntervalSinceNow) < 120 else { return false }
    if let existing = Self.pending() { return existing.id == id }
    return Group.write(Payload(id: id, created: created, pcm: pcm), Self.key)
  }
}
