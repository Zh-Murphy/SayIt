import Foundation

enum SpeechFailure: LocalizedError {
  case unavailable, inference, empty
  var errorDescription: String? {
    switch self {
    case .unavailable: return "无法载入语音模型"
    case .inference: return "识别失败，录音已保留，可以重试"
    case .empty: return "没有听清，请再说一次"
    }
  }
}

/// Serializes model access. Only the containing app owns the local model.
actor Offline {
  static let shared = Offline()
  static var nanoPath: String? {
    Bundle.main.path(forResource: "Fun-ASR-Nano-2512-Q8_0", ofType: "gguf")
  }
  static func prompt(_ words: [String]) -> String {
    var selected = [String]()
    var bytes = 0
    for w in words {
      let term = w.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !term.isEmpty, term.count <= 32, !selected.contains(term),
        bytes + term.utf8.count <= 240,
        term.allSatisfy({ $0.isNumber || $0.isLetter || " -_+#.".contains($0) })
      else { continue }
      selected.append(term)
      bytes += term.utf8.count
      if selected.count == 24 { break }
    }
    return selected.joined(separator: ", ")
  }
  private var session: OpaquePointer?
  private var current = ""
  func isLoaded(_ path: String) -> Bool { current == path && session != nil }
  func unload() {
    if let session { transcribe_session_free(session) }
    session = nil
    current = ""
  }
  private func load(_ path: String) throws {
    if current == path && session != nil { return }
    unload()
    guard transcribe_init_backends_default() == TRANSCRIBE_OK else {
      throw SpeechFailure.unavailable
    }
    var params = transcribe_model_load_params()
    transcribe_model_load_params_init(&params)
    params.backend = TRANSCRIBE_BACKEND_CPU
    var config = transcribe_session_params()
    transcribe_session_params_init(&config)
    config.n_threads = 3
    guard transcribe_open(path, &params, &config, &session) == TRANSCRIBE_OK else {
      throw SpeechFailure.unavailable
    }
    current = path
  }
  func decode(_ pcm: Data, path: String, words: [String]) throws -> String {
    guard pcm.count >= 1600, pcm.count % 2 == 0 else { throw SpeechFailure.empty }
    try load(path)
    let samples = pcm.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
    guard samples.contains(where: { abs($0) > 0.001 }) else { throw SpeechFailure.empty }
    var options = transcribe_run_params()
    transcribe_run_params_init(&options)
    let prompt = path.contains("Fun-ASR-Nano") ? Self.prompt(words) : ""
    sayit_funasr_terms(prompt)
    defer { sayit_funasr_terms(nil) }
    var start = 0
    var output = ""
    while start < samples.count {
      try Task.checkCancellation()
      var end = min(start + 29 * 16000, samples.count)
      // Prefer a quiet 50 ms window near the chunk boundary.
      if end < samples.count {
        var best = Float.infinity
        for i in stride(from: end - 64000, to: end, by: 800) {
          let power = samples[i..<(i + 800)].reduce(Float(0)) { $0 + $1 * $1 }
          if power < best {
            best = power
            end = i + 400
          }
        }
      }
      let status = samples.withUnsafeBufferPointer { buffer in
        transcribe_run(
          session, buffer.baseAddress?.advanced(by: start), Int32(end - start), &options)
      }
      guard status == TRANSCRIBE_OK, let text = transcribe_full_text(session) else {
        throw SpeechFailure.inference
      }
      output += String(cString: text)
      start = end
    }
    let cleaned = output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { throw SpeechFailure.empty }
    return cleaned
  }
}
