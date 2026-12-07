import Foundation
import Testing
import Just

/// Request building and session lifecycle, no network
struct JustOfflineTests {
  private func query(_ url: String, params: [String: Any] = [:], urlQuery: String? = nil) -> String? {
    HTTP().synthesizeRequest(
      .get, url: url, params: params, data: [:], json: nil, headers: [:], files: [:],
      auth: nil, timeout: nil, urlQuery: urlQuery, requestBody: nil
    )?.url?.query(percentEncoded: true)
  }

  @Test func `URL query is kept with params`() {
    #expect(query("https://example.com/p?a=1", params: ["b": 2]) == "a=1&b=2")
  }

  @Test func `Raw URL query is appended as is`() {
    #expect(query("https://example.com/p?a=1", params: ["c": 3], urlQuery: "b=x%20y") == "a=1&b=x%20y&c=3")
  }

  @Test(arguments: [
    ("q=a b", "q=a%20b"),
    ("q=100%", "q=100%25"), // a lone `%` used to trap in `percentEncodedQuery`
    ("a=%41&b=%zz&c=%4", "a=%41&b=%25zz&c=%254"),
  ])
  func `Raw URL query is made valid`(urlQuery: String, expected: String) {
    #expect(query("https://example.com/p", urlQuery: urlQuery) == expected)
  }

  @Test func `Multipart MIME type cannot add header lines`() throws {
    let request = try #require(HTTP().synthesizeRequest(
      .post, url: "https://example.com", params: [:], data: [:], json: nil, headers: [:],
      files: ["f": .text("f.txt", "x", "text/plain\r\nX-Injected: 1")],
      auth: nil, timeout: nil, urlQuery: nil, requestBody: nil
    ))
    let body = try #require(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
    #expect(body.contains("Content-Type: text/plainX-Injected: 1\r\n"))
    #expect(!body.contains("\r\nX-Injected"))
  }

  @Test func `Async request cancelled before start does not touch the network`() async throws {
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await JustOf<HTTP>().get("https://example.com").error
    }
    let error = try await task.value
    #expect((error as? URLError)?.code == .cancelled)
  }

  @Test(arguments: [
    (ArrayEncoding.brackets, "a%5B%5D=1&a%5B%5D=2"),
    (.noBrackets, "a=1&a=2"),
    (.indexInBrackets, "a%5B0%5D=1&a%5B1%5D=2"),
  ])
  func `Array encoding in query and form body`(encoding: ArrayEncoding, expected: String) throws {
    let http = HTTP(defaults: JustSessionDefaults(arrayEncoding: encoding))
    let request = try #require(http.synthesizeRequest(
      .post, url: "https://example.com", params: ["a": [1, 2]], data: ["a": [1, 2]], json: nil, headers: [:],
      files: [:], auth: nil, timeout: nil, urlQuery: nil, requestBody: nil
    ))
    #expect(request.url?.query(percentEncoded: true) == expected)
    #expect(request.httpBody.map { String(decoding: $0, as: UTF8.self) } == expected)
  }

  @Test func `Arrays repeat the key by default`() {
    #expect(query("https://example.com", params: ["a": [1, 2]]) == "a=1&a=2")
  }

  @Test func `Multipart boundary is random by default`() {
    #expect(JustSessionDefaults().multipartBoundary != JustSessionDefaults().multipartBoundary)
  }

  @Test func `Invalidated session fails requests without trapping`() {
    let just = JustOf<HTTP>()
    just.invalidate()
    just.invalidate() // second call is a no-op

    let result = just.get("https://example.com", timeout: 1)

    #expect((result.error as NSError?)?.code == 2)
  }

  @Test func `Invalidated session fails async requests`() async throws {
    let just = JustOf<HTTP>()
    just.invalidate(cancellingTasks: true)

    let result = try await just.get("https://example.com")

    #expect((result.error as NSError?)?.code == 2)
  }
}
