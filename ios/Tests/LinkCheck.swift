import Foundation
import Network

@main struct LinkCheck {
  static func main() async throws {
    let server = PairedServer()
    let id = UUID().uuidString
    nonisolated func config(_ b: UInt8) -> Pairing {
      Pairing("sayit:1:" + id + ":" + Data(repeating: b, count: 32).base64EncodedString())!
    }
    let port: NWEndpoint.Port? = await withCheckedContinuation { cont in
      Wire.queue.async {
        do {
          try server.start(config(45), loopback: true, onReady: { cont.resume(returning: $0) }) {
            $0
          }
        } catch { cont.resume(returning: nil) }
      }
    }
    guard let port else { throw LinkError.unavailable }
    let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: port)
    let data = Data(repeating: 0x51, count: 320000)
    let answer = try await Wire.exchange(data, with: config(45), timeout: 5, endpoint: endpoint)
    precondition(answer == data)
    do {
      _ = try await Wire.exchange(data, with: config(46), timeout: 2, endpoint: endpoint)
      print("FAIL wrong pairing accepted")
      exit(1)
    } catch { print("PASS encrypted loopback, rejected wrong pairing") }
    Wire.queue.sync { server.stop() }
  }
}
