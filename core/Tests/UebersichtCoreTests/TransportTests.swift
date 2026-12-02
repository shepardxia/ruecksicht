import XCTest
@testable import UebersichtCore

final class TransportTests: XCTestCase {
    private func request(_ method: String, _ headers: [String: String] = [:]) -> HTTPRequest {
        HTTPRequest(method: method, path: "/", headers: headers, body: Data())
    }

    func testOnlyOrdinaryReadsArePublicWhenTheAppSuppliesAToken() {
        let origin = "http://127.0.0.1:41416"
        let token = "session"
        func allowed(_ request: HTTPRequest) -> Bool { request.isAuthorized(port: 41416, token: token) }
        XCTAssertTrue(allowed(request("GET")))
        XCTAssertFalse(allowed(request("POST", ["origin": origin])))
        XCTAssertTrue(allowed(request("POST", ["origin": origin, "x-ubersicht-token": token])))

        var headers = ["origin": origin, "upgrade": "websocket", "sec-websocket-protocol": "ws"]
        XCTAssertFalse(allowed(request("GET", headers)))
        headers["sec-websocket-protocol"] = "ub-token.session, ws"
        let upgrade = request("GET", headers)
        XCTAssertTrue(allowed(upgrade))
        XCTAssertFalse(allowed(request("POST", headers)))
        headers["origin"] = "http://localhost:1234"
        XCTAssertFalse(allowed(request("GET", headers)))

        let handshake = String(decoding: WebSocketHub.acceptResponse(forKey: "key", protocols: upgrade.protocols), as: UTF8.self)
        XCTAssertTrue(handshake.contains("Sec-WebSocket-Protocol: ws\r\n"))
        XCTAssertFalse(handshake.contains(token))
    }

    func testStandaloneSocketsAcceptLocalPagesAndNonBrowserClients() {
        for origin in [nil, "http://localhost:8080", "http://127.0.0.1:8080"] {
            var headers = ["upgrade": "websocket"]
            headers["origin"] = origin
            XCTAssertTrue(request("GET", headers).isAuthorized(port: 8080, token: nil))
        }
    }

    func testReadsOneUnambiguousDecimalContentLength() {
        func count(_ headers: String) -> Int? {
            HTTPServer.parseHead(Data("POST /run/ HTTP/1.1\r\n\(headers)".utf8))?.1
        }
        XCTAssertEqual(count("content-length: 17"), 17)
        XCTAssertEqual(count("Host: localhost"), 0)
        for headers in ["Content-Length: -1", "Content-Length: xyz", "Content-Length : 1",
                        "Content-Length: 1\r\nContent-Length: 2", "Transfer-Encoding: chunked"] {
            XCTAssertNil(count(headers))
        }
    }

    func testDecodesConsecutiveFramesAcrossBufferBoundaries() throws {
        let first = WebSocketHub.encode("hello")
        let payload = Data(repeating: 88, count: 65536)
        let second = WebSocketHub.encode(payload, opcode: 1)
        var buffer = first + second.dropLast()
        let decoded = try XCTUnwrap(WebSocketHub.decode(buffer))
        XCTAssertEqual(decoded.payload, Data("hello".utf8))
        buffer.removeFirst(decoded.consumed)
        XCTAssertNil(try WebSocketHub.decode(buffer))
        buffer.append(88)
        XCTAssertEqual(try WebSocketHub.decode(buffer)?.payload, payload)
    }
}
