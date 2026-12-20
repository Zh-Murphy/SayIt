import Foundation

@main struct SyncCheck {
  static func main() throws {
    let db = try Library(path: ":memory:")
    let first = Transcript(raw: "离线", text: "离线。", seconds: 2)
    try db.save(first)
    let request = try db.request(personal: ["Swift"])
    let later = Transcript(raw: "第二条", text: "第二条", seconds: 1)
    try db.save(later)
    func decode(_ json: String) throws -> SyncResponse {
      try JSONDecoder().decode(SyncResponse.self, from: Data(json.utf8))
    }
    let response = try decode(
      #"{"version":1,"more":false,"rules":{"prompt":[],"words":["SayIt"],"phrases":[{"from":"问候","to":"你好！"}],"rules":[{"from":"画不","to":"画布"}]},"items":[{"seq":1,"id":"mac","time":50,"seconds":1.0,"raw":"画不","text":"画布"}]}"#
    )
    try db.commit(response, for: request)
    let next = try db.request(personal: [])
    precondition(next.items == [later] && next.cursor == 1)
    let rules = try db.setting("rules", fallback: Vocabulary())
    precondition(rules.apply("问候。") == "你好！" && rules.apply("画不 sayit") == "画布 SayIt")
    precondition(Vocabulary.forInsertion("热词。", replacing: true, before: "", after: "") == "热词")
    do {
      try db.commit(
        try decode(
          #"{"version":1,"more":false,"items":[{"seq":2,"id":"mac","deleted":true},{"seq":1,"id":"other","deleted":true}]}"#
        ), for: next)
      fatalError("accepted stale page")
    } catch LibraryError.protocolMismatch {}
    let after = try db.list()
    let unsent = try db.list(pending: true)
    precondition(after.count == 3 && unsent == [later])
    print("PASS sync cursor, offline queue, late edits, rollback, rules, phrases, selection")
  }
}
