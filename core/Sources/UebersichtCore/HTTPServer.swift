import Foundation
import Network

public struct HTTPRequest {
    public let method: String
    public let path: String
    public let headers: [String: String]
    public fileprivate(set) var body: Data

    var isWebSocketUpgrade: Bool { headers["upgrade"]?.lowercased() == "websocket" }

    var protocols: [String] {
        (headers["sec-websocket-protocol"] ?? "").split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    func isAuthorized(port: UInt16, token: String?) -> Bool {
        let suffix = port == 80 ? "" : ":\(port)"
        let loopback = "http://127.0.0.1\(suffix)"
        if method == "GET" {
            guard isWebSocketUpgrade else { return true }
            if let origin = headers["origin"] {
                guard origin == loopback || origin == "http://localhost\(suffix)" else { return false }
            }
            // Browser WebSockets can offer subprotocols but cannot set custom headers.
            guard let token else { return true }
            return headers["origin"] != nil && protocols.contains("ub-token.\(token)")
        }
        return headers["origin"] == loopback && (token == nil || headers["x-ubersicht-token"] == token)
    }
}

public struct HTTPResponse {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int = 200, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public static func text(_ string: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data(string.utf8))
    }

    public static func json(_ string: String) -> HTTPResponse {
        HTTPResponse(headers: ["Content-Type": "application/json; charset=utf-8"], body: Data(string.utf8))
    }
}

/// Minimal HTTP/1.1 server on the loopback interface.
///
/// Requests are read until the headers are complete and then until Content-Length
/// is satisfied; a body split across TCP segments is common for widget commands
/// and dropping the remainder would truncate them silently.
public final class HTTPServer {
    public typealias Handler = (HTTPRequest) -> HTTPResponse

    private var listener: NWListener?
    private let handler: Handler
    private let token: String?
    /// The port actually bound, once `onReady` has fired.
    public private(set) var port: UInt16
    /// Takes ownership of the connection after a successful handshake.
    public var onUpgraded: ((NWConnection) -> Void)?
    // Concurrent: a widget command can block its handler for seconds, and on a
    // serial queue that would stall every other request and the listener.
    private let queue = DispatchQueue(label: "ub.http", qos: .userInitiated, attributes: .concurrent)

    public init(port: UInt16, token: String? = nil, handler: @escaping Handler) {
        self.port = port
        self.token = token
        self.handler = handler
    }

    /// Binding is asynchronous, so callers learn the outcome here rather than
    /// from `start()` returning.
    public var onReady: (() -> Void)?
    public var onFailure: ((Error) -> Void)?

    /// Binds the first free port at or after the one given, up to `attempts`
    /// away. The endpoint is deliberately not reused: a port another Rücksicht
    /// is serving must fail, or two servers would answer the same requests.
    public func start(attempts: Int = 20) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .init(rawValue: port)!)
        guard let listener = try? NWListener(using: parameters) else {
            onFailure?(NWError.posix(.EINVAL))
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener else { return }
            switch state {
            case .ready:
                self.port = listener.port?.rawValue ?? self.port
                self.onReady?()
            case .failed(.posix(.EADDRINUSE)) where attempts > 1 && self.port < UInt16.max:
                listener.cancel()
                self.port += 1
                self.start(attempts: attempts - 1)
            case .failed(let error): self.onFailure?(error)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receiveHead(on: connection, buffer: Data())
        }
        listener.start(queue: queue)
    }

    private static let headerLimit = 64 * 1024
    private static let bodyLimit = 8 * 1024 * 1024
    private static let headerEnd = Data("\r\n\r\n".utf8)

    private func receiveHead(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.headerLimit - buffer.count) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            guard error == nil, let data, !data.isEmpty else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            accumulated.append(data)
            guard let end = accumulated.range(of: Self.headerEnd) else {
                if isComplete || accumulated.count >= Self.headerLimit {
                    self.reply(HTTPResponse(status: 400), on: connection)
                } else {
                    self.receiveHead(on: connection, buffer: accumulated)
                }
                return
            }

            guard let (head, length) = Self.parseHead(accumulated[..<end.lowerBound]) else {
                self.reply(HTTPResponse(status: 400), on: connection)
                return
            }
            guard head.isAuthorized(port: self.port, token: self.token) else {
                self.reply(HTTPResponse(status: 403), on: connection)
                return
            }
            guard length <= Self.bodyLimit else {
                self.reply(HTTPResponse(status: 413), on: connection)
                return
            }
            var request = head
            request.body = Data(accumulated[end.upperBound...].prefix(length))
            let missing = length - request.body.count
            if missing == 0 {
                self.handle(request, on: connection)
            } else if isComplete {
                self.reply(HTTPResponse(status: 400), on: connection)
            } else {
                connection.receive(minimumIncompleteLength: missing, maximumLength: missing) { [request] tail, _, _, error in
                    guard error == nil, let tail, tail.count == missing else {
                        connection.cancel()
                        return
                    }
                    var request = request
                    request.body.append(tail)
                    self.handle(request, on: connection)
                }
            }
        }
    }

    private func handle(_ request: HTTPRequest, on connection: NWConnection) {
        guard request.isWebSocketUpgrade else {
            reply(handler(request), on: connection)
            return
        }
        guard request.method == "GET", let key = request.headers["sec-websocket-key"],
              let onUpgraded else {
            reply(HTTPResponse(status: 400), on: connection)
            return
        }
        let response = WebSocketHub.acceptResponse(forKey: key, protocols: request.protocols)
        connection.send(content: response, completion: .contentProcessed { error in
            if error == nil { onUpgraded(connection) } else { connection.cancel() }
        })
    }

    private func reply(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: Self.serialize(response), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    static func parseHead(_ headerData: Data) -> (HTTPRequest, Int)? {
        guard let headerText = String(data: headerData, encoding: .utf8)
            ?? String(data: headerData, encoding: .isoLatin1)
        else { return nil }

        let lines = headerText.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3, ["HTTP/1.0", "HTTP/1.1"].contains(requestLine[2]) else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return nil }
            let name = line[line.startIndex..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.contains(where: \.isWhitespace), !value.contains(where: \.isNewline) else { return nil }
            if name == "content-length", headers[name] != nil { return nil }
            headers[name] = value
        }

        let length = headers["content-length"] ?? "0"
        guard headers["transfer-encoding"] == nil, length.utf8.allSatisfy({ (48...57).contains($0) }),
              let count = Int(length) else { return nil }
        let request = HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers, body: Data())
        return (request, count)
    }

    private static func serialize(_ response: HTTPResponse) -> Data {
        let reason = [200: "OK", 304: "Not Modified", 400: "Bad Request", 403: "Forbidden",
                      404: "Not Found", 413: "Payload Too Large"][response.status] ?? "Error"
        var head = "HTTP/1.1 \(response.status) \(reason)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        for (name, value) in response.headers.sorted(by: { $0.key < $1.key }) {
            head += "\(name): \(value)\r\n"
        }
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(response.body)
        return out
    }
}
