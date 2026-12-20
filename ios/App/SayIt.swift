import AVFoundation
import SwiftUI
import UIKit
import VisionKit

@main struct SayItApp: App {
  @StateObject var phone = Phone()
  @Environment(\.scenePhase) var scene
  var body: some Scene {
    WindowGroup {
      RootView().environmentObject(phone)
        .onOpenURL { url in phone.standby(url) }
        .onChange(of: scene) { _, phase in if phase == .active { phone.resume() } }
        .onReceive(
          NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
        ) { note in
          if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            == AVAudioSession.InterruptionType.began.rawValue
          {
            phone.interrupted()
          }
        }
        .onReceive(
          NotificationCenter.default.publisher(
            for: UIApplication.didReceiveMemoryWarningNotification)
        ) { _ in
          Task { await Offline.shared.unload() }
        }
    }
  }
}
struct RootView: View {
  @EnvironmentObject private var phone: Phone
  var body: some View {
    TabView {
      NavigationStack { RecordView() }.tabItem { Label("听写", systemImage: "waveform") }
      NavigationStack {
        List {
          if phone.recent.isEmpty { ContentUnavailableView("还没有记录", systemImage: "text.alignleft") }
          ForEach(phone.recent) { entry in
            VStack(alignment: .leading, spacing: 6) {
              Text(
                Date(timeIntervalSince1970: Double(entry.time) / 1000),
                format: .dateTime.month().day().hour().minute()
              )
              .font(.caption).foregroundStyle(.secondary)
              Text(entry.text.isEmpty ? entry.raw : entry.text).textSelection(.enabled)
            }.contextMenu {
              Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text }
            }
          }
          if phone.recent.count >= 50 { Button("加载更早记录") { phone.more() } }
        }.navigationTitle("历史记录")
      }.tabItem { Label("记录", systemImage: "clock") }
      NavigationStack { VocabularyView() }.tabItem {
        Label("词库", systemImage: "character.book.closed")
      }
      NavigationStack { LinkView() }.tabItem {
        Label("联动", systemImage: "laptopcomputer.and.iphone")
      }
    }.alert(
      "声笺",
      isPresented: Binding(get: { !phone.message.isEmpty }, set: { _ in phone.message = "" })
    ) {
      Button("好", role: .cancel) {}
    } message: {
      Text(phone.message)
    }
  }
}
struct RecordView: View {
  @State private var haptic = Group.read("haptic", as: Bool.self) ?? true
  @EnvironmentObject var phone: Phone
  var body: some View {
    ScrollView {
      VStack(spacing: 20) {
        Label(phone.status, systemImage: phone.connected ? "laptopcomputer" : "iphone")
          .font(.subheadline).foregroundStyle(.secondary)
        Button {
          phone.tap()
        } label: {
          ZStack {
            Circle().fill((phone.phase == "recording" ? Color.red : Color.accentColor).gradient)
            if phone.phase == "working" {
              ProgressView().tint(.white)
            } else {
              Image(systemName: phone.phase == "recording" ? "stop.fill" : "waveform").font(
                .system(size: 38, weight: .semibold)
              ).foregroundStyle(.white)
            }
          }.frame(width: 104, height: 104)
        }.disabled(phone.phase == "working" || phone.retryAvailable)
          .accessibilityLabel(phone.phase == "recording" ? "结束听写" : "开始听写")
        Text(phone.hint).font(.headline).multilineTextAlignment(.center)
        if phone.retryAvailable && phone.phase == "idle" {
          HStack {
            Button("重试") { phone.retry() }
            Button("清除临时录音", role: .destructive) { phone.discard() }
          }.buttonStyle(.bordered)
        }
        if let latest = phone.recent.first {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text("最近一条").font(.subheadline).foregroundStyle(.secondary)
              Spacer()
              Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = latest.text }
            }
            Text(latest.text).textSelection(.enabled).frame(
              maxWidth: .infinity, alignment: .leading)
          }.padding().background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18))
        }
        VStack(alignment: .leading, spacing: 12) {
          Label("跨应用听写", systemImage: "keyboard").font(.headline)
          Text("在系统设置的「通用 → 键盘 → 键盘」添加声笺并允许完全访问，用于和主程序交换听写结果。")
          Text(phone.directEnabled ? "已启用键盘直连。Mac 在线时，可在键盘上点一下说话，再点一下结束。" : "离线使用时，先开启键盘听写，再返回输入框。")
          Text("手机待命时麦克风灯会亮，未点录音的声音直接丢弃，闲置 10 分钟后关闭。")
          if Offline.nanoPath != nil {
            Toggle("手机优先用 Fun-ASR Nano", isOn: $phone.localNano)
            Text("与 Mac 使用同一份模型。可用内存不足时使用 SenseVoice Small。").foregroundStyle(.secondary)
          }
          Toggle("键盘触感反馈", isOn: $haptic).onChange(of: haptic) { _, value in
            Group.write(value, "haptic")
          }
          Button(phone.ready ? "结束麦克风会话" : "开启键盘听写") {
            if phone.ready { phone.close() } else { Task { await phone.enable() } }
          }.buttonStyle(.borderedProminent).disabled(phone.phase != "idle")
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding()
          .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18))
      }.padding()
    }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle("声笺")
  }
}
struct VocabularyView: View {
  @EnvironmentObject var phone: Phone
  @State private var input = ""
  var body: some View {
    List {
      Section { NavigationLink("拼音设置与词库同步") { IceSettings() } }
      Section("我的热词") {
        HStack {
          TextField("人名、品牌或专用词", text: $input).onSubmit(add)
          Button("添加", action: add).disabled(!valid)
        }
        ForEach(phone.words, id: \.self) { Text($0) }.onDelete { indices in
          var words = phone.words
          words.remove(atOffsets: indices)
          phone.updateWords(words)
        }
      }
      Section("来自 Mac") {
        NavigationLink("热词（\(phone.rules.words.count)）") {
          List(phone.rules.words, id: \.self) { Text($0) }.navigationTitle("热词")
        }
        NavigationLink("文本替换（\(phone.rules.rules.count)）") { rows(phone.rules.rules) }
        NavigationLink("快捷短语（\(phone.rules.phrases.count)）") { rows(phone.rules.phrases) }
      }
    }.navigationTitle("词库")
  }
  private var term: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var valid: Bool { !term.isEmpty && term.utf8.count <= 256 && !phone.words.contains(term) }
  private func add() {
    guard valid else { return }
    phone.updateWords([term] + phone.words)
    input = ""
  }
  private func rows(_ values: [Correction]) -> some View {
    List(values.indices, id: \.self) { i in
      VStack(alignment: .leading) {
        Text(values[i].from).foregroundStyle(.secondary)
        Text(values[i].to)
      }
    }
  }
}
struct LinkView: View {
  @EnvironmentObject var phone: Phone
  @State private var scanning = false
  @State private var confirm = false
  var body: some View {
    Form {
      Section("我的 Mac") {
        Label(
          phone.status, systemImage: phone.connected ? "checkmark.circle.fill" : "laptopcomputer")
        if let synced = phone.lastSync { LabeledContent("上次同步") { Text(synced, style: .time) } }
        if phone.paired {
          Toggle("连接时优先用 Mac 识别", isOn: $phone.preferMac)
          Button("立即同步") { phone.sync() }
          Button("解除配对", role: .destructive) { confirm = true }
        } else {
          Text("在电脑的 SayIt 中打开「设置 → iPhone 联动」，开启配对。两台设备需要连接同一局域网。")
          Button("扫描 Mac 配对码", systemImage: "qrcode.viewfinder") {
            Task {
              guard DataScannerViewController.isSupported,
                await AVCaptureDevice.requestAccess(for: .video),
                DataScannerViewController.isAvailable
              else {
                phone.message = "请检查相机权限和可用性"
                return
              }
              scanning = true
            }
          }
        }
      }
      Section("数据范围") {
        Text("配对后自动同步两端已有和新增的听写文字，以及热词、文本替换与快捷短语。不会同步历史录音或通讯录。")
        Text("使用 Mac 识别时，本次语音通过加密连接发往已配对的电脑。离线时由手机处理，重新连接后自动补同步。关闭优先使用 Mac 仍可同步文字。")
      }.font(.subheadline)
    }.navigationTitle("Mac 联动").sheet(isPresented: $scanning) {
      Scanner { code in
        scanning = false
        if let code { phone.connect(code) } else { phone.message = "扫码启动失败，请检查相机使用情况后重试" }
      }.ignoresSafeArea()
    }.confirmationDialog("断开后保留已同步的本机数据", isPresented: $confirm) {
      Button("解除配对", role: .destructive) { phone.disconnect() }
    }
  }
}
struct Scanner: UIViewControllerRepresentable {
  let found: (String?) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(found) }
  func makeUIViewController(context: Context) -> DataScannerViewController {
    let vc = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
    vc.delegate = context.coordinator
    let delegate = context.coordinator
    DispatchQueue.main.async { [weak vc] in
      guard let vc, delegate.found != nil else { return }
      do { try vc.startScanning() } catch {
        delegate.found?(nil)
        delegate.found = nil
      }
    }
    return vc
  }
  func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}
  static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
    coordinator.found = nil
    vc.stopScanning()
  }
  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    var found: ((String?) -> Void)?
    init(_ found: @escaping (String?) -> Void) { self.found = found }
    func dataScanner(
      _ scanner: DataScannerViewController, didAdd added: [RecognizedItem],
      allItems: [RecognizedItem]
    ) {
      for case .barcode(let code) in added {
        if let string = code.payloadStringValue, Pairing(string) != nil {
          found?(string)
          found = nil
          scanner.stopScanning()
          return
        }
      }
    }
  }
}
