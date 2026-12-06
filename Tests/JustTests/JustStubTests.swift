import Foundation
import Testing
import Just
import os

/// Requests answered by `StubURLProtocol`: no network, reproducible. The client is built from a session passed to
/// `init` - that path is checked by every test here.
struct JustStubTests {
  let just = StubURLProtocol.just()

  @Test(arguments: [HTTPMethod.delete, .get, .head, .options, .patch, .post, .put])
  func `Async request sends the method`(method: HTTPMethod) async throws {
    let r = try await just.request(method, url: "https://stub.test/echo")
    #expect(r.statusCode == 200)
    if method != .head { // no body in a HEAD response
      #expect(try r.echo().method == method.rawValue)
    }
  }

  @Test(arguments: [HTTPMethod.delete, .get, .post, .put])
  func `Sync request sends the method`(method: HTTPMethod) throws {
    let r = just.request(method, url: "https://stub.test/echo")
    #expect(try r.echo().method == method.rawValue)
  }

  @Test func `Query from the URL, urlQuery and params`() async throws {
    let r = try await just.get("https://stub.test/echo?a=1", params: ["c": 3], urlQuery: "b=%20")
    #expect(try r.echo().url == "https://stub.test/echo?a=1&b=%20&c=3")
  }

  @Test func `Headers and session default headers`() async throws {
    let just = JustOf<HTTP>(
      session: URLSession(configuration: {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return configuration
      }()),
      defaults: JustSessionDefaults(headers: ["X-Default": "d"])
    )
    let r = try await just.get("https://stub.test/echo", headers: ["X-Custom": "c"])
    let headers = try r.echo().headers
    #expect(headers["X-Default"] == "d")
    #expect(headers["X-Custom"] == "c")
  }

  @Test func `Form body`() async throws {
    let r = try await just.post("https://stub.test/echo", data: ["a": 1])
    let echo = try r.echo()
    #expect(echo.headers["Content-Type"] == "application/x-www-form-urlencoded")
    #expect(String(decoding: echo.body, as: UTF8.self) == "a=1")
  }

  @Test func `JSON body`() async throws {
    let r = try await just.post("https://stub.test/echo", json: ["a": 1])
    let echo = try r.echo()
    #expect(echo.headers["Content-Type"] == "application/json")
    let json = try #require(try JSONSerialization.jsonObject(with: echo.body) as? [String: Int])
    #expect(json == ["a": 1])
  }

  @Test func `Multipart body`() async throws {
    let r = try await just.post(
      "https://stub.test/echo",
      data: ["field": "value"],
      files: [
        "text": .text("a.txt", "text content", "text/plain"),
        "data": .data("b\"\r\n.bin", Data("data content".utf8), nil),
      ]
    )
    let echo = try r.echo()
    let contentType = try #require(echo.headers["Content-Type"])
    let boundary = try #require(contentType.components(separatedBy: "boundary=").last)
    let body = String(decoding: echo.body, as: UTF8.self)

    #expect(contentType.hasPrefix("multipart/form-data; boundary=Just-"))
    #expect(body.contains("Content-Disposition: form-data; name=\"field\"\r\n\r\nvalue\r\n"))
    #expect(body.contains("name=\"text\"; filename=\"a.txt\"\r\nContent-Type: text/plain\r\n\r\ntext content\r\n"))
    // quote and line break in a file name are escaped
    #expect(body.contains("name=\"data\"; filename=\"b%22%0D%0A.bin\"\r\n\r\ndata content\r\n"))
    #expect(body.hasSuffix("--\(boundary)--\r\n"))
  }

  @Test(arguments: [404, 500])
  func `Error status codes`(code: Int) async throws {
    let r = try await just.get("https://stub.test/status/\(code)")
    #expect(r.statusCode == code)
    #expect(!r.ok)
  }

  @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *) // ContinuousClock, Task.sleep(for:)
  @Test func `Cancelling an async request in flight`() async throws {
    let start = ContinuousClock.now
    let task = Task { [just] in try await just.get("https://stub.test/hang").error }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()

    let error = try await task.value

    #expect((error as? URLError)?.code == .cancelled)
    #expect(ContinuousClock.now - start < .seconds(2))
  }

  @Test func `Sync request times out`() {
    let start = Date()
    let r = just.get("https://stub.test/hang", timeout: 0.2)
    #expect(!r.ok)
    #expect(Date().timeIntervalSince(start) < 2)
  }

  @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *) // OSAllocatedUnfairLock
  @Test func `Download progress`() async throws {
    let progress = OSAllocatedUnfairLock(initialState: [HTTPProgress]())
    let r = try await just.get("https://stub.test/chunks", asyncProgressHandler: { p in
      progress.withLock { $0.append(p) }
    })
    #expect(r.content?.count == 2000)
    let reports = progress.withLock { $0 }
    #expect(!reports.isEmpty) // URLSession may deliver both parts at once
    #expect(reports.last?.type == .download)
    #expect(reports.last?.percent == 1)
  }

  @Test func `Completion handler`() async throws {
    let status = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int?, Error>) in
      just.get("https://stub.test/status/201", asyncCompletionHandler: { result in
        continuation.resume(returning: result.statusCode)
      })
    }
    #expect(status == 201)
  }

  @Test func `A session with a delegate of its own still completes requests`() async throws {
    final class ForeignDelegate: NSObject, URLSessionDataDelegate, Sendable {}
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    let session = URLSession(configuration: configuration, delegate: ForeignDelegate(), delegateQueue: nil)

    let r = try await JustOf<HTTP>(session: session).get("https://stub.test/status/204")

    #expect(r.statusCode == 204)
  }

  @Test func `Invalidated client fails requests`() async throws {
    just.invalidate()
    let r = try await just.get("https://stub.test/echo")
    #expect((r.error as NSError?)?.code == 2)
  }
}
