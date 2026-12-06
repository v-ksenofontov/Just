import Foundation
import Just

/// Answers requests without the network, by path (stateless - tests run in parallel):
/// - `/echo` - 200, JSON: `method`, `url`, `headers`, `body` (base64);
/// - `/status/<code>` - that status, empty body;
/// - `/hang` - never answers until the task is cancelled;
/// - `/chunks` - 200, the body in two parts (progress).
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
  struct Echo: Decodable {
    let method: String
    let url: String
    let headers: [String: String]
    let body: Data
  }

  /// A client whose requests are answered by this protocol
  static func just() -> JustOf<HTTP> {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    // a session with a delegate of its own: `HTTP` must still get the callbacks (it uses only the configuration)
    return JustOf<HTTP>(session: URLSession(configuration: configuration))
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url else { return }
    let parts = url.path.split(separator: "/")
    switch parts.first {
    case "echo":
      let echo: [String: Any] = [
        "method": request.httpMethod ?? "",
        "url": url.absoluteString,
        "headers": request.allHTTPHeaderFields ?? [:],
        "body": Self.body(of: request).base64EncodedString(),
      ]
      respond(status: 200, body: [(try? JSONSerialization.data(withJSONObject: echo)) ?? Data()])
    case "status":
      respond(status: parts.dropFirst().first.flatMap { Int($0) } ?? 500, body: [])
    case "chunks":
      respond(status: 200, body: [Data(repeating: 1, count: 1000), Data(repeating: 2, count: 1000)], length: 2000)
    default: // "hang"
      break
    }
  }

  override func stopLoading() {}

  private func respond(status: Int, body: [Data], length: Int? = nil) {
    var headers = ["Content-Type": "application/json"]
    if let length {
      headers["Content-Length"] = "\(length)"
    }
    let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    for chunk in body {
      client?.urlProtocol(self, didLoad: chunk)
    }
    client?.urlProtocolDidFinishLoading(self)
  }

  /// The body reaches a protocol as a stream
  private static func body(of request: URLRequest) -> Data {
    if let body = request.httpBody {
      return body
    }
    guard let stream = request.httpBodyStream else {
      return Data()
    }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
      let count = stream.read(&buffer, maxLength: buffer.count)
      guard count > 0 else { break }
      data.append(buffer, count: count)
    }
    return data
  }
}

extension HTTPResult {
  func echo() throws -> StubURLProtocol.Echo {
    try JSONDecoder().decode(StubURLProtocol.Echo.self, from: content ?? Data())
  }
}
