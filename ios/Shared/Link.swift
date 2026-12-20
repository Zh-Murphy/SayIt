import Foundation
import Network
import Security

struct Pairing: Equatable {
    static let type = "_sayitvoice._tcp"
    let id: String
    let secret: Data
    var code: String { "sayit:1:" + id + ":" + secret.base64EncodedString() }
    init?(_ code: String) {
        let fields = code.components(separatedBy: ":")
        guard fields.count == 4, fields[0] == "sayit", fields[1] == "1",
              UUID(uuidString: fields[2]) != nil,
              let bytes = Data(base64Encoded: fields[3]), bytes.count == 32 else { return nil }
        id = fields[2]; secret = bytes
    }
    func parameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let opts = tls.securityProtocolOptions
        sec_protocol_options_set_tls_resumption_enabled(opts, false)
        sec_protocol_options_set_tls_tickets_enabled(opts, false)
        sec_protocol_options_set_min_tls_protocol_version(opts, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(opts, .TLSv12)
        let key = secret.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(id.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(opts, key as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(opts, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let params = NWParameters(tls: tls)
        params.prohibitedInterfaceTypes = [.cellular]
        return params
    }
    var endpoint: NWEndpoint {
        .service(name: id, type: Self.type, domain: "local.", interface: nil)
    }
}

enum LinkError: Error { case unavailable, invalid, timeout }
/// One length-prefixed JSON request per authenticated connection.
enum Wire {
    static let limit = 32 * 1024 * 1024
    static let queue = DispatchQueue(label: "SayIt.LocalLink")
    static func send(_ data: Data, on connection: NWConnection, then: @escaping (Bool) -> Void) {
        guard data.count > 0, data.count <= limit else { then(false); return }
        var size = UInt32(data.count).bigEndian
        let message = withUnsafeBytes(of: &size) { Data($0) } + data
        connection.send(content: message, completion: .contentProcessed { then($0 == nil) })
    }
    static func read(_ connection: NWConnection, then: @escaping (Data?) -> Void) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { header, _, _, error in
            guard error == nil, let header, header.count == 4 else { then(nil); return }
            let count = header.reduce(0) { ($0 << 8) | Int($1) }
            guard (1...limit).contains(count) else { then(nil); return }
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                then(error == nil && data?.count == count ? data : nil)
            }
        }
    }
    static func exchange(_ data: Data, with pair: Pairing, timeout: Double, endpoint: NWEndpoint? = nil) async throws -> Data {
        let connection = NWConnection(to: endpoint ?? pair.endpoint, using: pair.parameters())
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    let request = Exchange(connection, continuation)
                    request.start(data, timeout: timeout)
                }
            }
        }, onCancel: { connection.cancel() })
    }
    private final class Exchange {
        let connection: NWConnection
        var waiting: CheckedContinuation<Data, Error>?
        init(_ connection: NWConnection, _ continuation: CheckedContinuation<Data, Error>) {
            self.connection = connection; waiting = continuation
        }
        func finish(_ value: Data?) {
            guard let waiting else { return }
            self.waiting = nil
            connection.stateUpdateHandler = nil
            connection.cancel()
            if let value { waiting.resume(returning: value) }
            else { waiting.resume(throwing: LinkError.unavailable) }
        }
        func start(_ data: Data, timeout: Double) {
            connection.stateUpdateHandler = { [self] state in
                switch state {
                case .ready:
                    Wire.send(data, on: connection) { [self] ok in
                        if ok { Wire.read(connection, then: finish) } else { finish(nil) }
                    }
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: Wire.queue)
            Wire.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(nil) }
        }
    }
}

final class PairedServer: @unchecked Sendable {
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private let jobs = DispatchQueue(label: "SayIt.LinkRequests")
    var ready = false
    func stop() {
        listener?.cancel()
        listener = nil
        ready = false
        for client in clients.values { client.cancel() }
        clients.removeAll()
    }
    func start(_ pair: Pairing, loopback: Bool = false, onReady: ((NWEndpoint.Port) -> Void)? = nil,
               handler: @escaping (Data) -> Data?) throws {
        stop()
        let params = pair.parameters()
        if loopback { params.requiredInterfaceType = .loopback }
        let server = try NWListener(using: params)
        listener = server
        if !loopback { server.service = NWListener.Service(name: pair.id, type: Pairing.type) }
        server.stateUpdateHandler = { [weak self, weak server] state in
            guard let self, let server, self.listener === server else { return }
            if case .ready = state, let port = server.port {
                self.ready = true
                onReady?(port)
            } else { self.ready = false }
        }
        server.newConnectionHandler = { [weak self, weak server] client in
            guard let self, let server, self.listener === server, self.clients.count < 5 else {
                client.cancel(); return
            }
            let key = ObjectIdentifier(client)
            self.clients[key] = client
            let done = { [weak client, weak self] in
                guard let client else { return }
                client.cancel()
                self?.clients[key] = nil
            }
            Wire.queue.asyncAfter(deadline: .now() + 60, execute: done)
            client.start(queue: Wire.queue)
            Wire.read(client) { data in
                guard let data, self.clients[key] != nil else { done(); return }
                self.jobs.async {
                    guard Wire.queue.sync(execute: { self.clients[key] === client }) else { return }
                    let response = handler(data)
                    Wire.queue.async {
                        guard let response, self.clients[key] != nil else { done(); return }
                        Wire.send(response, on: client) { _ in done() }
                    }
                }
            }
        }
        server.start(queue: Wire.queue)
    }
}
