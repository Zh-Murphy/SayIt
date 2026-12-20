import Foundation

final class Pinyin {
  static let queue = DispatchQueue(label: "SayIt.Pinyin", qos: .userInitiated)
  static let shared = Pinyin()
  var personal = [String: [String]]()
  private var personalStamp: Date?
  func refreshPersonal() {
    guard let file = Group.url?.appendingPathComponent("pinyin") else { return }
    guard let stamp = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
      personalStamp = nil
      personal.removeAll()
      return
    }
    guard stamp != personalStamp, let entries = Group.read("pinyin", as: [String: [String]].self) else { return }
    personal = entries
    personalStamp = stamp
  }
  private var slots = [String: Int]()
  private var last = ""
  private var config: IceOptions?
  private var dirty = false
  private let user = URL.applicationSupportDirectory.appendingPathComponent("Pinyin")
  lazy var available: Bool = {
    guard let resources = Bundle.main.resourceURL?.appendingPathComponent("Rime") else {
      return false
    }
    do {
      try FileManager.default.createDirectory(at: user, withIntermediateDirectories: true)
      var path = user
      var props = URLResourceValues()
      props.isExcludedFromBackup = true
      try path.setResourceValues(props)
    } catch { return false }
    return si_open(resources.path, user.path, resources.path, 0) != 0
  }()
  private func resume(_ o: IceOptions) {
    config =
      si_resume(
        o.schema, o.traditional ? 1 : 0, o.emoji ? 1 : 0, o.single ? 1 : 0, o.wide ? 1 : 0,
        o.asciiPunctuation ? 1 : 0) != 0 ? o : nil
    if config == nil { _ = si_resume("rime_ice", 0, 0, 0, 0, 0) }
  }
  // Only the extension opens the live user DB. The app exchanges standard
  // snapshots, never LevelDB directories. Run all operations on Pinyin.queue.
  private func snapshot() throws -> Data {
    guard let folder = si_backup() else { throw CocoaError(.fileWriteUnknown) }
    let url = URL(fileURLWithPath: String(cString: folder)).appendingPathComponent(
      "rime_ice.userdb.txt")
    let data = try Data(contentsOf: url)
    guard IceBatch.valid(data) else { throw CocoaError(.fileReadCorruptFile) }
    return data
  }
  func save() {
    guard dirty, let o = config, let group = Group.url else { return }
    si_pause()
    defer { resume(o) }
    do {
      try snapshot().write(to: group.appendingPathComponent("ice-latest"), options: .atomic)
      dirty = false
    } catch { Group.write("本机词库仍在，快照未更新", "ice-result") }
  }
  func prepare(_ o: IceOptions) {
    guard available else { return }
    let fm = FileManager.default
    let imports = ["Library/ice-seed-v12", "ice-import"].filter { name in
      guard let group = Group.url else { return false }
      return fm.fileExists(atPath: group.appendingPathComponent(name).path)
    }
    guard config != o || !imports.isEmpty else { return }
    si_pause()
    defer { resume(o) }
    guard let group = Group.url else { return }
    for name in imports {
      do {
        guard let batch = Group.read(name, as: IceBatch.self),
          batch.snapshots.allSatisfy(IceBatch.valid)
        else { throw CocoaError(.fileReadCorruptFile) }
        let before = group.appendingPathComponent("ice-before-import")
        if !fm.fileExists(atPath: before.path) {
          try snapshot().write(to: before, options: .atomic)
        }
        var done = Set(Group.read("ice-receipts", as: [String].self) ?? [])
        for data in batch.snapshots {
          let hash = IceBatch.hash(data)
          if done.contains(hash) { continue }
          let tmp = user.appendingPathComponent(hash + ".userdb.txt")
          try data.write(to: tmp, options: .atomic)
          defer { try? fm.removeItem(at: tmp) }
          guard si_restore(tmp.path) != 0 else { throw CocoaError(.fileReadCorruptFile) }
          done.insert(hash)
          guard Group.write(Array(done), "ice-receipts") else {
            throw CocoaError(.fileWriteUnknown)
          }
        }
        if !batch.phrases.isEmpty {
          let dest = user.appendingPathComponent("custom_phrase.txt")
          let old = (try? String(contentsOf: dest, encoding: .utf8)) ?? ""
          let merged = IceBatch.mergePhrases([old] + batch.phrases)
          try merged.write(to: dest, atomically: true, encoding: .utf8)
          try merged.write(
            to: group.appendingPathComponent("ice-phrases"), atomically: true, encoding: .utf8)
        }
        let updated = try snapshot()
        try updated.write(to: group.appendingPathComponent("ice-latest"), options: .atomic)
        let rows = updated.split(separator: 10).filter { $0.first != 35 }.count
        Group.write("已合并，本机词库共 \(rows) 条", "ice-result")
        try fm.removeItem(at: group.appendingPathComponent(name))
      } catch { Group.write("合并未完成，保留原件，下次打开键盘重试", "ice-result") }
    }
  }
  static func chineseOnly(_ text: String) -> Bool {
    !text.isEmpty
      && text.unicodeScalars.allSatisfy { $0.properties.isIdeographic || $0 == "〇" || $0 == "·" }
  }
  func lookup(_ input: String) -> [(String, Int)] {
    guard !input.isEmpty else { return [] }
    slots.removeAll(keepingCapacity: true)
    last = input
    var list = [(String, Int)]()
    var used = Set<String>()
    let commands = ["rq", "rqzh", "rqen", "sj", "dt", "ts", "xq", "nl", "uuid"]
    let auxiliary =
      commands.contains(input)
      || ["U", "N", "R", "cC", "v", "V", "="].contains(where: { input.hasPrefix($0) })
    func append(_ word: String) -> Bool {
      guard !word.isEmpty, !used.contains(word),
        Self.chineseOnly(word) || config?.mixed == true
          || (config?.emoji == true
            && word.unicodeScalars.contains(where: {
              $0.properties.isEmojiPresentation || $0.value == 0xFE0F
            }))
          || (auxiliary && word != input && word.contains(where: { !$0.isASCII || !$0.isLetter }))
      else { return false }
      used.insert(word)
      list.append((word, input.count))
      return true
    }
    if config?.schema == "rime_ice" && config?.traditional != true {
      for word in personal[input] ?? [] { _ = append(word) }
    }
    guard available else { return list }
    let count = si_type(input)
    for i in 0..<count {
      guard let s = si_choice(i) else { continue }
      let word = String(cString: s)
      if append(word) { slots[word] = i }
    }
    return list
  }
  func select(_ item: (String, Int)) -> (String, Int) {
    guard let index = slots[item.0] else { return item }
    if let result = si_select(index) {
      dirty = true
      return (String(cString: result), last.count)
    }
    let code = romanization(item.0)
    if !code.isEmpty && last.hasPrefix(code) { return (item.0, code.count) }
    return item
  }
}
