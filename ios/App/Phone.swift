import Foundation
import Network
import Security
import UIKit
import os

enum PairStore {
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.sayit.iphone",
    kSecAttrAccount as String: "paired-mac",
  ]
  static func load() -> Pairing? {
    var match = query
    match[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(match as CFDictionary, &result) == errSecSuccess,
      let bytes = result as? Data
    else { return nil }
    return Pairing(String(decoding: bytes, as: UTF8.self))
  }
  static func save(_ pair: Pairing?) throws {
    if let pair {
      var fields: [String: Any] = [
        kSecValueData as String: Data(pair.code.utf8),
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      ]
      let status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
      if status == errSecSuccess { return }
      guard status == errSecItemNotFound else { throw LibraryError.storage }
      fields.merge(query) { a, _ in a }
      guard SecItemAdd(fields as CFDictionary, nil) == errSecSuccess else {
        throw LibraryError.storage
      }
    } else {
      let status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw LibraryError.storage
      }
    }
  }
}
@MainActor final class Phone: ObservableObject {
  @Published var hint = "点一下开始听写"
  @Published var status = "仅在 iPhone 识别"
  @Published var phase = "idle"
  @Published var ready = false
  @Published var recent = [Transcript]()
  @Published var words = [String]()
  @Published var rules = Vocabulary()
  @Published var paired = false
  @Published var connected = false
  @Published var lastSync: Date?
  @Published var retryAvailable = false
  @Published var message = ""
  @Published var preferMac = UserDefaults.standard.object(forKey: "preferMac") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(preferMac, forKey: "preferMac")
      publishPair()
    }
  }
  @Published var directEnabled = false
  @Published var localNano = UserDefaults.standard.object(forKey: "localNano") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(localNano, forKey: "localNano")
      Task { await Offline.shared.unload() }
    }
  }
  private var imports: HandoffSignal?
  private func publishPair() {
    let current = preferMac ? pair : nil
    directEnabled = DirectPair.update(current) && current != nil
  }
  func resume() {
    if let db = database {
      do { if try KeyboardHistory.collect(db) { recent = try db.list() } } catch {
        message = "键盘听写记录暂未导入，已留在本机"
      }
    }
    recoverKeyboardAudio()
    sync()
  }
  private func recoverKeyboardAudio() {
    guard let item = LocalRescue.pending() else { return }
    guard phase == "idle", !retryAvailable else {
      message = "请先处理未完成的录音，再返回声笺"
      return
    }
    do {
      try item.pcm.write(to: retryURL, options: [.atomic, .completeFileProtection])
    } catch {
      message = "无法保存键盘录音，请检查剩余空间"
      return
    }
    LocalRescue.remove()
    retryAvailable = true
    phase = "working"
    hint = "正在手机转写，完成后可在键盘补输入"
    pulse()
    Task {
      do { try await finish(item.pcm, id: item.id, localOnly: true) }
      catch { failed(error) }
    }
  }
  func standby(_ url: URL) {
    if url.scheme == "shengjian-voice", url.host == "recover" {
      if let item = LocalRescue.pending(), url.path == "/" + item.id { recoverKeyboardAudio() }
      return
    }
    guard let route = Group.read("standby-link", as: StandbyRoute.self), route.accepts(url),
      let group = Group.url
    else { return }
    do {
      try FileManager.default.removeItem(at: group.appendingPathComponent("standby-link"))
    } catch { return }
    Task { await enable() }
  }
  private let recorder = Capture()
  private var database: Library?
  private let base = URL.applicationSupportDirectory
  private var retryURL: URL { base.appendingPathComponent("unfinished.pcm") }
  private var pair: Pairing?
  private var syncTask: Task<Void, Never>?
  private var syncAgain = false
  private var nextSync = Date.distantPast
  private var deadline = Date.distantPast
  private var activeID = ""
  private var nextPulse = Date.distantPast
  private var lastCommand: Date = Date()
  private var commands: HandoffSignal?
  private var observing: Timer?
  private var pendingStart = false
  private var keyboard = false
  private var network = NWPathMonitor()
  private var indexing: Task<Void, Never>?
  init() {
    pair = PairStore.load()
    paired = pair != nil
    do {
      var dir = base
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try dir.setResourceValues(values)
      let db = try Library(path: dir.appendingPathComponent("dictation.sqlite").path)
      database = db
      recent = try db.list()
      words = try db.setting("personal", fallback: [String]())
      rules = try db.setting("rules", fallback: Vocabulary())
      retryAvailable = FileManager.default.fileExists(atPath: retryURL.path)
      if paired { status = "正在寻找已配对的 Mac" }
    } catch { message = "无法打开本机记录，请检查存储空间" }
    publishPair()
    imports = HandoffSignal("history") { [weak self] in self?.resume() }
    resume()
    updateCandidates()
    network.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.sync() } }
    network.start(queue: Wire.queue)
    commands = HandoffSignal("command") { [weak self] in if self?.ready == true { self?.tick() } }
    observing = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick() }
    }
    sync()
  }
  private func updateCandidates() {
    indexing?.cancel()
    let items = words + rules.words + rules.rules.map(\.to)
    indexing = Task.detached(priority: .utility) {
      var terms = [String: [String]]()
      for word in items where word.count <= 32 && !word.isEmpty {
        if Task.isCancelled { return }
        let key = romanization(word)
        if !key.isEmpty { terms[key, default: []].append(word) }
      }
      if !Task.isCancelled { Group.write(terms, "pinyin") }
    }
  }
  func connect(_ code: String) {
    guard let candidate = Pairing(code) else {
      message = "无法识别，请扫描 SayIt 的配对码"
      return
    }
    do {
      try PairStore.save(candidate)
      try database?.save("cursor", Int64(0))
      pair = candidate
      publishPair()
      paired = true
      connected = false
      lastSync = nil
      status = "正在验证 Mac"
      sync()
    } catch { message = "未能保存配对" }
  }
  func disconnect() {
    do { try PairStore.save(nil) } catch {
      message = "未能移除配对"
      return
    }
    pair = nil
    publishPair()
    paired = false
    connected = false
    lastSync = nil
    syncTask?.cancel()
    status = "仅在 iPhone 识别"
  }
  func updateWords(_ items: [String]) {
    do {
      try database?.save("personal", items)
      words = items
      updateCandidates()
      sync()
    } catch { message = "热词保存失败" }
  }
  func sync() {
    guard let pair, let db = database else { return }
    if syncTask != nil {
      syncAgain = true
      return
    }
    syncTask = Task {
      defer {
        syncTask = nil
        nextSync = Date().addingTimeInterval(connected ? 20 : 12)
        if syncAgain {
          syncAgain = false
          sync()
        }
      }
      do {
        repeat {
          let batch = try db.request(personal: words)
          let data = try JSONEncoder().encode(batch)
          let answer = try await Wire.exchange(data, with: pair, timeout: connected ? 8 : 4)
          guard self.pair == pair, !Task.isCancelled else { return }
          let reply = try JSONDecoder().decode(SyncResponse.self, from: answer)
          try db.commit(reply, for: batch)
          if let received = reply.rules, received != rules {
            rules = received
            updateCandidates()
          }
          if !reply.items.isEmpty { recent = try db.list() }
          connected = true
          lastSync = Date()
          status = "Mac 已连接 · 自动同步"
          if !reply.more && batch.items.count < 50 { break }
          await Task.yield()
        } while self.pair == pair && !Task.isCancelled && phase != "working"
      } catch {
        if self.pair == pair {
          connected = false
          status = "Mac 暂不可用 · 本机识别，稍后自动同步"
        }
      }
    }
  }
  func more() {
    if let items = try? database?.list(offset: recent.count) { recent += items }
  }
  private func tick() {
    if pair != nil && nextSync < Date() && syncTask == nil && phase != "working" { sync() }
    guard ready else { return }
    if !recorder.running {
      interrupted()
      return
    }
    if phase == "idle" && deadline < Date() {
      close()
      return
    }
    if nextPulse < Date() { pulse() }
    guard let c = Group.read("command", as: Command.self), c.issued > lastCommand,
      abs(c.issued.timeIntervalSinceNow) < 4
    else { return }
    lastCommand = c.issued
    if c.action == "start", phase == "idle" {
      keyboard = true
      begin(c.id)
    }
    if c.action == "stop", phase == "recording", c.id == activeID { stop() }
    if c.action == "cancel", phase == "recording", c.id == activeID {
      _ = recorder.finish()
      phase = "idle"
      hint = "已取消"
      pulse()
    }
  }
  private func pulse() {
    nextPulse = Date().addingTimeInterval(1)
    if Group.write(Pulse(session: activeID, phase: ready ? phase : "off", hint: hint), "pulse") {
      HandoffSignal.post("pulse")
    }
  }
  func enable(start: Bool = false) async {
    guard !pendingStart, phase == "idle" else { return }
    pendingStart = true
    defer { pendingStart = false }
    do {
      try await recorder.prepare()
      ready = true
      keyboard = !start
      deadline = Date().addingTimeInterval(600)
      hint = "键盘已就绪，10 分钟闲置后关闭"
      pulse()
      if start { begin(UUID().uuidString) }
    } catch {
      recorder.close()
      hint = error.localizedDescription
      ready = false
      pulse()
    }
  }
  func close() {
    if phase == "recording" { stop() }
    ready = false
    recorder.close()
    if phase == "idle" { hint = "听写待命已结束" }
    pulse()
    Task { await Offline.shared.unload() }
  }
  func interrupted() {
    if ready {
      close()
      if phase == "idle" { hint = "麦克风会话已中断，请重新开启" }
    }
  }
  func tap() {
    if phase == "recording" {
      stop()
    } else if ready {
      begin(UUID().uuidString)
    } else {
      Task { await enable(start: true) }
    }
  }
  private func begin(_ id: String) {
    guard phase == "idle", recorder.running else { return }
    guard !retryAvailable else {
      hint = "有未完成的录音，请先在声笺中重试或清除"
      pulse()
      return
    }
    activeID = id
    recorder.record()
    phase = "recording"
    hint = "正在听，点一下结束"
    pulse()
  }
  private func stop() {
    guard phase == "recording" else { return }
    let data = recorder.finish()
    let rate = recorder.rate
    phase = "working"
    hint = "正在转写"
    pulse()
    if !keyboard {
      recorder.close()
      ready = false
      pulse()
    }
    let id = activeID
    Task {
      do {
        let pcm = try await Task.detached { try SampleBuffer.convert(data, rate: rate) }.value
        try pcm.write(
          to: retryURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        retryAvailable = true
        try await finish(pcm, id: id)
      } catch { failed(error) }
    }
  }
  func retry() {
    guard phase == "idle", let pcm = try? Data(contentsOf: retryURL) else { return }
    phase = "working"
    hint = "重新识别中"
    Task { do { try await finish(pcm, id: UUID().uuidString) } catch { failed(error) } }
  }
  func discard() {
    guard phase == "idle" else { return }
    do {
      try FileManager.default.removeItem(at: retryURL)
      retryAvailable = false
      hint = "已清除未完成的录音"
    } catch { message = "清除失败" }
  }
  private func failed(_ e: Error) {
    if case SpeechFailure.empty = e, retryAvailable { discardEmptyRecording() }
    phase = "idle"
    hint = e.localizedDescription
    pulse()
  }
  private func discardEmptyRecording() {
    do {
      try FileManager.default.removeItem(at: retryURL)
      retryAvailable = false
    } catch { message = "请清除空白录音后重试" }
  }
  private func finish(_ pcm: Data, id: String, localOnly: Bool = false) async throws {
    var raw = ""
    var formatted: String?
    if !localOnly, let pair, connected, preferMac, pcm.count < 22 * 1024 * 1024 {
      do {
        let req = try JSONEncoder().encode(SpeechRequest(audio: pcm))
        let result = try await Wire.exchange(
          req, with: pair, timeout: min(30, 3 + Double(pcm.count) / 64000))
        let reply = try JSONDecoder().decode(SpeechAnswer.self, from: result)
        if pair == self.pair && reply.version == 1 {
          raw = reply.text
          formatted = reply.formatted
        }
      } catch {
        connected = false
        status = "连接中断 · 已切换本机"
      }
    }
    let remote = !raw.isEmpty
    var usedNano = false
    if !remote {
      guard let path = Bundle.main.path(forResource: "SenseVoiceSmall-Q8_0", ofType: "gguf") else {
        throw SpeechFailure.unavailable
      }
      let terms = words + rules.prompt
      if localNano, let nano = Offline.nanoPath {
        let alreadyLoaded = await Offline.shared.isLoaded(nano)
        if alreadyLoaded || os_proc_available_memory() > 1_300_000_000 {
          do {
            raw = try await Offline.shared.decode(pcm, path: nano, words: terms)
            usedNano = true
          } catch is CancellationError { throw CancellationError() } catch {
            await Offline.shared.unload()
          }
        }
      }
      if !usedNano { raw = try await Offline.shared.decode(pcm, path: path, words: terms) }
    }
    var vocab = rules
    vocab.words += words
    let final = formatted ?? vocab.apply(raw)
    let entry = Transcript(raw: raw, text: final, seconds: Double(pcm.count) / 32000)
    guard let database else { throw LibraryError.storage }
    try database.save(entry)
    recent.insert(entry, at: 0)
    retryAvailable = false
    try? FileManager.default.removeItem(at: retryURL)
    Group.write(Output(id: id, text: final), "last")
    phase = "idle"
    hint = remote ? "Mac 转写完成" : (usedNano ? "本机 Fun-ASR Nano 转写完成" : "本机 SenseVoice 转写完成")
    deadline = Date().addingTimeInterval(600)
    pulse()
    sync()
  }
}
