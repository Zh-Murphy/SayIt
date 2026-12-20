import AVFoundation
import Foundation

/// The audio thread discards samples unless the user has explicitly
/// started an utterance. Resampling runs after detaching the buffer.
final class SampleBuffer: @unchecked Sendable {
  private let lock = NSLock()
  private var samples: [Float]?
  func start() { lock.withLock { samples = [] } }
  func take() -> [Float] {
    lock.withLock {
      defer { samples = nil }
      return samples ?? []
    }
  }
  func receive(_ buffer: AVAudioPCMBuffer) {
    guard let source = buffer.floatChannelData?[0] else { return }
    lock.withLock {
      guard samples != nil else { return }
      samples?.append(
        contentsOf: UnsafeBufferPointer(start: source, count: Int(buffer.frameLength)))
    }
  }
  static func convert(_ samples: [Float], rate: Double) throws -> Data {
    guard rate > 0, !samples.isEmpty,
      let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
      let pcm = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
      let converter = AVAudioConverter(from: mono, to: pcm),
      let input = AVAudioPCMBuffer(
        pcmFormat: mono, frameCapacity: AVAudioFrameCount(samples.count)),
      let output = AVAudioPCMBuffer(
        pcmFormat: pcm,
        frameCapacity: AVAudioFrameCount(Double(samples.count) * 16000 / rate) + 2048)
    else { throw SpeechFailure.empty }
    input.frameLength = input.frameCapacity
    input.floatChannelData![0].update(from: samples, count: samples.count)
    var supplied = false
    var error: NSError?
    let result = converter.convert(to: output, error: &error) { _, status in
      if supplied {
        status.pointee = .endOfStream
        return nil
      }
      status.pointee = .haveData
      supplied = true
      return input
    }
    guard result != .error, output.frameLength > 0 else { throw SpeechFailure.inference }
    return Data(bytes: output.int16ChannelData![0], count: Int(output.frameLength) * 2)
  }
}

@MainActor
final class Capture {
  private let engine = AVAudioEngine()
  private let buffer = SampleBuffer()
  private var tapped = false
  private(set) var rate: Double = 0
  var running: Bool { engine.isRunning }
  func prepare() async throws {
    if running { return }
    guard await AVAudioApplication.requestRecordPermission() else { throw MicError.denied }
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord, mode: .default,
      options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers])
    try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    try session.setActive(true)
    let node = engine.inputNode
    let format = node.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw MicError.noRoute }
    if tapped { node.removeTap(onBus: 0) }
    rate = format.sampleRate
    node.installTap(onBus: 0, bufferSize: 2048, format: format) { [buffer] audio, _ in
      buffer.receive(audio)
    }
    tapped = true
    engine.prepare()
    try engine.start()
  }
  func record() { buffer.start() }
  func finish() -> [Float] { buffer.take() }
  func close() {
    engine.stop()
    if tapped {
      engine.inputNode.removeTap(onBus: 0)
      tapped = false
    }
    _ = buffer.take()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
}
enum MicError: LocalizedError {
  case denied, noRoute
  var errorDescription: String? { self == .denied ? "请在设置里允许声笺使用麦克风" : "麦克风当前不可用" }
}
