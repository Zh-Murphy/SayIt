import Foundation

@main struct IceCheck {
  enum Failure: Error { case check }
  static func verify(_ value: Bool) throws { if !value { throw Failure.check } }
  static func main() {
    do { try run() } catch {
      print("FAIL ice check", error)
      exit(1)
    }
  }
  static func run() throws {
    let p = Pinyin.shared
    let o = IceOptions()
    guard let root = Group.url, p.available else { throw Failure.check }
    p.prepare(o)
    let f = FileManager.default
    let data = try Data(contentsOf: root.appendingPathComponent("ice-latest"))
    try verify(IceBatch.valid(data))
    let rows = data.split(separator: 10).filter { $0.first != 35 }.count
    let phrases = try String(
      contentsOf: root.appendingPathComponent("ice-phrases"), encoding: .utf8)
    let count = phrases.split(whereSeparator: { $0.isNewline }).filter { !$0.hasPrefix("#") }.count
    try verify(
      rows > 0 && count > 0
        && !f.fileExists(atPath: root.appendingPathComponent("Library/ice-seed-v12").path))
    print("Verified merge", rows, "phrase entries", count)
    let old = try JSONDecoder().decode(IceOptions.self,from:Data(#"{"schema":"t9","traditional":false,"emoji":false,"single":false,"wide":false,"asciiPunctuation":false,"mixed":false}"#.utf8))
    try verify(old.schema=="rime_ice")
    let result = p.lookup("nihao")
    try verify(!result.isEmpty && result.allSatisfy { Pinyin.chineseOnly($0.0) })
    let c = p.lookup("nihao")
    _ = p.select(c[0])
    p.save()
    let after = try Data(contentsOf: root.appendingPathComponent("ice-latest"))
    try verify(after.split(separator: 10).filter { $0.first != 35 }.count >= rows)
    let db = try IceBatch.load(root.appendingPathComponent("user/sync"))
    try verify(db.snapshots.count == 1)
    try verify(Group.write(db, "ice-import"))
    p.prepare(o)
    try verify(!f.fileExists(atPath: root.appendingPathComponent("ice-import").path))
    print("PASS single pinyin and settings migration, filter, learning, snapshot, reimport")
    si_end()
  }
}
