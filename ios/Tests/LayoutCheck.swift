import CoreGraphics
import Foundation

@main struct LayoutCheck {
  static func check(_ value:Bool) {
    if !value { print("FAIL geometry"); exit(1) }
  }
  static func main() {
    var total = 0
    for w in [320, 375, 390, 428, 844] {
      for height in [188,207,216,235] {
      for p: Plane in [.letters, .numbers, .symbols, .digits, .decimal, .emoji] {
        for lang in [true, false] {
          for globe in [true, false] {
            for mode in 0...2 {
              let k = Keys(plane: p, chinese: lang, globe: globe, url: mode == 1, email: mode == 2)
              let area = CGRect(x: 0, y: 42, width: w, height: height)
              let keys = k.frames(area)
              check(keys.filter { $0.0 == "mic" }.count == 1)
              guard let mic = keys.last else { exit(1) }
              check(
                mic.0 == "mic" && mic.1.maxX == area.maxX && mic.1.maxY == area.maxY
                  && mic.1.width >= 48)
              for (idx, key) in keys.enumerated() {
                check(area.contains(key.1) && key.1.width >= 30)
                for prev in keys.prefix(idx) { check(prev.1.intersection(key.1).isEmpty) }
              }
              if p == .letters {
                check(
                  keys.contains { $0.0 == "return" } && keys.filter { $0.0.count == 1 }.count >= 26)
              }
              total += 1
            }
          }
        }
      }
    }
    }
    print("PASS", total, "layouts, no hit overlap, mic lower right, return retained")
  }
}
