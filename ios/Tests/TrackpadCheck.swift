import Foundation

@main struct TrackpadCheck {
  static func main() {
    let id = UUID()
    let origin = CursorContext(id, "前面🙂", "一二三四五六")
    var s = Span(origin)
    precondition(s.move(5) == 5 && s.text == "一二三四五")
    precondition(
      s.move(-2) == -2 && s.text == "一二三" && s.matches(CursorContext(id, "前面🙂一二三", "四五六")))
    precondition(!s.matches(CursorContext(id, "前面🙂一二三四", "五六")))
    precondition(!s.matches(CursorContext(UUID(), "前面🙂一二三", "四五六")))
    precondition(s.move(-3) == -3 && s.text.isEmpty && s.tip == origin)
    precondition(
      s.move(-2) == -3 && s.text == "面🙂" && s.matches(CursorContext(id, "前", "面🙂一二三四五六")))
    precondition(s.move(1) == 1 && s.text == "🙂")
    precondition(s.move(3) == 4 && s.text == "一二")
    _ = s.move(80)
    precondition(s.text == "一二三四五六")
    _ = s.move(-80)
    precondition(s.text == "前面🙂")
    var c = Span(CursorContext(id, "👩🏽‍💻", "🇨🇳a"))
    precondition(c.move(1) == "🇨🇳".utf16.count && c.text == "🇨🇳")
    _ = c.move(-2)
    precondition(c.text == "👩🏽‍💻")
    print("PASS reversible anchored selection, cross anchor, stale target, CJK & emoji")
  }
}
