import Foundation
import Testing
import Just
import os

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustQueryStringTests {
  @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *) // OSAllocatedUnfairLock
  @Test func `Downloading a file reports progress`() async throws {
    let count = OSAllocatedUnfairLock(initialState: 0)
    let r = try await Just.get("http://www.math.mcgill.ca/triples/Barr-Wells-ctcs.pdf",
      timeout: 30,
      asyncProgressHandler: { _ in count.withLock { $0 += 1 } })
    #expect(r.ok)
    #expect(count.withLock { $0 } > 0)
  }

  @Test func `Send simple query string with GET`() throws {
    let r = Just.get("http://httpbin.org/get", params: ["a": 1])
    let jsonData = try #require(r.json as? [String: Any])
    let args = try #require(jsonData["args"] as? [String: String])
    #expect(args == ["a": "1"])
  }

  @Test func `Send compound query string with GET`() throws {
    let r = Just.get("http://httpbin.org/get", params: ["a": [1, 2]])
    let json = try #require(r.json as? [String: Any])
    let args = try #require(json["args"] as? [String: Any])
    let array = try #require(args["a"] as? [String])
    #expect(array == ["1", "2"])
  }

  @Test func `Send compound query string with brackets`() throws {
    let just = JustOf<HTTP>(defaults: JustSessionDefaults(arrayEncoding: .brackets))
    let r = just.get("http://httpbin.org/get", params: ["a": [1, 2]])
    let json = try #require(r.json as? [String: Any])
    let args = try #require(json["args"] as? [String: Any])
    #expect(args["a[]"] as? [String] == ["1", "2"])
  }

  @Test func `Send simple query string with POST`() throws {
    let r = Just.post("http://httpbin.org/post", params: ["a": 1])
    let jsonData = try #require(r.json as? [String: Any])
    let args = try #require(jsonData["args"] as? [String: String])
    #expect(args == ["a": "1"])
  }

  @Test func `Send compound query string with POST`() throws {
    let r = Just.post("http://httpbin.org/post", params: ["a": [1, 2]])
    let json = try #require(r.json as? [String: Any])
    let args = try #require(json["args"] as? [String: Any])
    let array = try #require(args["a"] as? [String])
    #expect(array == ["1", "2"])
  }
}


@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustSimpleRequestTests {
  @Test(arguments: [
    (HTTPMethod.delete, "http://httpbin.org/delete"),
    (.get, "http://httpbin.org/get"),
    (.head, "http://httpbin.org/get"),
    (.options, "http://httpbin.org"),
    (.patch, "http://httpbin.org/patch"),
    (.post, "http://httpbin.org/post"),
    (.put, "http://httpbin.org/put"),
  ])
  func `Simple request with different methods`(method: HTTPMethod, url: String) {
    let r = Just.request(method, url: url)
    #expect(r.ok)
    #expect(r.request?.httpMethod == method.rawValue)
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustSendURLQueryAsHTTPBody {
  @Test func `Add form header when body is in URL format`() throws {
    let r = Just.post("http://httpbin.org/post", data: ["a": 1])
    let jsonData = try #require(r.json as? [String: Any])
    let headers = try #require(jsonData["headers"] as? [String: String])
    #expect(headers["Content-Type"] == "application/x-www-form-urlencoded")
  }

  @Test func `Send simple form URL query by demand`() throws {
    let r = Just.post("http://httpbin.org/post", data: ["a": 1])
    let jsonData = try #require(r.json as? [String: Any])
    let form = try #require(jsonData["form"] as? [String: String])
    #expect(form == ["a": "1"])
  }

  @Test func `Send compound form URL query by demand`() throws {
    let r = Just.post("http://httpbin.org/post", data: ["a": [1, 2]])
    let json = try #require(r.json as? [String: Any])
    let form = try #require(json["form"] as? [String: [String]])
    let array = try #require(form["a"])
    #expect(array == ["1", "2"])
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustRedirections {
  @Test func `Redirect by default`() {
    let r = Just.get("http://httpbin.org/redirect/2")
    #expect(r.statusCode != 302)
    #expect(r.statusCode == 200)
  }

  @Test func `Redirect by demand`() {
    let r = Just.get("http://httpbin.org/redirect/2", allowRedirects: true)
    #expect(r.statusCode != 302)
    #expect(r.statusCode == 200)
    #expect(!r.isRedirect)
    #expect(!r.isPermanentRedirect)
  }

  @Test func `No redirect by demand`() {
    let r = Just.get("http://httpbin.org/redirect/2", allowRedirects: false)
    #expect(r.statusCode != 200)
    #expect(r.statusCode == 302)
    #expect(r.isRedirect)
    #expect(!r.isPermanentRedirect)
  }

  @Test func `Permanent redirect`() {
    var r = Just.get("http://httpbin.org/status/302", allowRedirects: false)
    #expect(r.isRedirect)
    #expect(!r.isPermanentRedirect)

    r = Just.get("http://httpbin.org/status/301", allowRedirects: false)
    #expect(r.isRedirect)
    #expect(r.isPermanentRedirect)
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustSendingJSON {
  @Test func `No JSON header if no JSON is supplied`() throws {
    let r = Just.post("http://httpbin.org/post", data: ["A": "a"])
    let jsonData = try #require(r.json as? [String: Any])
    let headers = try #require(jsonData["headers"] as? [String : String])
    let contentType = try #require(headers["Content-Type"])
    #expect(contentType != "application/json")
  }

  @Test func `Should add JSON header for even empty JSON argument`() throws {
    let r = Just.post("http://httpbin.org/post", json: [: ])
    let jsonData = try #require(r.json as? [String: Any])
    let headers = try #require(jsonData["headers"] as? [String : String])
    #expect(headers["Content-Type"] == "application/json")
  }

  @Test func `Sending flat JSON data`() throws {
    let r = Just.post("http://httpbin.org/post", json: ["a": 1])
    let data = try #require(r.json as? [String: Any])
    let JSONInData = try #require(data["json"] as? [String: Int])
    #expect(JSONInData == ["a": 1])
  }

  @Test func `Sending nested JSON data`() throws {
    let r = Just.post("http://httpbin.org/post", json: ["a": [1, "b"]])
    let json = try #require(r.json as? [String: Any])
    let dict = try #require(json["json"] as? [String: [Any]])
    let array = try #require(dict["a"])
    try #require(array.count == 2)
    #expect(array[0] as? Int == 1)
    #expect(array[1] as? String == "b")
  }

  @Test func `JSON argument should override data argument`() throws {
    let r = Just.post("http://httpbin.org/post", data: ["b": 2], json: ["a": 1])
    let data = try #require(r.json as? [String: Any])
    let JSONInData = try #require(data["json"] as? [String: Int])
    #expect(JSONInData == ["a": 1])
    #expect(JSONInData != ["b": 2])
    let headersInData = try #require(data["headers"] as? [String: String])
    #expect(headersInData["Content-Type"] == "application/json")
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustSendingFiles {
  private var elonPhotoURL: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("elon.jpg")
  }

  @Test func `Not include multipart header for empty files`() throws {
    let r = Just.post("http://httpbin.org/post", files: [: ])
    let data = try #require(r.json as? [String: Any])
    let headersInData = try #require(data["headers"] as? [String: String])
    if let contentType = headersInData["Content-Type"] {
      #expect(!contentType.hasPrefix("multipart/form-data; boundary="))
    }
  }

  @Test func `Sending a file specified by URL without mimetype`() throws {
    let r = Just.post("http://httpbin.org/post",
                      files: ["elon": .url(elonPhotoURL, nil)])
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon"] != nil)
  }

  @Test func `Sending a file specified by URL with mimetype`() throws {
    let r = Just.post("http://httpbin.org/post",
                      files: ["elon": .url(elonPhotoURL, "image/jpeg")])
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon"] != nil)
  }

  @Test(arguments: [nil, "text/plain"] as [String?])
  func `Sending a file specified by data`(mimetype: String?) throws {
    let dataToSend = Data("haha not really".utf8)
    let r = Just.post("http://httpbin.org/post",
      files: ["elon": .data("JustTests.swift", dataToSend, mimetype)])
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon"] != nil)
  }

  @Test(arguments: [nil, "text/plain"] as [String?])
  func `Send a file specified by text`(mimetype: String?) throws {
    let r = Just.post("http://httpbin.org/post",
      files: ["test": .text("JustTests.swift", "haha not really", mimetype)])
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["test"] != nil)
  }

  @Test func `Sending multiple files specified the same way`() throws {
    let r = Just.post(
      "http://httpbin.org/post",
      files: [
        "elon1": .text("JustTests.swift", "haha not really", nil),
        "elon2": .text("JustTests.swift", "haha not really", nil),
        "elon3": .text("JustTests.swift", "haha not really", nil),
        ]
    )
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon1"] != nil)
    #expect(files["elon2"] != nil)
    #expect(files["elon3"] != nil)
  }

  @Test func `Sending multiple files specified in different ways`() throws {
    let dataToSend = Data("haha not really".utf8)
    let r = Just.post(
      "http://httpbin.org/post",
      files: [
        "elon1": .text("JustTests.swift", "haha not really", nil),
        "elon2": .data("JustTests.swift", dataToSend, nil)
      ]
    )
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon1"] != nil)
    #expect(files["elon2"] != nil)
  }

  @Test func `Sending a file along with some data`() throws {
    let r = Just.post(
      "http://httpbin.org/post",
      data: ["a": 1, "b": 2],
      files: ["elon1": .text("JustTests.swift", "haha not really", nil)]
    )
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon1"] != nil)
    let form = try #require(data["form"] as? [String: String])
    #expect(form == ["a": "1", "b": "2"])
  }

  @Test func `Sending multiple files with some data`() throws {
    let dataToSend = Data("haha not really".utf8)
    let r = Just.post(
      "http://httpbin.org/post",
      data: ["a": 1, "b": 2],
      files: [
        "elon1": .text("JustTests.swift", "haha not really", nil),
        "elon2": .data("JustTests.swift", dataToSend, nil)
      ]
    )
    let data = try #require(r.json as? [String: Any])
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon1"] != nil)
    #expect(files["elon2"] != nil)
    let form = try #require(data["form"] as? [String: String])
    #expect(form == ["a": "1", "b": "2"])
  }

  @Test func `Sending files overrides JSON`() throws {
    let dataToSend = Data("haha not really".utf8)
    let r = Just.post(
      "http://httpbin.org/post",
      json: ["a": 1, "b": 2],
      files: [
        "elon1": .text("JustTests.swift", "haha not really", nil),
        "elon2": .data("JustTests.swift", dataToSend, nil)
      ]
    )
    let data = try #require(r.json as? [String: Any])
    #expect(data["json"] is NSNull)
    let files = try #require(data["files"] as? [String: String])
    #expect(files["elon1"] != nil)
    #expect(files["elon2"] != nil)
    let form = try #require(data["form"] as? [String: String])
    #expect(form == [: ])
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct Result {
  @Test func `Result should contain URL from response`() {
    let targetURLString = "http://httpbin.org/get"
    let r = Just.get(targetURLString)
    #expect(r.url?.absoluteString == targetURLString)
  }

  @Test func `OK with non-error status code`() {
    #expect(Just.get("http://httpbin.org/status/200").ok)
    #expect(Just.get("http://httpbin.org/status/299").ok)
    #expect(Just.get("http://httpbin.org/status/302", allowRedirects: false).ok)
  }

  @Test(arguments: [400, 401, 404, 499, 500, 501, 599])
  func `Not OK with 4xx and 5xx codes`(code: Int) {
    #expect(!Just.get("http://httpbin.org/status/\(code)").ok)
  }

  @Test(arguments: [200, 302, 404, 501])
  func `Status code matching`(code: Int) {
    #expect(Just.get("http://httpbin.org/status/\(code)", allowRedirects: false).statusCode == code)
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct SendingHeader {
  @Test func `Accepting empty headers`() {
    #expect(Just.get("http://httpbin.org/get", headers: [: ]).ok)
  }

  @Test func `Sending single conventional header as provided`() throws {
    let r = Just.get("http://httpbin.org/get",
                     headers: ["Content-Type": "application/json"])
    let responseData = try #require(r.json as? [String: Any])
    let receivedHeaders = try #require(responseData["headers"] as? [String: String])
    #expect(receivedHeaders["Content-Type"] == "application/json")
  }

  @Test func `Sending multiple conventional headers as provided`() throws {
    let r = Just.get("http://httpbin.org/get",
      headers: ["Accept-Language": "*", "Content-Type": "application/json"])
    let responseData = try #require(r.json as? [String: Any])
    let receivedHeaders = try #require(responseData["headers"] as? [String: String])
    #expect(receivedHeaders["Content-Type"] == "application/json")
    #expect(receivedHeaders["Accept-Language"] == "*")
  }

  @Test func `Sending multiple unconventional headers as provided`() throws {
    let r = Just.get("http://httpbin.org/get",
      headers: [
        "Winter-is": "coming",
        "things-know-by-Jon-Snow": "Just42awesome"])
    let responseData = try #require(r.json as? [String: Any])
    let receivedHeaders = try #require(responseData["headers"] as? [String: String])
    #expect(receivedHeaders["Winter-Is"] == "coming")
    #expect(receivedHeaders["Things-Know-By-Jon-Snow"] == "Just42awesome")
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct BasicAuthentication {
  @Test func `Failing at a challenge when auth is missing`() {
    let r = Just.get("http://httpbin.org/basic-auth/dan/pass")
    #expect(!r.ok)
  }

  @Test func `Succeeding with correct auth info`() {
    let username = "dan"
    let password = "password"
    let r = Just.get("http://httpbin.org/basic-auth/\(username)/\(password)",
      auth: (username, password))
    #expect(r.ok)
  }

  @Test func `Failing with wrong auth info`() {
    let username = "dan"
    let password = "password"
    let r = Just.get("http://httpbin.org/basic-auth/\(username)/\(password)x",
      auth: (username, password))
    #expect(!r.ok)
    #expect(r.statusCode == 401)
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct DigestAuthentication {
  @Test func `Failing at a challenge when auth is missing`() {
    let r = Just.get("http://httpbin.org/digest-auth/auth/dan/pass")
    #expect(!r.ok)
  }

  @Test func `Succeeding with correct auth info`() {
    let user = "dan"
    let password = "password"
    let r = Just.get("http://httpbin.org/digest-auth/auth/\(user)/\(password)",
      auth: (user, password))
    #expect(r.ok)
  }

  @Test func `Failing with wrong auth info`() {
    let user = "dan"
    let password = "password"
    let r = Just.get("http://httpbin.org/digest-auth/auth/\(user)/\(password)x",
      auth: (user, password))
    #expect(!r.ok)
    #expect(r.statusCode == 401)
  }
}

/// Serialized: both tests use the shared cookie storage
@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime, .serialized)
struct Cookies {
  @Test func `Cookies from response`() throws {
    let r = Just.get("http://httpbin.org/cookies/set/test/just",
                     allowRedirects: false)
    let cookie = try #require(r.cookies["test"])
    #expect(cookie.value == "just")
  }

  @Test func `Cookies specified in request`() throws {
    _ = Just.get("http://httpbin.org/cookies/delete?test")
    let r = Just.get("http://httpbin.org/cookies", cookies: ["test": "just"])

    let jsonData = try #require(r.json as? [String: Any])
    let cookies = try #require(jsonData["cookies"] as? [String: String])
    #expect(cookies["test"] == "just")
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct RequestMethods {
  @Test(arguments: [
    (HTTPMethod.options, "http://httpbin.org/get"),
    (.head, "http://httpbin.org/get"),
    (.get, "http://httpbin.org/get"),
    (.post, "http://httpbin.org/post"),
    (.put, "http://httpbin.org/put"),
    (.patch, "http://httpbin.org/patch"),
    (.delete, "http://httpbin.org/delete"),
  ])
  func method(_ method: HTTPMethod, url: String) {
    #expect(Just.request(method, url: url).ok)
  }
}

@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct Timeout {
  @Test func `Timeout when request takes longer`() {
    #expect(!Just.get("http://httpbin.org/delay/10", timeout: 0.2).ok)
  }

  @Test func `Should not timeout when response comes in sooner`() {
    #expect(Just.get("http://httpbin.org/", timeout: 2).ok)
  }
}


@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct LinkHeader {
  static let githubToken = ProcessInfo.processInfo.environment["GITHUB_TOKEN"]

  @Test(.enabled(if: LinkHeader.githubToken != nil, "GITHUB_TOKEN is not set"))
  func `Should contain link info for appropriate endpoint`() {
    let r = Just.get("https://api.github.com/users/dduan/repos?page=1&per_page=10",
      headers: ["Authorization": "Bearer \(Self.githubToken ?? "")"])

    #expect(r.ok)
    #expect(r.links["next"]?["url"] != nil)
    #expect(r.links["last"]?["url"] != nil)
  }
}


@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct Configurations {
  @Test func `Sending default headers when any is specified`() throws {
    let sessionDefaults = JustSessionDefaults(headers: ["Authorization": "WUT"])
    let session = JustOf<HTTP>(defaults: sessionDefaults)
    let r = session.post("http://httpbin.org/post")
    #expect(r.ok)
    let data = try #require(r.json as? [String: Any])
    let headersInData = try #require(data["headers"] as? [String: String])
    #expect(headersInData["Authorization"] == "WUT")
  }
}
