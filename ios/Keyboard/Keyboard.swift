import SwiftUI
import UIKit

// Semantic UIKit colors resolve automatically when the system appearance changes.
private enum Palette {
  static func adaptive(_ light: Int, _ dark: Int) -> UIColor {
    UIColor { traits in
      let c = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(red: CGFloat(c >> 16) / 255, green: CGFloat((c >> 8) & 255) / 255,
                     blue: CGFloat(c & 255) / 255, alpha: 1)
    }
  }
  static let key = adaptive(0xFFFFFF, 0x454547)
  static let selection = adaptive(0xF7F8F9, 0x3D3D42)
  static let marker = adaptive(0xC9CBD0, 0x767679)
  static let action = adaptive(0x007AFF, 0x007AFF)
}

private final class SelectionOverlay: UIView {
  var anchor: (() -> Void)?
  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { anchor?() }
}
// The native button uses a scale-aware monochrome template. Cache one
// 19-point glyph per appearance. No drawing happens on key presses.
private enum Smile {
  static let light = draw(filled: false)
  static let dark = draw(filled: true)
  private static func draw(filled: Bool) -> UIImage {
    let format = UIGraphicsImageRendererFormat.preferred()
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: 19, height: 19), format: format).image { renderer in
      let ctx = renderer.cgContext
      ctx.scaleBy(x: 1.0/3, y: 1.0/3)
      UIColor.black.setFill()
      UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 57, height: 57)).fill()
      if !filled {
        ctx.setBlendMode(.clear)
        UIBezierPath(ovalIn: CGRect(x: 4.7, y: 4.7, width: 47.6, height: 47.6)).fill()
      }
      ctx.setBlendMode(filled ? .clear : .normal)
      for x in [17.0, 33.0] {
        UIBezierPath(ovalIn: CGRect(x: x, y: 18, width: 6.6, height: 8.2)).fill()
      }
      let mouth = UIBezierPath()
      mouth.move(to: CGPoint(x: 10, y: 32))
      mouth.addQuadCurve(to: CGPoint(x: 12, y: 30), controlPoint: CGPoint(x: 10, y: 29))
      mouth.addQuadCurve(to: CGPoint(x: 45, y: 30), controlPoint: CGPoint(x: 28.5, y: 34))
      mouth.addQuadCurve(to: CGPoint(x: 47, y: 32), controlPoint: CGPoint(x: 47, y: 29))
      mouth.addCurve(to: CGPoint(x: 10, y: 32), controlPoint1: CGPoint(x: 43, y: 52), controlPoint2: CGPoint(x: 14, y: 52))
      mouth.close()
      mouth.fill()
      ctx.setBlendMode(filled ? .normal : .clear)
      let teeth = UIBezierPath()
      teeth.move(to: CGPoint(x: 13, y: 34))
      teeth.addQuadCurve(to: CGPoint(x: 44, y: 34), controlPoint: CGPoint(x: 28.5, y: 37))
      teeth.addLine(to: CGPoint(x: 42, y: 39))
      teeth.addLine(to: CGPoint(x: 15, y: 39))
      teeth.close()
      teeth.fill()
    }.withRenderingMode(.alwaysTemplate)
  }
}
private final class WordKey: UIButton {
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: -6, dy: -4).contains(point)
  }
}
private final class PadKey: UIButton {
  var token = ""
  let cap = UIView()
  var sideInset: CGFloat = 0 { didSet { if oldValue != sideInset { setNeedsLayout() } } }
  private(set) var marker: UILabel?
  func languageMark(_ text: String?) {
    if let text {
      if marker == nil {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13)
        label.textAlignment = .right
        label.textColor = Palette.marker
        cap.addSubview(label)
        marker = label
        setNeedsLayout()
      }
      marker?.text = text
    }
    marker?.isHidden = text == nil
  }
  override init(frame: CGRect) {
    super.init(frame: frame)
    cap.isUserInteractionEnabled = false
    cap.layer.cornerCurve = .continuous
    cap.layer.cornerRadius = 9
    cap.layer.shadowOffset = CGSize(width: 0, height: 1)
    cap.layer.shadowOpacity = 0
    cap.layer.shadowRadius = 0.3
    insertSubview(cap, at: 0)
    titleLabel?.adjustsFontSizeToFitWidth = true
    titleLabel?.minimumScaleFactor = 0.64

  }
  required init?(coder: NSCoder) { return nil }
  override func layoutSubviews() {
    super.layoutSubviews()
    if subviews.first !== cap { sendSubviewToBack(cap) }
    let dy: CGFloat = min(5.5, max(3, (bounds.height - 43) / 2))
    let yOffset: CGFloat = bounds.height < 46 ? 0 : -0.166667
    let dx = max(0, -sideInset)
    cap.frame = CGRect(x: 3 + dx, y: dy + yOffset, width: bounds.width - 6 - abs(sideInset),
                       height: bounds.height - dy * 2)
    marker?.frame = CGRect(x: 0, y: cap.bounds.height - 20, width: cap.bounds.width - 6, height: 18)
    if sideInset != 0, let imageView { imageView.center.x = cap.center.x }
    if token == "emoji", let imageView {
      imageView.center = CGPoint(x: bounds.midX + 1.0/3, y: bounds.midY - 2.0/3)
    }
    // Always position from the key center, including after button reuse.
    if token.utf8.count == 1 && token.first?.isLetter == true {
      titleLabel?.center = CGPoint(x: bounds.midX + 1.0 / 3, y: bounds.midY - 7.0 / 3)
    } else if token == "123" {
      titleLabel?.center = CGPoint(x: bounds.midX + 1, y: bounds.midY - 1)
    }
  }
  override var isHighlighted: Bool { didSet { cap.alpha = isHighlighted ? 0.46 : 1 } }
}

final class Keyboard: UIInputViewController, UIScrollViewDelegate, UIInputViewAudioFeedback {
  var enableInputClicksWhenVisible: Bool { true }
  private var live: KeyAudio?
  private var directID: UUID?
  private var fallback: UIView?
  private var offerRestore = false
  private var notice: String? {
    didSet { if notice == nil { offerRestore = false } }
  }
  private var keys = [PadKey]()
  private let strip = UIScrollView(), status = UILabel(), restore = UIButton(type: .system)
  private let preview = UILabel(), overlay = SelectionOverlay()
  private var buttons = [UIButton]()
  private var signal: HandoffSignal?
  private var timer: Timer?, repeatDelete: Timer?, hold: Timer?
  private lazy var feedback: UIImpactFeedbackGenerator = {
    if #available(iOS 17.5, *) {
      return UIImpactFeedbackGenerator(style: .rigid, view: view)
    }
    return UIImpactFeedbackGenerator(style: .medium)
  }()
  private let io = DispatchQueue(label: "SayIt.Keyboard.Handoff", qos: .userInitiated)
  private var haptic = true, visible = false, access = false, checking = false
  private var plane = Plane.letters, chinese = true, shifted = false, caps = false
  private var lastShift = Date.distantPast, lastSpace = Date.distantPast
  private var ice = IceOptions()
  private var markedDocument: UUID?
  private var markedContext: CursorContext?
  private var replacementTarget: Int?
  private var composingLayout = false
  private var expanded = false
  private let expand = UIButton(type: .system)
  private let divider = UIView()
  private var preferredHeight: NSLayoutConstraint?
  private var search: Bool { [.search, .google, .yahoo].contains(action) || keyboardType == .webSearch }
  private var lookupWork: DispatchWorkItem?
  private var symbols = [String: UIImage]()
  private let letterFont = UIFont.systemFont(ofSize: 25)
  private let controlFont = UIFont.systemFont(ofSize: 18)
  private let wordFont = UIFont.systemFont(ofSize: 19)
  private func symbol(_ name: String) -> UIImage? {
    if let cached = symbols[name] { return cached }
    let large = name == "mic" || name == "globe" || name == "stop.circle.fill"
    let size: CGFloat = large ? 25 : name.hasPrefix("chevron") ? 14.5 : 19
    let result = UIImage(systemName: name, withConfiguration:
      UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
    symbols[name] = result
    return result
  }
  private var bar: CGFloat {
    let size = view.bounds.size
    return size.width > 550
      ? min(36, max(28, size.height - 158)) : min(49, max(30, size.height - (size.width < 360 ? 196 : 216)))
  }
  private var input = "", candidates = [(String, Int)](), generation = 0, loaded = false
  private var choosing = false, buffered = [String](), epoch = 0
  private var phase = "off", activeID = "", hint = "", pending: String?, issued = Date.distantPast
  private var stopDestination: Int?, document: UUID?
  private var dragStart = CGPoint.zero, lastPoint = CGPoint.zero
  private var trackingPad = false, span: Span?
  private var dragging: PadKey?
  private var keyboardType: UIKeyboardType = .default
  private var action: UIReturnKeyType = .default
  private var ready: Bool { phase != "off" }
  private var upper: Bool { shifted || caps }
  private var pinyin: Bool { chinese && !upper && plane == .letters }
  private var zh: Bool {
    chinese && ![UIKeyboardType.emailAddress, .URL, .asciiCapable, .twitter].contains(keyboardType)
  }
  private var doc: CursorContext {
    let proxy = textDocumentProxy
    return CursorContext(
      proxy.documentIdentifier, proxy.documentContextBeforeInput ?? "",
      proxy.documentContextAfterInput ?? "")
  }
  private func destination() -> Int {
    let proxy = textDocumentProxy
    var hash = Hasher()
    hash.combine(proxy.documentIdentifier)
    hash.combine(proxy.selectedText)
    hash.combine(proxy.documentContextBeforeInput)
    hash.combine(proxy.documentContextAfterInput)
    return hash.finalize()
  }
  override init(nibName: String?, bundle: Bundle?) {
    super.init(nibName: nibName, bundle: bundle)
    hasDictationKey = true
  }
  required init?(coder: NSCoder) {
    super.init(coder: coder)
    hasDictationKey = true
  }
  override func viewDidLoad() {
    super.viewDidLoad()
    hasDictationKey = true
    view.backgroundColor = .clear
    view.isOpaque = false
    // The extension host already draws its own rounded keyboard backdrop.
    inputView?.allowsSelfSizing = true
    let height = view.heightAnchor.constraint(equalToConstant: 263 + 2.0 / 3)
    height.priority = UILayoutPriority(999)
    height.isActive = true
    preferredHeight = height
    divider.backgroundColor = .separator
    divider.isUserInteractionEnabled = false
    divider.isHidden = true
    view.addSubview(divider)
    expand.tintColor = .label
    view.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIView, _: UITraitCollection) in
      self?.refreshSymbols()
    }
    view.addSubview(strip)
    strip.delegate = self
    strip.showsHorizontalScrollIndicator = false
    strip.delaysContentTouches = false
    strip.addSubview(status)
    status.font = .systemFont(ofSize: 15)
    status.textColor = .secondaryLabel
    restore.setImage(UIImage(systemName: "doc.on.clipboard"), for: .normal)
    restore.accessibilityLabel = "补输入上次听写"
    restore.addAction(UIAction { [weak self] _ in self?.restoreText() }, for: .touchUpInside)
    view.addSubview(restore)
    expand.addAction(
      UIAction { [weak self] _ in
        guard let self else { return }
        self.expanded.toggle()
        self.tick()
        self.layoutKeys()
        self.updateStrip()
      }, for: .touchUpInside)
    view.addSubview(expand)
    preview.backgroundColor = .secondarySystemGroupedBackground
    preview.layer.cornerRadius = 11
    preview.layer.cornerCurve = .continuous
    preview.clipsToBounds = true
    preview.isUserInteractionEnabled = false
    preview.font = .systemFont(ofSize: 31)
    preview.textAlignment = .center
    preview.isHidden = true
    view.addSubview(preview)
    overlay.isHidden = true
    overlay.isMultipleTouchEnabled = true
    overlay.anchor = { [weak self] in self?.pin() }
    view.addSubview(overlay)
    chinese = !UserDefaults.standard.bool(forKey: "English")

  }
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    hasDictationKey = true
    visible = true
    if phase != "off" { drawn = nil }
    phase = "off"
    notice = nil
    outstanding = nil
    issued = .distantPast
    wantsGlobe = needsInputModeSwitchKey
    preparedPinyin = false
    epoch += 1
    access = hasFullAccess
    document = textDocumentProxy.documentIdentifier
    refreshTraits(reset: true)

    io.async { [weak self] in
      _ = LocalRescue.pending()
      let enabled = Group.read("haptic", as: Bool.self) ?? true
      DispatchQueue.main.async { [weak self] in self?.haptic = enabled }
    }
    timer?.invalidate()
    signal = HandoffSignal("pulse") { [weak self] in self?.poll() }
    timer = nil
    updateStrip()
    poll()
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if haptic { feedback.prepare() }
  }
  override func viewWillDisappear(_ animated: Bool) {
    if markedDocument == textDocumentProxy.documentIdentifier { textDocumentProxy.unmarkText() }
    Pinyin.queue.async { Pinyin.shared.save() }
    super.viewWillDisappear(animated)
    visible = false
    warmRevision += 1
    warmingFor = nil
    live?.cancel()
    live = nil
    directID = nil
    removeFallback()
    signal = nil
    timer?.invalidate()
    timer = nil
    resetEditing()
  }
  private func resetEditing() {
    epoch += 1
    lookupWork?.cancel()
    generation += 1
    stopDestination = nil
    pending = nil
    endDelete()
    endPad(cancel: true)
    preview.isHidden = true
    buffered.removeAll()
    choosing = false
    markedDocument = nil
    markedContext = nil
    replacementTarget = nil
    activeTool = nil
    input = ""
    if composingLayout || expanded {
      composingLayout = false
      expanded = false
      layoutKeys()
    }
    candidates = []
    span = nil
    lastSpace = .distantPast
    dragging = nil
    updateStrip()
  }
  override func textDidChange(_ textInput: UITextInput?) {
    super.textDidChange(textInput)
    let newDoc = textDocumentProxy.documentIdentifier
    let changed = document != newDoc
    if changed {
      document = newDoc
      resetEditing()
    }
    if !changed { checkPosition() }
    refreshTraits(reset: changed)
  }
  private var preparedPinyin = false
  private var wantsGlobe = false
  private func preparePinyinIfNeeded() {
    guard visible, !preparedPinyin, zh, plane == .letters else { return }
    preparedPinyin = true
    let revision = epoch
    Pinyin.queue.async { [weak self] in
      let settings = IceOptions.current
      DispatchQueue.main.async { [weak self] in
        guard let self, self.visible, self.epoch == revision else { return }
        self.ice = settings
      }
      Pinyin.shared.prepare(settings)
      Pinyin.shared.refreshPersonal()
    }
  }
  private func refreshTraits(reset: Bool) {
    let proxy = textDocumentProxy
    let style: UIUserInterfaceStyle = proxy.keyboardAppearance == .dark ? .dark : .unspecified
    if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
    let kind = proxy.keyboardType ?? .default
    let label = proxy.returnKeyType ?? .default
    let changed = kind != keyboardType || label != action
    if reset || kind != keyboardType {
      keyboardType = kind
      caps = false
      shifted = false
      plane =
        [.numberPad, .phonePad, .asciiCapableNumberPad].contains(kind)
        ? .digits
        : kind == .decimalPad ? .decimal : kind == .numbersAndPunctuation ? .numbers : .letters
      chinese =
        !UserDefaults.standard.bool(forKey: "English")
        && ![UIKeyboardType.emailAddress, .URL, .asciiCapable].contains(kind)
    }
    action = label
    if changed || reset { preparePinyinIfNeeded(); layoutKeys() }
  }
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    let width = view.bounds.width
    guard width > 0 else { return }
    let target: CGFloat = width > 550 ? 194 : width < 360 ? 238 : 263 + 2.0 / 3
    if preferredHeight?.constant != target { preferredHeight?.constant = target }
  }
  private func refreshSymbols() {
    guard isViewLoaded else { return }
    guard visible else { drawn = nil; return }
    for key in keys where !key.isHidden && key.token == "emoji" { style(key) }
  }
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if lastSize != view.bounds.size || drawn?.insets != view.safeAreaInsets {
      layoutKeys()
      updateStrip()
    }
  }
  private var lastSize = CGSize.zero
  private struct LayoutState: Equatable {
    let size: CGSize
    let insets: UIEdgeInsets
    let keys: Keys
    let action: UIReturnKeyType
    let search, shifted, caps, expanded, composing: Bool
  }
  private var drawn: LayoutState?
  private var gridBounds = CGRect.zero
  private var grids = [Keys: [(String, CGRect)]]()
  private var warmRevision = 0
  private var warmingFor: Keys?
  // Cache only value data for likely next pages, never build hidden buttons.
  private func geometry(_ layout: Keys, area: CGRect) -> [(String, CGRect)] {
    if gridBounds != area {
      gridBounds = area
      grids.removeAll(keepingCapacity: true)
      warmingFor = nil
      warmRevision += 1
    }
    let scale = max(1, view.traitCollection.displayScale)
    if layout.plane == .letters && visible && warmingFor != layout {
      warmingFor = layout
      warmRevision += 1
      let rev = warmRevision
      let next = [Plane.numbers, .symbols, .emoji].map {
        Keys(plane: $0, chinese: layout.chinese, globe: layout.globe, url: layout.url, email: layout.email)
      }.filter { grids[$0] == nil }
      if !next.isEmpty {
        io.async { [weak self] in
          let values = next.map { ($0, $0.frames(area, scale: scale)) }
          DispatchQueue.main.async { [weak self] in
            guard let self, self.warmRevision == rev, self.visible else { return }
            for (page, boxes) in values { self.grids[page] = boxes }
          }
        }
      }
    }
    if let cached = grids[layout] { return cached }
    let boxes = layout.frames(area, scale: scale)
    grids[layout] = boxes
    return boxes
  }
  override func didReceiveMemoryWarning() {
    super.didReceiveMemoryWarning()
    grids.removeAll()
    symbols.removeAll()
    warmingFor = nil
    warmRevision += 1
    for key in buttons where key.isHidden { key.removeFromSuperview() }
    buttons.removeAll { $0.isHidden }
  }
  private func layoutKeys() {
    guard visible else { return }
    let size = view.bounds.size
    guard size.width > 0, size.height > 80 else { return }
    lastSize = size
    let inset = view.safeAreaInsets
    let frame = CGRect(
      x: inset.left + 3.5, y: bar, width: size.width - inset.left - inset.right - 7,
      height: size.height - bar)
    let layout = Keys(
      plane: plane, chinese: zh, globe: wantsGlobe, url: keyboardType == .URL,
      email: keyboardType == .emailAddress)
    let state = LayoutState(size: size, insets: inset, keys: layout, action: action,
                            search: search, shifted: shifted, caps: caps, expanded: expanded, composing: composingLayout)
    guard drawn != state else { return }
    let previous = drawn
    drawn = state
    // A composition change only affects the shift menu and the return and space labels.
    if let previous, previous.size == size && previous.insets == inset && previous.keys == layout
        && !expanded && !previous.expanded && previous.shifted == shifted && previous.caps == caps {
      for key in keys where !key.isHidden {
        if key.token == "shift" { configureShift(key) }
        if key.token == "space" || key.token == "return" { style(key) }
      }
      return
    }
    let geometry = geometry(layout, area: frame)
    while keys.count < geometry.count {
      let key = PadKey(frame: .zero)
      key.addTarget(self, action: #selector(down(_:event:)), for: .touchDown)
      key.addTarget(
        self, action: #selector(drag(_:event:)), for: [.touchDragInside, .touchDragOutside])
      key.addTarget(self, action: #selector(up(_:event:)), for: [.touchUpInside, .touchUpOutside])
      key.addTarget(self, action: #selector(cancel(_:)), for: .touchCancel)
      view.insertSubview(key, belowSubview: preview)
      keys.append(key)
    }
    for (i, key) in keys.enumerated() {
      key.isHidden = expanded || i >= geometry.count
      guard !key.isHidden else { continue }
      let (name, box) = geometry[i]
      if key.token != name || name == "shift" {
        if name == "emoji" || name == "lang" { key.menu = toolsMenu() }
        else if name == "shift" { configureShift(key) }
        else { key.menu = nil }
        if key.token == "globe" {
          key.removeTarget(
            self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        }
        if name == "globe" {
          key.addTarget(
            self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        }
      }
      if key.token != name { key.token = name; key.setNeedsLayout() }
      if key.frame != box { key.frame = box }
      key.sideInset = plane == .letters && (name == "shift" || name == "delete")
        ? frame.width * (name == "shift" ? 0.02 : -0.02) : 0
      style(key)
    }
    overlay.frame = view.bounds
  }
  private func configureShift(_ key: PadKey) {
    key.menu = composingLayout ? UIMenu(children: [
      UIAction(title: "分词") { [weak self] _ in self?.tap("split") }
    ]) : nil
  }
  private lazy var toolActions = makeToolActions()
  private func toolsMenu() -> UIMenu {
    UIMenu(title: "拼音工具", children: [UIDeferredMenuElement.uncached { [weak self] reply in
      reply(self?.toolActions ?? [])
    }])
  }
  private func makeToolActions() -> [UIMenuElement] {
    let actions = [
      ("日期", "rq"), ("时间", "sj"), ("星期", "xq"), ("农历", "nl"), ("公历转农历", "N"), ("数字大写", "R"),
      ("计算器", "cC"), ("拆字反查", "uU"), ("Unicode", "U"), ("符号", "v"), ("UUID", "uuid"),
    ]
    return [UIAction(title: "中英切换", image: UIImage(systemName: "character.bubble")) {
        [weak self] _ in self?.tap("lang")
      }, UIAction(title: "补输入上次听写", image: UIImage(systemName: "doc.on.clipboard")) {
        [weak self] _ in
        guard let self, self.access, self.span == nil, self.input.isEmpty else { return }
        self.restoreText()
      }] + actions.map { title, code in
        UIAction(title: title) { [weak self] _ in self?.tool(code) }
      }
  }
  private var activeTool: String?
  private func tool(_ code: String) {
    guard visible, zh, input.isEmpty, !choosing else { return }
    activeTool = code
    shifted = false
    caps = false
    plane = ["N", "R", "cC", "U"].contains(code) ? .numbers : .letters
    input = code
    lookup()
  }
  private func style(_ key: PadKey) {
    let name = key.token
    let letter = name.count == 1
    let emoji = letter && plane == .emoji
    let accent = name == "return" && (search || (action != .default && !composingLayout))
    let background = accent ? Palette.action : Palette.key
    if key.cap.backgroundColor !== background { key.cap.backgroundColor = background }
    key.languageMark(name == "space" && chinese && plane == .letters ? "拼" : nil)
    let color: UIColor = accent ? .white : .label
    if key.tintColor != color { key.tintColor = color }
    if key.titleColor(for: .normal) != color { key.setTitleColor(color, for: .normal) }
    let font = letter ? letterFont : controlFont
    if key.titleLabel?.font != font { key.titleLabel?.font = font }
    var title: String? = upper && !emoji ? name.uppercased() : name
    var icon: String?
    switch name {
    case "globe":
      icon = "globe"
      title = "切换键盘"
    case "delete":
      icon = "delete.left"
      title = "删除"
    case "shift":
      icon = caps ? "capslock.fill" : shifted ? "shift.fill" : "shift"
      title = "大写"
    case "split": title = "分词"
    case "emoji":
      icon = "smile"
      title = "表情，长按切换中英文或使用拼音工具"
    case "space": title = chinese && plane == .letters ? nil : chinese ? "空格" : "space"
    case "return":
      let labels: [UIReturnKeyType: String] = [
        .go: "前往", .send: "发送", .done: "完成", .next: "下一项", .search: "搜索", .join: "加入", .route: "路线",
        .continue: "继续", .google: "搜索", .yahoo: "搜索",
      ]
      title = composingLayout ? "确认" : labels[action] ?? (chinese ? "换行" : "return")
    case "lang": title = chinese ? "英" : "中"
    case "symbols": title = "#+="
    case "mic":
      title = phase == "recording" ? "结束听写" : "开始听写"
      icon =
        phase == "recording"
        ? "stop.circle.fill" : (phase == "working" || phase == "starting") ? "waveform" : "mic"
      key.tintColor = phase == "recording" ? .systemRed : .label
    default: break
    }
    if name == "return" && search { icon = "magnifyingglass"; title = "搜索" }
    else if name == "return" && action == .default && !composingLayout { icon = "return" }
    key.accessibilityLabel = name == "space" ? (composingLayout ? "选定" : "空格") : title
    let text = icon == nil ? title : nil
    if key.title(for: .normal) != text { key.setTitle(text, for: .normal) }
    let iconImage: UIImage? = name == "emoji"
      ? (view.traitCollection.userInterfaceStyle == .dark ? Smile.dark : Smile.light)
      : icon.flatMap { symbol($0) }
    if key.image(for: .normal) !== iconImage { key.setImage(iconImage, for: .normal) }
    key.marker?.alpha = trackingPad ? 0 : 1
    key.titleLabel?.alpha = trackingPad ? 0 : 1
    key.imageView?.alpha = trackingPad ? 0 : 1
  }

  private func tick(_ strong: Bool = false) {
    if haptic {
      #if !targetEnvironment(simulator)
      feedback.impactOccurred(intensity: strong ? 1 : 0.8)
      #endif
      feedback.prepare()
    }
  }
  private func point(_ key: PadKey, _ event: UIEvent?) -> CGPoint {
    event?.touches(for: key)?.first?.location(in: view)
      ?? CGPoint(x: key.frame.midX, y: key.frame.midY)
  }
  private func nearest(_ point: CGPoint) -> PadKey? {
    if point.y < 22 || point.y > view.bounds.height + 24 { return nil }
    return keys.filter { !$0.isHidden && $0.token != "globe" }.min {
      let a = point.distance(to: $0.frame)
      let b = point.distance(to: $1.frame)
      return a < b
    }
  }
  private func pop(_ key: PadKey?) {
    guard let key, !pinyin, key.token.count == 1, plane != .digits, plane != .decimal else {
      preview.isHidden = true
      return
    }
    let box = key.frame
    preview.frame = CGRect(
      x: min(view.bounds.width - 56, max(2, box.midX - 27)), y: max(0, box.minY - 43), width: 54,
      height: 48)
    preview.text = key.title(for: .normal)
    preview.isHidden = false
  }
  @objc private func down(_ key: PadKey, event: UIEvent?) {
    guard !trackingPad else { return }
    if key.token == "globe" { return }
    if key.token != "space" {
      hold?.invalidate()
      hold = nil
    }
    tick()
    if phase != "recording" { UIDevice.current.playInputClick() }
    if key.token == "delete" {
      startDelete()
      return
    }
    dragStart = point(key, event)
    lastPoint = dragStart
    if key.token == "space" && input.isEmpty && !choosing {
      hold?.invalidate()
      hold = Timer.scheduledTimer(withTimeInterval: 0.34, repeats: false) { [weak self] _ in
        Task { @MainActor in self?.beginPad() }
      }
    }
    dragging = key
    pop(key)
  }
  @objc private func drag(_ key: PadKey, event: UIEvent?) {
    let pos = point(key, event)
    if key.token == "space" {
      if trackingPad {
        movePad(pos)
        return
      }
      lastPoint = pos
      if abs(pos.y - dragStart.y) > 24 {
        hold?.invalidate()
        hold = nil
      }
      return
    }
    if key.token == "delete" || key.token == "globe" || trackingPad { return }
    let next = nearest(pos)
    if next !== dragging {
      dragging = next
      pop(next)
    }
  }
  @objc private func up(_ key: PadKey, event: UIEvent?) {
    preview.isHidden = true
    if key.token == "globe" { return }
    if key.token == "delete" {
      endDelete()
      return
    }
    if key.token == "space" {
      hold?.invalidate()
      hold = nil
      if trackingPad {
        endPad(cancel: false)
        return
      }
      let delta = point(key, event).x - dragStart.x
      if abs(delta) >= 42 && input.isEmpty {
        dragging = nil
        tap("lang")
        return
      }
    }
    guard !trackingPad else { return }
    let pos = point(key, event)
    let token = key.frame.contains(pos) ? key.token : nearest(pos)?.token
    dragging = nil
    guard let token, token != "globe" else { return }
    if token != key.token && ["mic", "return", "delete"].contains(token) { return }
    tap(token)
  }
  @objc private func cancel(_ key: PadKey) {
    preview.isHidden = true
    dragging = nil
    if key.token == "delete" { endDelete() }
    if key.token == "space" { endPad(cancel: true) }
  }
  private func beginPad() {
    guard visible, hold != nil, input.isEmpty, dragging?.token == "space" else { return }
    trackingPad = true
    span = nil
    lastSpace = .distantPast
    overlay.isHidden = false
    preview.isHidden = true
    for k in keys {
      k.titleLabel?.alpha = 0
      k.imageView?.alpha = 0
      k.marker?.alpha = 0
    }
    tick(true)
    updateStrip()
  }
  private func pin() {
    guard trackingPad, span == nil, (textDocumentProxy.selectedText ?? "").isEmpty else { return }
    let start = doc
    guard !start.left.isEmpty || !start.right.isEmpty else {
      status.text = "此处只能移动光标"
      return
    }
    span = Span(start)
    tick(true)
    updateStrip()
  }
  private func movePad(_ p: CGPoint) {
    let dx = Int((p.x - lastPoint.x) / 8)
    let dy = Int((p.y - lastPoint.y) / 25)
    guard dx != 0 || dy != 0 else { return }
    var step = dx
    if dy != 0 {
      let current = span?.tip ?? doc
      let col = current.left.reversed().prefix(while: { $0 != "\n" }).count
      let tail = current.right.prefix(while: { $0 != "\n" }).count
      if dy < 0, col < current.left.count {
        let prior = current.left.dropLast(col + 1).reversed().prefix(while: { $0 != "\n" }).count
        step -= col + 1 + max(0, prior - col)
      } else if dy > 0, tail < current.right.count {
        let next = current.right.dropFirst(tail + 1).prefix(while: { $0 != "\n" }).count
        step += tail + 1 + min(next, col)
      }
      lastPoint.y = p.y
    }
    lastPoint.x += CGFloat(dx) * 8
    guard step != 0 else { return }
    let units: Int
    if var s = span {
      guard s.anchor.id == textDocumentProxy.documentIdentifier else {
        endPad(cancel: true)
        return
      }
      units = s.move(step)
      span = s
      updateStrip()
    } else {
      units = doc.stride(step)
    }
    if units != 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: units) }
  }
  private func endPad(cancel: Bool) {
    hold?.invalidate()
    hold = nil
    dragging = nil
    guard trackingPad else { return }
    trackingPad = false
    overlay.isHidden = true
    for key in keys {
      key.titleLabel?.alpha = 1
      key.imageView?.alpha = 1
      key.marker?.alpha = 1
    }
    if cancel || span?.offset == 0 { span = nil }
    updateStrip()
  }
  private func restoreText() {
    if let span {
      guard span.matches(doc) else {
        self.span = nil
        updateStrip()
        return
      }
      UIPasteboard.general.string = span.text
      self.span = nil
      updateStrip()
    } else if let last = Group.read("last", as: Output.self) {
      if insert(last.text, voice: true) { notice = nil; updateStrip() }
    }
  }
  // A virtual selection never modifies the document during the gesture.
  // Recheck both sides before destructive editing and stop on host changes.
  @discardableResult private func insert(_ text: String, voice: Bool = false) -> Bool {
    let proxy = textDocumentProxy
    var value = text
    if voice {
      value = Vocabulary.forInsertion(
        text, replacing: span != nil || !(proxy.selectedText ?? "").isEmpty,
        before: proxy.documentContextBeforeInput ?? "", after: proxy.documentContextAfterInput ?? ""
      )
      if value.isEmpty { return false }
    }
    if let chosen = span {
      span = nil
      updateStrip()
      guard chosen.matches(doc), (proxy.selectedText ?? "").isEmpty else {
        status.text = "位置已变化，请重新选择"
        return false
      }
      if chosen.offset < 0 { proxy.adjustTextPosition(byCharacterOffset: chosen.text.utf16.count) }
      guard chosen.end.near(doc), doc.left.hasSuffix(chosen.text) else {
        status.text = "无法确认选区，请用系统手柄"
        return false
      }
      var remaining = chosen.text[...]
      while !remaining.isEmpty {
        let now = doc
        guard now.id == chosen.anchor.id, now.left.hasSuffix(remaining),
          now.right.hasPrefix(chosen.end.right.prefix(10)), (proxy.selectedText ?? "").isEmpty
        else {
          status.text = "此处不支持替换，请用系统手柄"
          return false
        }
        proxy.deleteBackward()
        remaining.removeLast()
        let afterDelete = doc
        let expected = chosen.end.left.dropLast(chosen.text.count - remaining.count)
        guard afterDelete.id == now.id, afterDelete.left.hasSuffix(expected.suffix(12)),
          afterDelete.right.hasPrefix(now.right.prefix(10)), afterDelete != now
        else {
          if afterDelete == now && afterDelete.id == chosen.anchor.id
            && (proxy.selectedText ?? "").isEmpty
          {
            let previous = chosen.text.dropFirst(remaining.count + 1)
            if !previous.isEmpty { proxy.insertText(String(previous)) }
          }
          status.text = "此处无法确认修改，请用系统手柄"
          return false
        }
      }
    }
    if !value.isEmpty { proxy.insertText(value) }
    return true
  }
  private func startDelete() {
    endDelete()
    let selected = span != nil || !(textDocumentProxy.selectedText ?? "").isEmpty
    tap("delete")
    guard !selected else { return }
    repeatDelete = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.repeatDelete != nil else { return }
        self.repeatDelete = Timer.scheduledTimer(withTimeInterval: 0.078, repeats: true) {
          [weak self] _ in
          Task { @MainActor in
            guard let self, self.repeatDelete != nil else { return }
            self.tap("delete")
            self.tick()
          }
        }
      }
    }
  }
  private func endDelete() {
    repeatDelete?.invalidate()
    repeatDelete = nil
  }

  override func selectionDidChange(_ textInput: UITextInput?) {
    super.selectionDidChange(textInput)
    checkPosition()
  }
  // Only mark the user's new composition, never rewrite existing prose for a highlight.
  private var marking = false
  private func checkPosition() {
    guard !marking else { return }
    if let target = replacementTarget, target != destination() {
      resetEditing()
      return
    }
    guard let anchor = markedContext else { return }
    let now = doc
    if now.id != anchor.id || !anchor.near(now) || !(textDocumentProxy.selectedText ?? "").isEmpty {
      resetEditing()
    }
  }
  private func previewInput() {
    guard span == nil else { return }
    let proxy = textDocumentProxy
    // Preserve a real host selection until commit. Some text views collapse
    // the marked range on the second keystroke when replacing an existing range.
    if markedDocument == nil && !(proxy.selectedText ?? "").isEmpty {
      replacementTarget = input.isEmpty ? nil : destination()
      return
    }
    marking = true
    defer { marking = false }
    if input.isEmpty {
      if markedDocument == proxy.documentIdentifier {
        proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        proxy.unmarkText()
      }
      markedDocument = nil
      markedContext = nil
    } else {
      markedDocument = proxy.documentIdentifier
      proxy.setMarkedText(input, selectedRange: NSRange(location: input.utf16.count, length: 0))
      let now = doc
      markedContext = now.left.hasSuffix(input) ? now : nil
    }
  }
  private func commitInput(_ text: String) {
    marking = true
    defer { marking = false }
    if let target = replacementTarget {
      replacementTarget = nil
      guard target == destination() else {
        resetEditing()
        return
      }
    }
    if let id = markedDocument {
      guard id == textDocumentProxy.documentIdentifier else {
        resetEditing()
        return
      }
      markedDocument = nil
      markedContext = nil
      textDocumentProxy.insertText(text)
      textDocumentProxy.unmarkText()
    } else {
      _ = insert(text)
    }
  }
  private func tap(_ key: String) {
    guard visible, !trackingPad else { return }
    checkPosition()
    if choosing {
      buffered.append(key)
      return
    }
    if key != "mic", notice != nil, phase == "off" || phase == "idle", pending == nil, outstanding == nil, fallback == nil {
      notice = nil
      updateStrip()
    }
    if key != "space" { lastSpace = .distantPast }
    if key != "shift" { lastShift = .distantPast }
    if let tool = activeTool {
      if ["123", "symbols", "ABC"].contains(key) {
        plane = key == "123" ? .numbers : key == "symbols" ? .symbols : key == "emoji" ? .emoji : .letters
        layoutKeys()
        return
      }
      if key.count == 1 {
        let normalized = ["。": ".", "，": ",", "（": "(", "）": ")"][key] ?? key
        if "0123456789abcdefghijklmnopqrstuvwxyz.+-*/()%^=".contains(normalized) {
          input += normalized
          lookup()
          return
        }
      }
      if key == "delete" && input == tool {
        input = ""
        lookup()
        return
      }
    }
    if !input.isEmpty && ["123", "emoji", "lang", "mic", "shift", "symbols", "，", "。"].contains(key) {
      buffered.append(key)
      choose(0)
      return
    }
    switch key {
    case "split":
      if !input.isEmpty && !input.hasSuffix("'") {
        input += "'"
        lookup()
      }
    case "mic": dictate()
    case "delete":
      if !input.isEmpty {
        input.removeLast()
        lookup()
      } else if span != nil {
        insert("")
      } else {
        textDocumentProxy.deleteBackward()
      }
    case "123", "symbols", "ABC", "lang", "emoji":
      if key == "lang" {
        chinese.toggle()
        UserDefaults.standard.set(!chinese, forKey: "English")
      }
      plane = key == "123" ? .numbers : key == "symbols" ? .symbols : key == "emoji" ? .emoji : .letters
      shifted = false
      caps = false
      preparePinyinIfNeeded()
      layoutKeys()
      updateStrip()
    case "shift":
      if caps {
        caps = false
        shifted = false
      } else if Date().timeIntervalSince(lastShift) < 0.32 {
        caps = true
        shifted = false
      } else {
        shifted.toggle()
      }
      lastShift = Date()
      layoutKeys()
    case "space":
      if !input.isEmpty {
        choose(0)
        return
      }
      if Date().timeIntervalSince(lastSpace) < 0.32, span == nil,
        let context = textDocumentProxy.documentContextBeforeInput,
        context.hasSuffix(" "), let prior = context.dropLast().last,
        prior.isNumber || prior.isLetter
      {
        textDocumentProxy.deleteBackward()
        insert(zh ? "。" : ". ")
        lastSpace = .distantPast
      } else {
        insert(" ")
        lastSpace = Date()
      }
      if plane == .numbers || plane == .symbols {
        plane = .letters
        layoutKeys()
      }
    case "return":
      if !input.isEmpty {
        let english = input
        input = ""
        commitInput(english)
        lookup()
        if search { insert("\n") }
      } else {
        insert("\n")
      }
    default:
      if pinyin && key.count == 1 && key.first?.isLetter == true {
        input += key
        lookup()
      } else {
        var literal = upper ? key.uppercased() : key
        if zh && ice.asciiPunctuation {
          literal =
            ["，": ",", "。": ".", "？": "?", "！": "!", "、": "/", "“": "\"", "”": "\""][literal]
            ?? literal
        }
        if zh && ice.wide {
          literal = literal.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? literal
        }
        insert(literal)
        if shifted {
          shifted = false
          layoutKeys()
        }
      }
    }
  }
  private func lookup() {
    if activeTool != nil && input.isEmpty {
      activeTool = nil
      plane = .letters
    }
    previewInput()
    if expanded || composingLayout != !input.isEmpty {
      expanded = false
      composingLayout = !input.isEmpty
      layoutKeys()
    }
    generation += 1
    let revision = generation
    let code = input
    lookupWork?.cancel()
    candidates.removeAll(keepingCapacity: true)
    loaded = false
    updateStrip()
    guard !code.isEmpty else { return }
    let work = DispatchWorkItem { [weak self] in
      let list = Pinyin.shared.lookup(code)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.generation == revision, self.visible else { return }
        self.candidates = list
        self.loaded = true
        self.updateStrip()
        if self.choosing {
          self.choosing = false
          self.choose(0)
        }
      }
    }
    lookupWork = work
    Pinyin.queue.async(execute: work)
  }
  private func choose(_ index: Int) {
    guard !input.isEmpty, !choosing else { return }
    if !loaded {
      choosing = true
      return
    }
    checkPosition()
    guard !input.isEmpty else { return }
    let item = candidates.indices.contains(index) ? candidates[index] : (input, input.count)
    let revision = generation
    let document = textDocumentProxy.documentIdentifier
    choosing = true
    Pinyin.queue.async { [weak self] in
      let picked = Pinyin.shared.select(item)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.visible, self.generation == revision else { return }
        self.choosing = false
        guard self.textDocumentProxy.documentIdentifier == document else {
          self.resetEditing()
          return
        }
        self.checkPosition()
        guard self.generation == revision else { return }
        self.input.removeFirst(min(picked.1, self.input.count))
        self.commitInput(picked.0)
        self.lookup()
        let actions = self.buffered
        self.buffered.removeAll()
        for token in actions { self.tap(token) }
      }
    }
  }
  private var candidateFrames = [CGRect]()
  private func updateStrip() {
    guard visible else { return }
    let width = view.bounds.width
    let copying = span?.offset != 0 && span != nil && !trackingPad
    let showFallback = fallback != nil && input.isEmpty && !trackingPad && span == nil
    fallback?.isHidden = !showFallback
    fallback?.frame = CGRect(x: max(0, width - 124), y: 0, width: 118, height: bar)
    restore.isHidden = showFallback || !input.isEmpty || trackingPad || (!copying && (!access || !offerRestore))
    expand.isHidden = input.isEmpty || candidates.isEmpty
    expand.accessibilityLabel = expanded ? "收起候选" : "展开候选"
    divider.isHidden = expand.isHidden
    divider.frame = CGRect(x: width - 46, y: 10, width: 0.67, height: max(0, bar - 14))
    expand.frame = CGRect(x: width - 45, y: 3, width: 45, height: bar)
    expand.setImage(symbol(expanded ? "chevron.up" : "chevron.down"), for: .normal)
    restore.frame = CGRect(x: width - 50, y: 0, width: 48, height: bar)
    restore.accessibilityLabel = copying ? "复制选区" : "补输入上次听写"
    strip.frame = CGRect(
      x: 0, y: 0,
      width: max(
        0, width - (showFallback ? 124 : !expand.isHidden ? 46 : restore.isHidden ? 0 : 50)),
      height: expanded ? view.bounds.height : bar)
    strip.contentOffset = .zero
    status.attributedText = nil
    if !input.isEmpty {
      status.text = nil
    } else if let notice, !trackingPad {
      status.text = notice
    } else if let span, !span.text.isEmpty {
      let part = span.text.replacingOccurrences(of: "\n", with: "↵")
      status.attributedText = NSAttributedString(
        string: part,
        attributes: [
          .foregroundColor: UIColor.label,
          .backgroundColor: UIColor.systemBlue.withAlphaComponent(0.28),
        ])
    } else if trackingPad {
      status.text = span == nil ? "移动光标 · 另一指轻点开始选择" : "已固定起点 · 滑动选择"
    } else if phase == "recording" || phase == "working" || phase == "starting" {
      status.text = hint
    } else {
      status.text = nil
    }
    status.isHidden = !input.isEmpty || (status.text ?? "").isEmpty
    let w = status.intrinsicContentSize.width
    status.frame = CGRect(x: 10, y: 0, width: w, height: bar)
    status.lineBreakMode = .byTruncatingHead
    var x: CGFloat = input.isEmpty ? status.frame.maxX + 7 : 7
    var y: CGFloat = 0
    candidateFrames.removeAll(keepingCapacity: true)
    for candidate in candidates {
      let size = max(34, min(strip.bounds.width - 14, CGFloat(candidate.0.count) * 19.25 + 8))
      if expanded && x > 7 && x + size > strip.bounds.width {
        x = 7
        y += bar
      }
      let pad: CGFloat = bar > 40 ? 8 : 2
      candidateFrames.append(CGRect(x: x, y: y + pad, width: size, height: bar - pad - 2.67))
      x += size + 12
    }
    strip.contentSize = CGSize(width: expanded ? strip.bounds.width : x + 6, height: y + bar)
    if let span, span.offset > 0, input.isEmpty {
      strip.contentOffset = CGPoint(x: max(0, x - strip.bounds.width), y: 0)
    }
    visibleWords = nil
    displayCandidates()
  }
  private var visibleWords: ClosedRange<Int>?
  func scrollViewDidScroll(_ scrollView: UIScrollView) { displayCandidates() }
  private func displayCandidates() {
    if let first = candidateFrames.firstIndex(where: { $0.intersects(strip.bounds) }),
       let last = candidateFrames.lastIndex(where: { $0.intersects(strip.bounds) }) {
      if visibleWords == first...last { return }
      visibleWords = first...last
    } else { visibleWords = nil }
    var used = 0
    for (i, frame) in candidateFrames.enumerated()
    where frame.intersects(strip.bounds) && candidates.indices.contains(i) {
      if used >= buttons.count {
        let key = WordKey(type: .system)
        key.tintColor = .label
        key.titleLabel?.font = wordFont
        key.layer.cornerRadius = 9.5
        key.layer.cornerCurve = .continuous
        key.titleLabel?.adjustsFontSizeToFitWidth = true
        key.titleLabel?.minimumScaleFactor = 0.72
        key.addTarget(self, action: #selector(pick(_:)), for: .touchUpInside)
        strip.addSubview(key)
        buttons.append(key)
      }
      let key = buttons[used]
      used += 1
      key.isHidden = false
      key.tag = i
      key.setTitleColor(.label, for: .normal)
      key.backgroundColor = i == 0 ? Palette.selection : .clear
      key.frame = frame
      if key.title(for: .normal) != candidates[i].0 { key.setTitle(candidates[i].0, for: .normal) }
    }
    for key in buttons.dropFirst(used) { key.isHidden = true }
    if !expanded && buttons.count > max(12, used) {
      for key in buttons.suffix(from: max(12, used)) { key.removeFromSuperview() }
      buttons.removeLast(buttons.count - max(12, used))
    }
  }
  @objc private func pick(_ sender: UIButton) {
    tick()
    choose(sender.tag)
  }
  private var outstanding: String?
  private func schedulePoll() {
    guard visible, access, directID == nil, ready || pending != nil || outstanding != nil else {
      timer?.invalidate()
      timer = nil
      return
    }
    let interval = pending != nil || outstanding != nil ? 0.45 : 3.1
    if let timer, timer.isValid, timer.fireDate.timeIntervalSinceNow <= interval { return }
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      Task { @MainActor in self?.poll() }
    }
  }
  private func poll() {
    guard visible, !checking, access else { return }
    checking = true
    let version = epoch
    let waitFor = pending
    io.async { [weak self] in
      let state = Group.read("pulse", as: Pulse.self)
      let output = waitFor == nil ? nil : Group.read("last", as: Output.self)
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.checking = false
        guard self.visible, self.epoch == version else { return }
        if waitFor != self.pending {
          self.poll()
          return
        }
        self.receive(state, output)
      }
    }
  }
  private func receive(_ state: Pulse?, _ output: Output?) {
    guard directID == nil else { return }
    defer { schedulePoll() }
    let next = state.flatMap { $0.fresh ? $0.phase : nil } ?? "off"
    let changed = next != phase || hint != (state?.hint ?? "")
    phase = next
    activeID = state?.session ?? ""
    hint = state?.hint ?? ""
    if outstanding != nil {
      if outstanding == activeID && phase == "recording" {
        outstanding = nil
        notice = nil
      } else if Date().timeIntervalSince(issued) > 3 {
        outstanding = nil
        showFallback("连接超时，请重启待命")
      }
    }
    if changed && next != "off" && outstanding == nil {
      notice = nil
      removeFallback()
    }
    if let pending, let output, output.id == pending {
      self.pending = nil
      if stopDestination == destination(), view.window != nil, input.isEmpty, !trackingPad {
        offerRestore = !insert(output.text, voice: true)
      } else { offerRestore = true }
      if offerRestore {
        notice = "位置已变化，可点右侧补输入"
        updateStrip()
      }
      stopDestination = nil
    }
    if pending != nil
      && ((phase == "idle" && (state?.time ?? .distantPast) > issued && activeID == pending
        && output?.id != pending)
        || (Date().timeIntervalSince(issued) > 4 && (phase == "off" || phase == "idle")))
    {
      pending = nil
      notice = hint.isEmpty ? "未收到结果，请重试" : hint
      updateStrip()
    }
    if changed {
      if let key = keys.first(where: { !$0.isHidden && $0.token == "mic" }) { style(key) }
      if input.isEmpty && !trackingPad { updateStrip() }
    }
  }
  private func removeFallback() {
    fallback?.removeFromSuperview()
    fallback = nil
  }
  private func showFallback(_ reason: String, rescue: LocalRescue? = nil) {
    removeFallback()
    notice = reason
    let route = StandbyRoute()
    if access, let url = route.link, Group.write(route, "standby-link") {
      let host = UIHostingConfiguration { StandbyButton(link: url, rescue: rescue) }
        .margins(.all, 0).makeContentView()
      host.backgroundColor = .clear
      view.addSubview(host)
      fallback = host
    } else if access {
      notice = "请打开声笺，检查键盘完全访问"
    }
    updateStrip()
  }
  private func voiceState(_ state: String, _ message: String) {
    phase = state
    hint = message
    notice = message.isEmpty ? nil : message
    if let key = keys.first(where: { !$0.isHidden && $0.token == "mic" }) { style(key) }
    updateStrip()
  }
  private func directStart(_ pair: Pairing) {
    let id = UUID()
    directID = id
    issued = Date()
    stopDestination = nil
    voiceState("starting", "正在打开麦克风…")
    let capture = KeyAudio()
    live = capture
    capture.onStart = { [weak self] in
      guard let self, self.directID == id else { return }
      self.voiceState("recording", "正在听 · 再点一次结束")
      self.tick(true)
    }
    capture.onEnd = { [weak self, weak capture] data in
      guard let self, self.directID == id else { return }
      let failure = capture?.failure ?? "录音未完成"
      self.live = nil
      guard let data else {
        self.directError(failure)
        return
      }
      if self.stopDestination == nil { self.stopDestination = self.destination() }
      self.voiceState("working", "正在由 Mac 转写…")
      Task { [weak self] in
        do {
          let entry = try await KeyboardVoice.recognize(data, pair: pair)
          let saved = KeyboardHistory.save(entry)
          Group.write(Output(id: id.uuidString, text: entry.text), "last")
          if saved { HandoffSignal.post("history") }
          guard let self, self.directID == id else { return }
          let valid =
            self.visible && self.stopDestination == self.destination() && self.view.window != nil
            && self.input.isEmpty && !self.trackingPad
          self.directID = nil
          self.stopDestination = nil
          let inserted = valid && self.insert(entry.text, voice: true)
          self.offerRestore = !inserted
          self.voiceState("off", !saved ? "记录未保存，请检查空间" : inserted ? "" : "位置已变化，可点右侧补输入")
        } catch {
          guard let self, self.directID == id else { return }
          self.directError("Mac 未返回结果", rescue: LocalRescue(pcm: data))
        }
      }
    }
    capture.begin(in: view)
  }
  private func directError(_ message: String, rescue: LocalRescue? = nil) {
    directID = nil
    stopDestination = nil
    voiceState("off", message)
    showFallback(message, rescue: rescue)
  }
  private func dictate() {
    guard Date().timeIntervalSince(issued) > 0.3 else { return }
    guard access else {
      notice = "请在设置中允许声笺键盘完全访问"
      updateStrip()
      return
    }
    if let live {
      issued = Date()
      stopDestination = destination()
      live.stop()
      return
    }
    guard directID == nil, phase != "working", pending == nil, outstanding == nil else { return }
    notice = nil
    removeFallback()
    if !ready || phase == "idle" {
      // A cached idle state can outlive the phone app. Recheck at tap time.
      let fresh = Group.read("pulse", as: Pulse.self)
      receive(fresh, nil)
      if phase == "working" { return }
    }
    if !ready {
      if let pair = DirectPair.load() {
        directStart(pair)
        return
      } else {
        issued = Date()
        if Group.read("direct-enabled", as: Bool.self) == true {
          showFallback("无法读取 Mac 配对，请解锁重试")
        } else {
          showFallback("未启用 Mac 直连，手机未待命")
        }
        return
      }
    }
    let stop = phase == "recording"
    let id = phase == "recording" ? activeID : UUID().uuidString
    issued = Date()
    if Group.write(Command(id: id, action: stop ? "stop" : "start"), "command") {
      HandoffSignal.post("command")
      outstanding = stop ? nil : id
      pending = stop ? id : nil
      stopDestination = stop ? destination() : nil
      schedulePoll()
      notice = stop ? "正在转写…" : "正在连接麦克风…"
      updateStrip()
    } else {
      showFallback("无法连接手机听写")
    }
  }
}
extension CGPoint {
  fileprivate func distance(to r: CGRect) -> CGFloat {
    let dx = max(0, r.minX - x, x - r.maxX)
    let dy = max(0, r.minY - y, y - r.maxY)
    return dx * dx + dy * dy
  }
}
