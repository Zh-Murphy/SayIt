import Foundation

// Only held while the keyboard is visible. No context goes to the App Group.
struct CursorContext: Equatable {
  let id: UUID
  let left: String
  let right: String
  init(_ id: UUID, _ left: String, _ right: String) {
    self.id = id
    self.left = left
    self.right = right
  }
  func stride(_ steps: Int) -> Int {
    if steps > 0 { return right.isEmpty ? steps : right.prefix(steps).utf16.count }
    return left.isEmpty ? steps : -left.suffix(-steps).utf16.count
  }
  func near(_ current: CursorContext) -> Bool {
    guard id == current.id else { return false }
    // A host can expose a sliding window of context around the insertion point.
    return current.left.hasSuffix(left.suffix(12)) && current.right.hasPrefix(right.prefix(12))
  }
}
struct Span {
  let anchor: CursorContext
  private(set) var offset = 0
  init(_ anchor: CursorContext) { self.anchor = anchor }
  var text: String {
    offset < 0 ? String(anchor.left.suffix(-offset)) : String(anchor.right.prefix(offset))
  }
  var tip: CursorContext {
    let part = text
    if offset < 0 {
      return CursorContext(anchor.id, String(anchor.left.dropLast(-offset)), part + anchor.right)
    }
    return CursorContext(anchor.id, anchor.left + part, String(anchor.right.dropFirst(offset)))
  }
  func matches(_ current: CursorContext) -> Bool {
    !text.isEmpty && tip.near(current)
      && (offset < 0 ? current.right.hasPrefix(text) : current.left.hasSuffix(text))
  }
  @discardableResult mutating func move(_ delta: Int) -> Int {
    let before = tip.left.utf16.count
    offset = min(anchor.right.count, max(-anchor.left.count, offset + delta))
    return tip.left.utf16.count - before
  }
  var end: CursorContext { offset < 0 ? anchor : tip }
}
