import CoreGraphics
import Foundation

enum Plane { case letters, numbers, symbols, digits, decimal, emoji }
struct Keys: Hashable {
  let plane: Plane
  let chinese: Bool
  let globe: Bool
  let url: Bool
  let email: Bool
  func rows() -> [[String]] {
    func chars(_ s: String) -> [String] { s.map(String.init) }
    var bottom = [plane == .letters ? "123" : "ABC"]
    if globe { bottom.append("globe") }
    bottom += [plane == .emoji ? "lang" : "emoji", "space"]
    if email { bottom += ["@", "."] } else if url { bottom += [".", "/"] }
    bottom += ["return", "mic"]
    switch plane {
    case .letters:
      return [
        chars("qwertyuiop"), chars("asdfghjkl"),
        ["shift"] + chars("zxcvbnm") + ["delete"], bottom,
      ]
    case .emoji:
      return [
        chars("😀😂🥰😍🥹😭😅😎🤔😊"), chars("👍👏🙌🙏🤝✌️👌💪🫶👋"),
        chars("❤️🔥🎉🌹🎂☕️✨✅") + ["delete"], bottom,
      ]
    case .numbers:
      return [
        chars("1234567890"), chars(chinese ? "-/:;()¥&@“" : "-/:;()$&@\""),
        ["symbols"] + chars(chinese ? "。，？！、" : ".,?!'") + ["delete"], bottom,
      ]
    case .symbols:
      return [
        chars("[]{}#%^*+="), chars(chinese ? "_\\|～《》$€…·" : "_\\|~<>€£¥•"),
        ["123"] + chars(chinese ? "…—「」”" : ".,?!'") + ["delete"], bottom,
      ]
    case .digits, .decimal:
      return [
        chars("123"), chars("456"), chars("789"),
        [plane == .decimal ? "." : "ABC", "0", "delete", "mic"],
      ]
    }
  }
  // Butt the hit rectangles together. Only their visual keycaps are inset.
  func frames(_ area: CGRect, scale: CGFloat = 1) -> [(String, CGRect)] {
    func px(_ n: CGFloat) -> CGFloat { (n * scale).rounded() / scale }
    let w = area.width
    let h = area.height / 4
    var output = [(String, CGRect)]()
    let lines = rows()
    for (line, tokens) in lines.enumerated() {
      var widths = Array(repeating: w / CGFloat(tokens.count), count: tokens.count)
      var x = area.minX
      if line == 1 && plane == .letters {
        x += w / 20
        widths = Array(repeating: w / 10, count: 9)
      }
      if line == 2 && tokens.last == "delete" && plane != .emoji {
        let outer = w * 0.15
        widths = Array(repeating: (w - outer * 2) / CGFloat(tokens.count - 2), count: tokens.count)
        widths[0] = outer
        widths[tokens.count - 1] = outer
      }
      if line == 3 && tokens.contains("space") {
        let compact = tokens.count > 6
        widths = tokens.map { key in
          switch key {
          case "mic": return max(48, w * 0.126)
          case "return": return w * (compact ? 0.18 : 0.25)
          case "space": return 0
          default: return w * (compact ? 0.105 : 0.125)
          }
        }
        widths[tokens.firstIndex(of: "space")!] = w - widths.reduce(0, +)
      }
      for (token, width) in zip(tokens, widths) {
        let y = area.minY + CGFloat(line) * h
        output.append(
          (
            token,
            CGRect(
              x: px(x), y: px(y), width: px(x + width) - px(x),
              height: px(y + h) - px(y))
          ))
        x += width
      }
    }
    return output
  }
}
