import Foundation

enum Group {
  static var url: URL? {
    guard let name = Bundle.main.object(forInfoDictionaryKey: "SayItGroup") as? String else {
      return nil
    }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name)
  }
  static func read<T: Decodable>(_ key: String, as: T.Type) -> T? {
    guard let url, let data = try? Data(contentsOf: url.appendingPathComponent(key)) else {
      return nil
    }
    return try? JSONDecoder().decode(T.self, from: data)
  }
  @discardableResult static func write<T: Encodable>(_ object: T, _ key: String) -> Bool {
    guard let url else { return false }
    do {
      var file = url.appendingPathComponent(key)
      try JSONEncoder().encode(object).write(
        to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      var flags = URLResourceValues()
      flags.isExcludedFromBackup = true
      try file.setResourceValues(flags)
      return true
    } catch { return false }
  }
}
struct Command: Codable {
  let id: String
  let action: String
  var issued = Date()
}
struct Pulse: Codable {
  let session: String
  let phase: String
  let hint: String
  var time = Date()
  var fresh: Bool { abs(time.timeIntervalSinceNow) < 3 }
}
struct Output: Codable {
  let id: String
  let text: String
}

func romanization(_ text: String) -> String {
  let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
  let converted = latin.lowercased().decomposedStringWithCanonicalMapping
    .replacingOccurrences(of: "u\u{0308}", with: "v")
  return converted.unicodeScalars.filter { (97...122).contains($0.value) }.map(String.init).joined()
}

// Wake the peer promptly when it is already active. The signal carries no
// content. Commands remain authenticated by the App Group container.
final class HandoffSignal {
  private var token: Int32 = -1
  private var registered = false
  private static func channel(_ item: String) -> String {
    (Bundle.main.object(forInfoDictionaryKey: "SayItGroup") as? String
      ?? "group.org.example.sayit.qa") + ".keyboard." + item
  }
  init(_ item: String, handler: @escaping @MainActor () -> Void) {
    registered =
      notify_register_dispatch(Self.channel(item), &token, .main) { _ in
        Task { @MainActor in handler() }
      } == NOTIFY_STATUS_OK
  }
  static func post(_ item: String) { notify_post(channel(item)) }
  deinit { if registered { notify_cancel(token) } }
}
