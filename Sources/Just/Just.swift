import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if os(Linux)
import Dispatch
#endif

// stolen from python-requests
let statusCodeDescriptions = [
  // Informational.
  100: "continue",
  101: "switching protocols",
  102: "processing",
  103: "checkpoint",
  122: "uri too long",
  200: "ok",
  201: "created",
  202: "accepted",
  203: "non authoritative info",
  204: "no content",
  205: "reset content",
  206: "partial content",
  207: "multi status",
  208: "already reported",
  226: "im used",

  // Redirection.
  300: "multiple choices",
  301: "moved permanently",
  302: "found",
  303: "see other",
  304: "not modified",
  305: "use proxy",
  306: "switch proxy",
  307: "temporary redirect",
  308: "permanent redirect",

  // Client Error.
  400: "bad request",
  401: "unauthorized",
  402: "payment required",
  403: "forbidden",
  404: "not found",
  405: "method not allowed",
  406: "not acceptable",
  407: "proxy authentication required",
  408: "request timeout",
  409: "conflict",
  410: "gone",
  411: "length required",
  412: "precondition failed",
  413: "request entity too large",
  414: "request uri too large",
  415: "unsupported media type",
  416: "requested range not satisfiable",
  417: "expectation failed",
  418: "im a teapot",
  422: "unprocessable entity",
  423: "locked",
  424: "failed dependency",
  425: "unordered collection",
  426: "upgrade required",
  428: "precondition required",
  429: "too many requests",
  431: "header fields too large",
  444: "no response",
  449: "retry with",
  450: "blocked by windows parental controls",
  451: "unavailable for legal reasons",
  499: "client closed request",

  // Server Error.
  500: "internal server error",
  501: "not implemented",
  502: "bad gateway",
  503: "service unavailable",
  504: "gateway timeout",
  505: "http version not supported",
  506: "variant also negotiates",
  507: "insufficient storage",
  509: "bandwidth limit exceeded",
  510: "not extended",
]

public enum HTTPFile: Sendable {
  case url(URL, String?) // URL to a file, mimetype
  case data(String, Foundation.Data, String?) // filename, data, mimetype
  case text(String?, String, String?) // filename, text, mimetype
}

// Supported request types
public enum HTTPMethod: String, Sendable {
  case delete = "DELETE"
  case get = "GET"
  case head = "HEAD"
  case options = "OPTIONS"
  case patch = "PATCH"
  case post = "POST"
  case put = "PUT"
}

extension URLResponse {
  var HTTPHeaders: [String: String] {
    return (self as? HTTPURLResponse)?.allHeaderFields as? [String: String]
      ?? [:]
  }
}

public protocol URLComponentsConvertible: Sendable {
  var urlComponents: URLComponents? { get }
}

extension String: URLComponentsConvertible {
  public var urlComponents: URLComponents? {
    return URLComponents(string: self)
  }
}

extension URL: URLComponentsConvertible {
  public var urlComponents: URLComponents? {
    return URLComponents(url: self, resolvingAgainstBaseURL: true)
  }
}

/// The only reason this is not a struct is the requirements for
/// lazy evaluation of `headers` and `cookies`, which is mutating the
/// struct. This would make those properties unusable with `HTTPResult`s
/// declared with `let`
public final class HTTPResult : NSObject {
  public final var content: Data?
  public var response: URLResponse?
  public var error: Error?
  public var request: URLRequest? { return task?.originalRequest }
  public var task: URLSessionTask?
  public var encoding = String.Encoding.utf8
  public var JSONReadingOptions = JSONSerialization.ReadingOptions(rawValue: 0)

  public var reason: String {
    if let code = self.statusCode, let text = statusCodeDescriptions[code] {
      return text
    }

    if let error = self.error {
      return error.localizedDescription
    }
    return "Unknown"
  }

  public var isRedirect: Bool {
    if let code = self.statusCode {
      return code >= 300 && code < 400
    }
    return false
  }

  public var isPermanentRedirect: Bool {
    return self.statusCode == 301
  }

  public override var description: String {
    if let status = statusCode,
      let urlString = request?.url?.absoluteString,
      let method = request?.httpMethod
    {
      return "\(method) \(urlString) \(status)"
    } else {
      return "<Empty>"
    }
  }

  public init(data: Data?, response: URLResponse?, error: Error?,
              task: URLSessionTask?)
  {
    self.content = data
    self.response = response
    self.error = error
    self.task = task
  }

  /// Parsed from `content` on every access - read it once into a local. Not cached: `content` and
  /// `JSONReadingOptions` are mutable. For typed results decode `content` with `JSONDecoder`.
  public var json: Any? {
    return content.flatMap {
      try? JSONSerialization.jsonObject(with: $0, options: JSONReadingOptions)
    }
  }

  public var statusCode: Int? {
    return (self.response as? HTTPURLResponse)?.statusCode
  }

  public var text: String? {
    return content.flatMap { String(data: $0, encoding: encoding) }
  }

  public lazy var headers: CaseInsensitiveDictionary<String, String> = {
    return CaseInsensitiveDictionary<String, String>(
      dictionary: self.response?.HTTPHeaders ?? [:])
  }()

  public lazy var cookies: [String: HTTPCookie] = {
    let foundCookies: [HTTPCookie]
    if let headers = self.response?.HTTPHeaders, let url = self.response?.url {
      foundCookies = HTTPCookie.cookies(withResponseHeaderFields: headers,
                                        for: url)
    } else {
      foundCookies = []
    }
    var result: [String: HTTPCookie] = [:]
    for cookie in foundCookies {
      result[cookie.name] = cookie
    }
    return result
  }()

  public var ok: Bool {
    return statusCode != nil && !(statusCode! >= 400 && statusCode! < 600)
  }

  public var url: URL? {
    return response?.url
  }

  public lazy var links: [String: [String: String]] = {
    var result = [String: [String: String]]()
    guard let content = self.headers["link"] else {
      return result
    }
    content.components(separatedBy: ", ").forEach { s in
      let linkComponents = s.components(separatedBy: ";")
        .map { $0.trimmingCharacters(in: CharacterSet.whitespaces) }
      // although a link without a rel is valid, there's no way to reference it.
      if linkComponents.count > 1 {
        let url = linkComponents.first!
        // `<url>`: anything shorter than two characters is not a link (would index out of bounds)
        guard url.count >= 2 else {
          return
        }
        let start = url.index(url.startIndex, offsetBy: 1)
        let end = url.index(url.endIndex, offsetBy: -1)
        let urlRange = start..<end
        var link: [String: String] = ["url": String(url[urlRange])]
        linkComponents.dropFirst().forEach { s in
          if let equalIndex = s.firstIndex(of: "=") {
            let componentKey = String(s[s.startIndex..<equalIndex])
            let range = s.index(equalIndex, offsetBy: 1)..<s.endIndex
            let value = s[range]
            if value.first == "\"" && value.last == "\"" {
              let start = value.index(value.startIndex, offsetBy: 1)
              let end = value.index(value.endIndex, offsetBy: -1)
              link[componentKey] = String(value[start..<end])
            } else {
              link[componentKey] = String(value)
            }
          }
        }
        if let rel = link["rel"] {
          result[rel] = link
        }
      }
    }
    return result
  }()

  public func cancel() {
    task?.cancel()
  }
}

public struct CaseInsensitiveDictionary<Key: Hashable, Value>: Collection,
  ExpressibleByDictionaryLiteral
{
  private var _data: [Key: Value] = [:]
  private var _keyMap: [String: Key] = [:]

  public typealias Element = (key: Key, value: Value)
  public typealias Index = DictionaryIndex<Key, Value>
  public var startIndex: Index {
    return _data.startIndex
  }
  public var endIndex: Index {
    return _data.endIndex
  }
  public func index(after: Index) -> Index {
    return _data.index(after: after)
  }

  public var count: Int {
    assert(_data.count == _keyMap.count, "internal keys out of sync")
    return _data.count
  }

  public var isEmpty: Bool {
    return _data.isEmpty
  }

  public init(dictionaryLiteral elements: (Key, Value)...) {
    for (key, value) in elements {
      _keyMap["\(key)".lowercased()] = key
      _data[key] = value
    }
  }

  public init(dictionary: [Key: Value]) {
    for (key, value) in dictionary {
      _keyMap["\(key)".lowercased()] = key
      _data[key] = value
    }
  }

  public subscript (position: Index) -> Element {
    return _data[position]
  }

  public subscript (key: Key) -> Value? {
    get {
      if let realKey = _keyMap["\(key)".lowercased()] {
        return _data[realKey]
      }
      return nil
    }
    set(newValue) {
      let lowerKey = "\(key)".lowercased()
      if _keyMap[lowerKey] == nil {
        _keyMap[lowerKey] = key
      }
      _data[_keyMap[lowerKey]!] = newValue
    }
  }

  public func makeIterator() -> DictionaryIterator<Key, Value> {
    return _data.makeIterator()
  }

  public var keys: Dictionary<Key, Value>.Keys {
    return _data.keys
  }
  public var values: Dictionary<Key, Value>.Values {
    return _data.values
  }
}

typealias TaskID = Int
public typealias Credentials = (username: String, password: String)
/// Called on the session's delegate queue.
public typealias TaskProgressHandler = @Sendable (HTTPProgress) -> Void
public typealias TaskCompletionHandler = @Sendable (sending HTTPResult) -> Void

struct TaskConfiguration: Sendable {
  let credential: Credentials?
  let redirects: Bool
  let originalRequest: URLRequest?
  var data: Data
  let progressHandler: TaskProgressHandler?
  let completionHandler: TaskCompletionHandler?
}

/// How arrays are written in a query and a form body (`x-www-form-urlencoded`). It depends on the server (as
/// `URLEncoding.ArrayEncoding` in Alamofire); a repeated key is understood by every server.
public enum ArrayEncoding: Sendable {
  /// `key=1&key=2` - the default: OpenAPI (`form` + `explode`), RFC 6570, `URLSearchParams`; Go, Node, Python, Java,
  /// ASP.NET
  case noBrackets
  /// `key[]=1&key[]=2` - PHP / Laravel, Ruby on Rails, Express (`qs`); a literal `key[]` for Go and Python
  case brackets
  /// `key[0]=1&key[1]=2`
  case indexInBrackets

  func key(_ key: String, index: Int) -> String {
    switch self {
    case .brackets: return "\(key)[]"
    case .noBrackets: return key
    case .indexInBrackets: return "\(key)[\(index)]"
    }
  }
}

public struct JustSessionDefaults: Sendable {
  public var JSONReadingOptions: JSONSerialization.ReadingOptions
  public var JSONWritingOptions: JSONSerialization.WritingOptions
  public var headers: [String: String]
  public var multipartBoundary: String
  public var credentialPersistence: URLCredential.Persistence
  public var encoding: String.Encoding
  public var cachePolicy: NSURLRequest.CachePolicy
  /// Arrays in a query and a form body, `.noBrackets` by default
  public var arrayEncoding: ArrayEncoding
  public init(
    JSONReadingOptions: JSONSerialization.ReadingOptions =
      JSONSerialization.ReadingOptions(rawValue: 0),
    JSONWritingOptions: JSONSerialization.WritingOptions =
      JSONSerialization.WritingOptions(rawValue: 0),
    headers: [String: String] = [:],
    // random per defaults instance: a fixed boundary could occur inside the uploaded data
    multipartBoundary: String = "Just-\(UUID().uuidString)",
    credentialPersistence: URLCredential.Persistence = .forSession,
    encoding: String.Encoding = String.Encoding.utf8,
    cachePolicy: NSURLRequest.CachePolicy = .reloadIgnoringLocalCacheData,
    arrayEncoding: ArrayEncoding = .noBrackets)
  {
    self.JSONReadingOptions = JSONReadingOptions
    self.JSONWritingOptions = JSONWritingOptions
    self.headers = headers
    self.multipartBoundary = multipartBoundary
    self.encoding = encoding
    self.credentialPersistence = credentialPersistence
    self.cachePolicy = cachePolicy
    self.arrayEncoding = arrayEncoding
  }
}


public struct HTTPProgress: Sendable {
  public enum `Type`: Sendable {
    case upload
    case download
  }

  public let type: Type
  public let bytesProcessed: Int64
  public let bytesExpectedToProcess: Int64
  public var chunk: Data?
  /// Share of `bytesExpectedToProcess`. Size unknown (`bytesExpectedToProcess` is
  /// `NSURLSessionTransferSizeUnknown`, -1) or zero: 0 - check `bytesExpectedToProcess` for that, not `percent`.
  public var percent: Float {
    guard bytesExpectedToProcess > 0 else {
      return 0
    }
    return Float(bytesProcessed) / Float(bytesExpectedToProcess)
  }
}

let errorDomain = "net.justhttp.Just"

/// `Sendable`: the `async` request runs off the caller's actor (`@concurrent`) and uses the adaptor there.
public protocol JustAdaptor: Sendable {
  func request(
    _ method: HTTPMethod,
    url: URLComponentsConvertible,
    params: [String: Any],
    data: [String: Any],
    json: Any?,
    headers: [String: String],
    files: [String: HTTPFile],
    auth: Credentials?,
    cookies: [String: String],
    redirects: Bool,
    timeout: Double?,
    urlQuery: String?,
    requestBody: Data?,
    asyncProgressHandler: TaskProgressHandler?,
    asyncCompletionHandler: TaskCompletionHandler?
    ) -> HTTPResult
    
    /// Off the caller's actor: building the request (multipart body, reading `.url` files) is synchronous. Parameters
    /// are `Sendable` - checked by the compiler, unlike `[String: Any]` of the synchronous API.
    @concurrent
    func request(
        _ method: HTTPMethod,
        url: URLComponentsConvertible,
        params: [String: any Sendable],
        data: [String: any Sendable],
        json: (any Sendable)?,
        headers: [String: String],
        files: [String: HTTPFile],
        auth: Credentials?,
        cookies: [String: String],
        redirects allowRedirects: Bool,
        timeout: Double?,
        urlQuery: String?,
        requestBody: Data?,
        asyncProgressHandler: TaskProgressHandler?
    ) async throws -> sending HTTPResult

  init(session: URLSession?, defaults: JustSessionDefaults?)
}

public struct JustOf<Adaptor: JustAdaptor>: Sendable {
  let adaptor: Adaptor
  public init(session: URLSession? = nil,
              defaults: JustSessionDefaults? = nil)
  {
    adaptor = Adaptor(session: session, defaults: defaults)
  }
}

extension JustOf where Adaptor == HTTP {
  /// See `HTTP.invalidate(cancellingTasks:)`: opt-in release of the session of a short-lived client.
  public func invalidate(cancellingTasks: Bool = false) {
    adaptor.invalidate(cancellingTasks: cancellingTasks)
  }
}

extension JustOf {

  @discardableResult
  public func request(
    _ method: HTTPMethod,
    url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {
    return adaptor.request(
      method,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func delete(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .delete,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func get(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .get,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func head(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .head,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func options(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {
    return adaptor.request(
      .options,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func patch(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .patch,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func post(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .post,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }

  @discardableResult
  public func put(
    _ url: URLComponentsConvertible,
    params: [String: Any] = [:],
    data: [String: Any] = [:],
    json: Any? = nil,
    headers: [String: String] = [:],
    files: [String: HTTPFile] = [:],
    auth: (String, String)? = nil,
    cookies: [String: String] = [:],
    allowRedirects: Bool = true,
    timeout: Double? = nil,
    urlQuery: String? = nil,
    requestBody: Data? = nil,
    asyncProgressHandler: (TaskProgressHandler)? = nil,
    asyncCompletionHandler: TaskCompletionHandler? = nil
    ) -> HTTPResult {

    return adaptor.request(
      .put,
      url: url,
      params: params,
      data: data,
      json: json,
      headers: headers,
      files: files,
      auth: auth,
      cookies: cookies,
      redirects: allowRedirects,
      timeout: timeout,
      urlQuery: urlQuery,
      requestBody: requestBody,
      asyncProgressHandler: asyncProgressHandler,
      asyncCompletionHandler: asyncCompletionHandler
    )
  }
}

/// `@unchecked Sendable`: `session` is set once in `init` (its delegate is `self`, hence after `super.init`) and never
/// changes; task configurations are guarded by a lock (`Locked`).
public final class HTTP: NSObject, URLSessionDelegate, JustAdaptor, @unchecked Sendable {

  /// - Parameter session: its `configuration` is used (proxy, cookies, cache, timeouts, `protocolClasses`...). The
  ///   session itself is not: a session's delegate cannot be replaced, so its callbacks would never reach `HTTP` and
  ///   requests would never complete (as before 0.10.0).
  public init(session: URLSession? = nil,
    defaults: JustSessionDefaults? = nil)
  {
    self.defaults = defaults ?? JustSessionDefaults()
    super.init()
    self.session = URLSession(configuration: session?.configuration ?? URLSessionConfiguration.default,
      delegate: self, delegateQueue: nil)
  }

  /// Task configurations by `taskIdentifier`. Response data is appended in place (`withLock`); previously every chunk
  /// copied the whole accumulated response (O(n²) for large responses).
  let taskConfigs = Locked<[TaskID: TaskConfiguration]>([:])
  let defaults: JustSessionDefaults
  private(set) var session: URLSession!
  /// `invalidate` was called: new tasks are not created (a task on an invalidated session traps)
  let isInvalidated = Locked(false)
  let invalidURLError = NSError(
    domain: errorDomain,
    code: 0,
    userInfo: [NSLocalizedDescriptionKey: "[Just] URL is invalid"]
  )

  let invalidatedSessionError = NSError(
    domain: errorDomain,
    code: 2,
    userInfo: [NSLocalizedDescriptionKey: "[Just] The session is invalidated"]
  )

  /// Opt-in release of the session. A `URLSession` keeps a strong reference to its delegate (this `HTTP`) until it
  /// is invalidated: fine for a long-lived shared client such as `Just`, a leak when many short-lived clients are
  /// created - call this when done with one. Afterwards requests fail with `invalidatedSessionError`.
  /// - Parameter cancellingTasks: cancel running tasks (`invalidateAndCancel`) instead of letting them finish
  ///   (`finishTasksAndInvalidate`).
  public func invalidate(cancellingTasks: Bool = false) {
    let wasInvalidated = isInvalidated.withLock { isInvalidated in
      defer { isInvalidated = true }
      return isInvalidated
    }
    guard !wasInvalidated else {
      return
    }
    if cancellingTasks {
      session.invalidateAndCancel()
    } else {
      session.finishTasksAndInvalidate()
    }
  }

  let syncResultAccessError = NSError(
    domain: errorDomain,
    code: 1,
    userInfo: [
      NSLocalizedDescriptionKey:
        "[Just] You are accessing asynchronous result synchronously."
    ]
  )

  func queryComponents(_ key: String, _ value: Any) -> [(String, String)] {
    var components: [(String, String)] = []
    if let dictionary = value as? [String: Any] {
      for (nestedKey, value) in dictionary {
        components += queryComponents("\(key)[\(nestedKey)]", value)
      }
    } else if let array = value as? [Any] {
      for (index, value) in array.enumerated() {
        components += queryComponents(defaults.arrayEncoding.key(key, index: index), value)
      }
    } else {
      components.append((
        percentEncodeString(key),
        percentEncodeString("\(value)"))
      )
    }

    return components
  }

  func query(_ parameters: [String: Any]) -> String {
    var components: [(String, String)] = []
    for (key, value) in parameters.sorted(by: { $0.key < $1.key }) {
        components += self.queryComponents(key, value)
    }

    return (components.map { "\($0)=\($1)" }).joined(separator: "&")
  }

  /// Characters left unescaped in a query: `urlQueryAllowed` minus reserved ones. Built once, not per parameter.
  static let queryValueAllowed: CharacterSet = {
    var reserved = CharacterSet.urlQueryAllowed
    reserved.remove(charactersIn: ": #[]@!$&'()*+, ;=")
    return reserved
  }()

  /// `urlQuery` is already encoded: `%XX` escapes and reserved characters are kept; a `%` without two hex digits and
  /// characters not allowed in a query (spaces...) are encoded - otherwise `URLComponents.percentEncodedQuery` traps.
  static func encodeRawQuery(_ query: String) -> String {
    var escaped = ""
    var index = query.startIndex
    while index < query.endIndex {
      let character = query[index]
      if character == "%" {
        let digits = query[query.index(after: index)...].prefix(2)
        let isEscape = digits.count == 2 && digits.allSatisfy { $0.isASCII && $0.isHexDigit }
        escaped += isEscape ? "%" : "%25"
      } else {
        escaped.append(character)
      }
      index = query.index(after: index)
    }
    return escaped.addingPercentEncoding(withAllowedCharacters: rawQueryAllowed) ?? ""
  }

  static let rawQueryAllowed: CharacterSet = CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%"))

  func percentEncodeString(_ originalObject: Any) -> String {
    if originalObject is NSNull {
      return "null"
    } else {
      return String(describing: originalObject)
        .addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed) ?? ""
    }
  }


  func makeTask(_ request: URLRequest, configuration: TaskConfiguration)
    -> URLSessionDataTask?
  {
    let task = session.dataTask(with: request)
    taskConfigs.withLock { $0[task.taskIdentifier] = configuration }
    return task
  }

  /// Quoted value of a `Content-Disposition` header: `"`, CR and LF in a field / file name would break out of the
  /// header (injecting headers and body parts).
  func quotedHeaderValue(_ value: String) -> String {
    return value
      .replacingOccurrences(of: "\"", with: "%22")
      .replacingOccurrences(of: "\r", with: "%0D")
      .replacingOccurrences(of: "\n", with: "%0A")
  }

  /// Unquoted header value (MIME type): CR and LF removed - they would end the header line
  func headerLineValue(_ value: String) -> String {
    return value
      .replacingOccurrences(of: "\r", with: "")
      .replacingOccurrences(of: "\n", with: "")
  }

  func synthesizeMultipartBody(_ data: [String: Any], files: [String: HTTPFile])
    -> Data?
  {
    var body = Data()
    let boundary = "--\(self.defaults.multipartBoundary)\r\n"
      .data(using: defaults.encoding)!
    for (k, v) in data {
      let valueToSend: Any = v is NSNull ? "null" : v
      body.append(boundary)
      body.append("Content-Disposition: form-data; name=\"\(quotedHeaderValue(k))\"\r\n\r\n"
        .data(using: defaults.encoding)!)
      body.append("\(valueToSend)\r\n".data(using: defaults.encoding)!)
    }

    for (k, v) in files {
      body.append(boundary)
      var partContent: Data? = nil
      var partFilename: String? = nil
      var partMimetype: String? = nil
      switch v {
      case let .url(URL, mimetype):
        partFilename = URL.lastPathComponent
        if let URLContent = try? Data(contentsOf: URL) {
          partContent = URLContent
        }
        partMimetype = mimetype
      case let .text(filename, text, mimetype):
        partFilename = filename
        if let textData = text.data(using: defaults.encoding) {
          partContent = textData
        }
        partMimetype = mimetype
      case let .data(filename, data, mimetype):
        partFilename = filename
        partContent = data
        partMimetype = mimetype
      }
      if let content = partContent {
        let dispose: String
        if let filename = partFilename {
          dispose = "Content-Disposition: form-data; name=\"\(quotedHeaderValue(k))\"; filename=\"\(quotedHeaderValue(filename))\"\r\n"
        } else {
          dispose = "Content-Disposition: form-data; name=\"\(quotedHeaderValue(k))\"\r\n"
        }
        body.append(dispose.data(using: defaults.encoding)!)
        if let type = partMimetype {
          body.append(
            "Content-Type: \(headerLineValue(type))\r\n\r\n".data(using: defaults.encoding)!)
        } else {
          body.append("\r\n".data(using: defaults.encoding)!)
        }
        body.append(content)
        body.append("\r\n".data(using: defaults.encoding)!)
      }
    }

    if body.count > 0 {
      body.append("--\(self.defaults.multipartBoundary)--\r\n"
        .data(using: defaults.encoding)!)
    }

    return body
  }

  public func synthesizeRequest(
    _ method: HTTPMethod,
    url: URLComponentsConvertible,
    params: [String: Any],
    data: [String: Any],
    json: Any?,
    headers: CaseInsensitiveDictionary<String, String>,
    files: [String: HTTPFile],
    auth: Credentials?,
    timeout: Double?,
    urlQuery: String?,
    requestBody: Data?
    ) -> URLRequest? {
    if var urlComponents = url.urlComponents {
      // query: the URL's own one, then `urlQuery` (already encoded, kept as is; characters not allowed in a query
      // are encoded), then `params`. Previously `urlQuery` was ignored and `params` replaced the URL's query.
      let queryParts = [
        urlComponents.percentEncodedQuery,
        urlQuery.map(Self.encodeRawQuery),
        query(params),
      ]
      let queryString = queryParts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "&")

      if queryString.count > 0 {
        urlComponents.percentEncodedQuery = queryString
      }

      var finalHeaders = headers
      var contentType: String? = nil
      var body: Data?

      if let requestData = requestBody {
        body = requestData
      } else if files.count > 0 {
        body = synthesizeMultipartBody(data, files: files)
        let bound = self.defaults.multipartBoundary
        contentType = "multipart/form-data; boundary=\(bound)"
      } else {
        if let requestJSON = json {
          contentType = "application/json"
          body = try? JSONSerialization.data(withJSONObject: requestJSON,
            options: defaults.JSONWritingOptions)
        } else {
          if data.count > 0 {
            // assume user wants JSON if she is using this header
            if headers["content-type"]?.lowercased() == "application/json" {
              body = try? JSONSerialization.data(withJSONObject: data,
                options: defaults.JSONWritingOptions)
            } else {
              contentType = "application/x-www-form-urlencoded"
              body = query(data).data(using: defaults.encoding)
            }
          }
        }
      }

      if let contentTypeValue = contentType {
        finalHeaders["Content-Type"] = contentTypeValue
      }

      if let auth = auth,
        let utf8 = "\(auth.0):\(auth.1)".data(using: String.Encoding.utf8)
      {
        finalHeaders["Authorization"] = "Basic \(utf8.base64EncodedString())"
      }
      if let URL = urlComponents.url {
        var request = URLRequest(url: URL)
        request.cachePolicy = defaults.cachePolicy
        request.httpBody = body
        request.httpMethod = method.rawValue
        if let requestTimeout = timeout {
          request.timeoutInterval = requestTimeout
        }

        for (k, v) in defaults.headers {
          request.addValue(v, forHTTPHeaderField: k)
        }

        for (k, v) in finalHeaders {
          request.addValue(v, forHTTPHeaderField: k)
        }
        return request
      }

    }
    return nil
  }

  public func request(
    _ method: HTTPMethod,
    url: URLComponentsConvertible,
    params: [String: Any],
    data: [String: Any],
    json: Any?,
    headers: [String: String],
    files: [String: HTTPFile],
    auth: Credentials?,
    cookies: [String: String],
    redirects: Bool,
    timeout: Double?,
    urlQuery: String?,
    requestBody: Data?,
    asyncProgressHandler: TaskProgressHandler?,
    asyncCompletionHandler: TaskCompletionHandler?) -> HTTPResult {

    let isSynchronous = asyncCompletionHandler == nil
    let semaphore = DispatchSemaphore(value: 0)
    let requestResult: HTTPResult = HTTPResult(data: nil, response: nil,
      error: syncResultAccessError, task: nil)
    // synchronous request: the result comes from the delegate queue; after a timeout it may be read while the
    // delegate writes it - hence the lock
    let syncResult = SyncResult()

    let caseInsensitiveHeaders = CaseInsensitiveDictionary<String, String>(
      dictionary: headers)
    guard let request = synthesizeRequest(method, url: url,
      params: params, data: data, json: json, headers: caseInsensitiveHeaders,
      files: files, auth: auth, timeout: timeout, urlQuery: urlQuery,
      requestBody: requestBody) else
    {
      if let handler = asyncCompletionHandler {
        handler(HTTPResult(data: nil, response: nil, error: invalidURLError, task: nil))
      }
      return HTTPResult(data: nil, response: nil, error: invalidURLError, task: nil)
    }
    addCookies(request.url!, newCookies: cookies)
    let config = TaskConfiguration(
      credential: auth,
      redirects: redirects,
      originalRequest: request,
      data: Data(),
      progressHandler: asyncProgressHandler)
    { result in
      if let handler = asyncCompletionHandler {
        handler(result)
      } else {
        syncResult.store(result)
        semaphore.signal()
      }
    }

    // checked and created under one lock: `invalidate` cannot slip in between
    guard let task = isInvalidated.withLock({ $0 ? nil : makeTask(request, configuration: config) }) else {
      if let handler = asyncCompletionHandler {
        handler(HTTPResult(data: nil, response: nil, error: invalidatedSessionError, task: nil))
      }
      return HTTPResult(data: nil, response: nil, error: invalidatedSessionError, task: nil)
    }
    requestResult.task = task
    task.resume()

    if isSynchronous {
      let timeout = timeout.flatMap { DispatchTime.now() + $0 }
        ?? DispatchTime.distantFuture
      if semaphore.wait(timeout: timeout) == .timedOut {
          task.cancel()
      }
      return syncResult.take() ?? requestResult
    }
    return requestResult
  }

  func addCookies(_ URL: Foundation.URL, newCookies: [String: String]) {
    for (k, v) in newCookies {
      if let cookie = HTTPCookie(properties: [
          HTTPCookiePropertyKey.name: k,
          HTTPCookiePropertyKey.value: v,
          HTTPCookiePropertyKey.originURL: URL,
          HTTPCookiePropertyKey.path: "/"
        ])
      {
        session.configuration.httpCookieStorage?.setCookie(cookie)
      }
    }
  }
}

extension HTTP: URLSessionTaskDelegate, URLSessionDataDelegate {
  public func urlSession(_ session: URLSession, task: URLSessionTask,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition,
      URLCredential?) -> Void)
    {
    // username / password only for HTTP authentication, not for server trust or proxy challenges
    let httpAuthMethods = [
      NSURLAuthenticationMethodHTTPBasic,
      NSURLAuthenticationMethodHTTPDigest,
      NSURLAuthenticationMethodDefault,
    ]
    if httpAuthMethods.contains(challenge.protectionSpace.authenticationMethod),
       challenge.previousFailureCount == 0,
       let credential = taskConfigs.withLock({ $0[task.taskIdentifier]?.credential })
    {
      completionHandler(.useCredential, URLCredential(
        user: credential.0,
        password: credential.1,
        persistence: self.defaults.credentialPersistence
      ))
      return
    }
    // Server trust and everything else: default system handling. Previously a `serverTrust` challenge was answered
    // with `.useCredential` and an unevaluated trust, accepting any certificate (MITM).
    completionHandler(.performDefaultHandling, nil)
  }

  public func urlSession(_ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void)
  {
    if let allowRedirects = taskConfigs.withLock({ $0[task.taskIdentifier]?.redirects }) {
      if !allowRedirects {
        completionHandler(nil)
        return
      }
      completionHandler(request)
    } else {
      completionHandler(request)
    }
  }

  public func urlSession(_ session: URLSession, task: URLSessionTask,
    didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
    totalBytesExpectedToSend: Int64)
  {
    if let handler = taskConfigs.withLock({ $0[task.taskIdentifier]?.progressHandler }) {
      handler(
        HTTPProgress(
          type: .upload,
          bytesProcessed: totalBytesSent,
          bytesExpectedToProcess: totalBytesExpectedToSend,
          chunk: nil
        )
      )
    }
  }

  public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
    didReceive data: Data)
  {
    if let handler = taskConfigs.withLock({ $0[dataTask.taskIdentifier]?.progressHandler }) {
      handler(
        HTTPProgress(
          type: .download,
          bytesProcessed: dataTask.countOfBytesReceived,
          bytesExpectedToProcess: dataTask.countOfBytesExpectedToReceive,
          chunk: data
        )
      )
    }
    // in place, without copying the accumulated response
    taskConfigs.withLock { $0[dataTask.taskIdentifier]?.data.append(data) }
  }

  public func urlSession(_ session: URLSession, task: URLSessionTask,
    didCompleteWithError error: Error?)
  {
    if let config = taskConfigs.withLock({ $0.removeValue(forKey: task.taskIdentifier) }),
       let handler = config.completionHandler
    {
      let result = HTTPResult(
        data: config.data,
        response: task.response,
        error: error,
        task: task
      )
      result.JSONReadingOptions = self.defaults.JSONReadingOptions
      result.encoding = self.defaults.encoding
      handler(result)
    }
  }
}

/// Result of a synchronous request: stored by the delegate queue, taken by the waiting thread (after the signal, or
/// after a timeout while the delegate may write concurrently). `@unchecked`: all state is guarded by `lock`; the
/// `HTTPResult` is handed over (`sending`) and not touched by the delegate afterwards.
final class SyncResult: @unchecked Sendable {
  private let lock = NSLock()
  private var result: HTTPResult?

  func store(_ result: sending HTTPResult) {
    lock.lock()
    defer { lock.unlock() }
    self.result = result
  }

  func take() -> HTTPResult? {
    lock.lock()
    defer { lock.unlock() }
    return result.take()
  }
}

/// Value guarded by a lock, used like `Mutex` (which needs iOS 18 / macOS 15 - above the package's minimum).
/// `withLock` mutates the value in place. `@unchecked`: the value is only accessed under `lock`.
final class Locked<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Value

  init(_ value: Value) {
    self.value = value
  }

  func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
    lock.lock()
    defer { lock.unlock() }
    return try body(&value)
  }
}

public let Just = JustOf<HTTP>()
