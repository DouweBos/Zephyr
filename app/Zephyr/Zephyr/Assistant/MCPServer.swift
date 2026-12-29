// Assistant/MCPServer.swift
// Zephyr
//
// Zephyr's MCP server: Streamable HTTP on 127.0.0.1, a random port and a random bearer token, so only the CLI runs
// Zephyr starts (which get the token through their --mcp-config file) can reach the rider's plan.

#if os(macOS)
import Foundation
import Network
import ZephyrKit

nonisolated final class MCPServer: @unchecked Sendable {
    let token: String
    private let respond: @MainActor @Sendable (MCPHTTPRequest) async -> MCPHTTPResponse
    private let queue = DispatchQueue(label: "dev.houwert.zephyr.mcp")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: Connection] = [:]
    private var port: UInt16?

    private final class Connection: @unchecked Sendable {
        let connection: NWConnection
        var buffer = Data()
        var busy = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private final class Once: @unchecked Sendable { var done = false }

    /// `respond` answers one request; the dispatcher lives on the main actor beside the stores.
    init(token: String = MCPServer.randomToken(), respond: @escaping @MainActor @Sendable (MCPHTTPRequest) async -> MCPHTTPResponse) {
        self.token = token
        self.respond = respond
    }

    static func randomToken() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    var endpoint: URL? { queue.sync { port.flatMap { URL(string: "http://127.0.0.1:\($0)\(MCPDispatcher.path)") } } }

    /// Starts listening on the loopback interface and returns the endpoint; again returns the running one.
    @discardableResult
    func start() async throws -> URL {
        if let endpoint { return endpoint }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            listener.stateUpdateHandler = { state in
                guard !once.done else { return }
                switch state {
                case .ready:
                    once.done = true
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    once.done = true
                    continuation.resume(throwing: error)
                case .cancelled:
                    once.done = true
                    continuation.resume(throwing: CancellationError())
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        }
        queue.sync {
            self.listener = listener
            self.port = port
        }
        guard let url = URL(string: "http://127.0.0.1:\(port)\(MCPDispatcher.path)") else { throw URLError(.badURL) }
        return url
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            port = nil
            connections.values.forEach { $0.connection.cancel() }
            connections.removeAll()
        }
    }

    /// Writes the config readable by the user only: it holds the token.
    func writeConfig(to file: URL) throws {
        guard let endpoint else { throw URLError(.cannotConnectToHost) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(MCPDispatcher.configJSON(endpoint: endpoint, token: token).encoded(pretty: true).utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: Connections (on `queue`)

    private func accept(_ connection: NWConnection) {
        let wrapper = Connection(connection)
        let key = ObjectIdentifier(wrapper)
        connections[key] = wrapper
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections.removeValue(forKey: key)
            default: break
            }
        }
        connection.start(queue: queue)
        receive(on: wrapper)
    }

    private func receive(on wrapper: Connection) {
        wrapper.connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { wrapper.buffer.append(data) }
            drain(wrapper)
            if isComplete || error != nil { wrapper.connection.cancel() } else { receive(on: wrapper) }
        }
    }

    /// Answers every complete request in the buffer, in order.
    private func drain(_ wrapper: Connection) {
        guard !wrapper.busy else { return }
        switch MCPHTTPRequest.parse(wrapper.buffer) {
        case .incomplete:
            return
        case .invalid:
            wrapper.buffer.removeAll()
            send(MCPHTTPResponse(status: 400), on: wrapper)
        case .complete(let request, let consumed):
            wrapper.buffer.removeFirst(consumed)
            wrapper.busy = true
            let respond = respond
            Task {
                let response = await respond(request)
                self.queue.async {
                    self.send(response, on: wrapper)
                    wrapper.busy = false
                    self.drain(wrapper)
                }
            }
        }
    }

    private func send(_ response: MCPHTTPResponse, on wrapper: Connection) {
        wrapper.connection.send(content: response.serialized, completion: .contentProcessed { _ in })
    }
}
#endif
