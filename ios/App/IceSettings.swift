import SwiftUI
import UniformTypeIdentifiers

struct IceSettings: View {
  @State private var options = IceOptions.current
  @State private var picker = false
  @State private var working = false
  @State private var result = ""
  @State private var batch: IceBatch?
  @State private var confirm = false
  @Environment(\.scenePhase) private var scene
  nonisolated private static var directory: URL {
    URL.documentsDirectory.appendingPathComponent("Rime", isDirectory: true)
  }
  var body: some View {
    Form {
      Section("中文全拼") {
        Toggle("繁体中文", isOn: $options.traditional)
        Toggle("英文与混合词候选", isOn: $options.mixed)
        Toggle("表情候选", isOn: $options.emoji)
        Toggle("英文标点", isOn: $options.asciiPunctuation)
        Toggle("全角字符", isOn: $options.wide)
        Toggle("辅码优先单字", isOn: $options.single)
        Text("切换回声笺键盘后生效。默认只列中文候选。日期、计算和自定义指令可显示对应结果。").font(.footnote)
      }
      Section("Rime 词库与配置") {
        Button("从同步文件夹合并…") { picker = true }
        Button("更新本机快照与配置") { exportLocal() }
        Button("读取本机配置与词库") { load(Self.directory) }
        Text("文件 → 我的 iPhone → 声笺 → Rime").font(.footnote)
        Text("可选择原 rime_sync 目录。只读取拼音词库快照与 custom_phrase.txt，不回写源目录。新词在收起键盘后生成快照。").font(.footnote)
        if working { ProgressView() }
        if !result.isEmpty { Text(result).foregroundStyle(.secondary) }
      }.disabled(working)
      Section("拼音工具") {
        Text("全拼下，rq 日期、sj 时间、xq 星期、nl 农历。长按中英切换键可选计算、数字、Unicode、拆字等工具。")
      }
    }
    .navigationTitle("拼音设置")
    .onChange(of: options) { _, value in
      if !Group.write(value, "ice-options") { result = "无法写入共享目录" }
    }
    .onAppear { refresh() }
    .onChange(of: scene) { _, v in if v == .active { refresh() } }
    .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { outcome in
      if case .success(let url) = outcome { load(url) }
    }
    .confirmationDialog("合并到本机词库？", isPresented: $confirm, presenting: batch) { data in
      Button("合并并保留原词库") {
        if Group.write(data, "ice-import") {
          result = "已排队，下次使用声笺键盘时合并。"
        } else {
          result = "未能写入，请检查可用空间"
        }
        batch = nil
      }
      Button("取消", role: .cancel) { batch = nil }
    } message: { data in
      Text("\(data.snapshots.count) 份不同的快照，\(data.phrases.count) 份短语文件。只在本机合并，不会改写来源。")
    }
  }
  private func refresh() {
    let fm = FileManager.default
    if let group = Group.url,
      ["Library/ice-seed-v12", "ice-import"].contains(where: {
        fm.fileExists(atPath: group.appendingPathComponent($0).path)
      })
    {
      result =
        Group.read("ice-result", as: String.self)?.contains("未完成") == true
        ? "上次合并未完成，重新打开键盘后重试" : "待合并，请切换到声笺键盘。"
    } else {
      result = Group.read("ice-result", as: String.self) ?? "还没有导入记录"
    }
  }
  private func load(_ url: URL) {
    guard let group = Group.url,
      !FileManager.default.fileExists(atPath: group.appendingPathComponent("ice-import").path)
    else {
      result = "请先切到声笺键盘完成上次合并"
      return
    }
    working = true
    Task {
      defer { working = false }
      do {
        let (data, settings) = try await Task.detached(priority: .utility) {
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          var settings: IceOptions?
          let cfg = url.appendingPathComponent("SayIt.json")
          if url == Self.directory && FileManager.default.fileExists(atPath: cfg.path) {
            let o = try JSONDecoder().decode(IceOptions.self, from: Data(contentsOf: cfg))
            settings = o
          }
          return (try IceBatch.load(url), settings)
        }.value
        if let settings { options = settings }
        if data.snapshots.isEmpty && data.phrases.isEmpty {
          result = settings == nil ? "没有找到拼音快照或短语文件" : "已读取配置"
          return
        }
        batch = data
        confirm = true
      } catch { result = "未能读取，请先在「文件」下载完整目录，并检查词库格式。" }
    }
  }
  private func exportLocal() {
    guard let group = Group.url else {
      result = "无法访问键盘共享目录"
      return
    }
    working = true
    let current = options
    Task {
      defer { working = false }
      do {
        result = try await Task.detached(priority: .utility) {
          let fm = FileManager.default
          let base = Self.directory
          try fm.createDirectory(at: base, withIntermediateDirectories: true)
          let encoder = JSONEncoder()
          encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
          let files = [("ice-latest", "rime_ice.userdb.txt"), ("ice-phrases", "custom_phrase.txt")]
          // Keep edited copies intact by exporting each snapshot to a new folder.
          let out = base.appendingPathComponent("sync/sayit-" + UUID().uuidString)
          try fm.createDirectory(at: out, withIntermediateDirectories: true)
          let cfg = base.appendingPathComponent("SayIt.json")
          let data = try encoder.encode(current)
          if !fm.fileExists(atPath: cfg.path) {
            try data.write(to: cfg, options: .withoutOverwriting)
          }
          try data.write(to: out.appendingPathComponent("SayIt.json"), options: .atomic)
          var count = 0
          for (name, dest) in files {
            let src = group.appendingPathComponent(name)
            if fm.fileExists(atPath: src.path) {
              try fm.copyItem(at: src, to: out.appendingPathComponent(dest))
              count += 1
            }
          }
          return count > 0 ? "已在本机 Rime/sync 新建快照，旧文件保留。" : "已保存配置。请使用并收起键盘后再导出词库。"
        }.value
      } catch { result = "导出未完成，请检查本机储存空间。" }
    }
  }
}
