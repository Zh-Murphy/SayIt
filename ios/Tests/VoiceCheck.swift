import AVFoundation
import Foundation

@main struct VoiceCheck {
  static func main() async {
    do {try await run()} catch {print("FAIL",error);exit(1)}
  }
  static func run() async throws {
    let audio = try AVAudioFile(
      forReading: URL(fileURLWithPath: CommandLine.arguments[1]), commonFormat: .pcmFormatInt16,
      interleaved: false)
    guard audio.processingFormat.sampleRate==16000, let buffer = AVAudioPCMBuffer(
      pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)) else {throw SpeechFailure.empty}
    try audio.read(into: buffer)
    guard let data=buffer.int16ChannelData else {throw SpeechFailure.empty}
    let bytes = Data(bytes: data[0], count: Int(buffer.frameLength) * 2)
    for i in 1...2 {
      let text = try await Offline.shared.decode(
        bytes, path: CommandLine.arguments[2], words: ["语音"])
      print("pass \(i) \(text)")
    }
    await Offline.shared.unload()
  }
}
