import Foundation
import Network

@main struct DirectCheck {
  static func main() async {
    do { try await run() } catch {print("FAIL keyboard voice integration");exit(1)}
  }
  static func run() async throws {
    let fm=FileManager.default
    guard let base=Group.url else {throw LinkError.invalid}
    try fm.createDirectory(at:base.appendingPathComponent("Library"),withIntermediateDirectories:true)
    let db=try Library(path:base.appendingPathComponent("test.sqlite").path)
    let wav=try Data(contentsOf:URL(fileURLWithPath:"../client/src-tauri/resources/test_zh.wav"))
    guard let offset=wav.range(of:Data("data".utf8))?.upperBound else {throw LinkError.invalid}
    let pcm=Data(wav.dropFirst(offset+4))
    let file=URL.applicationSupportDirectory.appendingPathComponent("local.sayit.intel.offline/iphone.pair")
    guard let pair=Pairing(try String(contentsOf:file,encoding:.utf8)) else {throw LinkError.unavailable}
    let entry=try await KeyboardVoice.exchange(pcm,pair:pair)
    guard !entry.text.isEmpty, KeyboardHistory.save(entry),try KeyboardHistory.collect(db),
      try db.list()==[entry], try !KeyboardHistory.collect(db) else {throw LinkError.invalid}
    print("PASS paired Mac voice reply, synthetic WAV, history inserted once. Phrase match:",entry.raw.contains("语音输入法测试成功"))
  }
}
