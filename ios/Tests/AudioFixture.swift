#if targetEnvironment(simulator)
import AVFoundation
// Only for the isolated simulator harness. Supply the standard nonpersonal WAV in place of the physical input node.
@MainActor final class Capture {
    var running=false
    var rate:Double = 16000
    private var audio=SampleBuffer()
    static var silent=false
    func prepare()async throws {running=true}
    func record(){
        audio.start()
        guard let url=Bundle.main.url(forResource:"test_zh",withExtension:"wav"),
              let file=try? AVAudioFile(forReading:url,commonFormat:.pcmFormatFloat32,interleaved:false),
        let buf=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length)) else {return}
        do {try file.read(into:buf)} catch {return}
        if Self.silent {buf.floatChannelData?[0].update(repeating:0,count:Int(buf.frameLength))}
        rate=file.processingFormat.sampleRate
        audio.receive(buf)
    }
    func finish()->[Float]{audio.take()}
    func close(){running=false;_=audio.take()}
}
#endif
