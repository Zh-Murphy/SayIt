import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics

private let bridge = PairedServer()
typealias Receive = @convention(c) (UnsafePointer<UInt8>, Int) -> UnsafeMutablePointer<CChar>?
typealias Release = @convention(c) (UnsafeMutablePointer<CChar>) -> Void

@_cdecl("sayit_listen")
func listen(_ code: UnsafePointer<CChar>?, _ receive: @escaping Receive, _ release: @escaping Release) -> Bool {
    Wire.queue.sync {
        bridge.stop()
        guard let code else { return true }
        guard let pair = Pairing(String(cString: code)) else { return false }
        do {
            try bridge.start(pair) { data in
                data.withUnsafeBytes { buffer in
                    guard let p = buffer.bindMemory(to: UInt8.self).baseAddress,
                          let result = receive(p, data.count) else { return nil }
                    defer { release(result) }
                    return Data(bytes: result, count: strlen(result))
                }
            }
            return true
        } catch { return false }
    }
}
@_cdecl("sayit_link_ready")
func ready() -> Bool { Wire.queue.sync { bridge.ready } }
@_cdecl("sayit_pair_image")
func qr(_ code: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(bytes:code,count:strlen(code))
    filter.correctionLevel = "M"
    guard let image = filter.outputImage?.transformed(by:CGAffineTransform(scaleX:7,y:7)),
          let png = CIContext().pngRepresentation(of: image, format:.RGBA8, colorSpace:CGColorSpaceCreateDeviceRGB()) else { return nil }
    return strdup(png.base64EncodedString())
}
@_cdecl("sayit_free_image")
func freeImage(_ s: UnsafeMutablePointer<CChar>) { free(s) }
