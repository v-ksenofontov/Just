<img src="https://raw.githubusercontent.com/dduan/Just/master/Docs/IconMasked.png" width="280" height="280">

Just is a client-side HTTP library inspired by [python-requests][] - HTTP for Humans.

[python-requests]: http://python-requests.org "python-requests"

# Features

Just lets you to the following effortlessly:

- URL queries
- custom headers
- form (`x-www-form-encoded`) / JSON HTTP body
- redirect control
- multipart file upload along with form values.
- basic/digest authentication
- cookies
- timeouts
- synchronous / asynchronous requests
- upload / download progress tracking for asynchronous requests
- link headers
- friendly accessible results

# Use

The simplest request with Just looks like this:

```swift
//  A simple get request
Just.get("http://httpbin.org/get")
```

The next example shows how to upload a file along with some data:

```swift
//  talk to registration end point
let r = Just.post(
    "http://justiceleauge.org/member/register",
    data: ["username": "barryallen", "password":"ReverseF1ashSucks"],
    files: ["profile_photo": .url(URL(fileURLWithPath: "flash.jpeg"), nil)]
)

if r.ok { /* success! */ }
```

Here's the same example done asynchronously:

```swift
//  talk to registration end point
Just.post(
    "http://justiceleauge.org/member/register",
    data: ["username": "barryallen", "password":"ReverseF1ashSucks"],
    files: ["profile_photo": .url(URL(fileURLWithPath: "flash.jpeg"), nil)],
    asyncCompletionHandler: { r in
        if r.ok { /* success! */ }
    }
)

```

Use Swift Concurrency. The request is built and sent off the caller's actor, so awaiting it from the main actor
does not block the UI:

```swift
let r = try await Just.get("http://httpbin.org/get", params: ["a": 1])
```

Decode a response:

```swift
struct Repo: Decodable, Sendable {
    let name: String
}

func loadRepos() async throws -> [Repo] {
    let r = try await Just.get("https://api.github.com/users/dduan/repos", params: ["per_page": 10])
    guard r.ok, let data = r.content else {
        throw URLError(.badServerResponse)
    }
    return try JSONDecoder().decode([Repo].self, from: data)
}
```

Upload with progress - the handler is `@Sendable` and runs on the session's queue, hop to your actor to update state:

```swift
@MainActor @Observable
final class UploadModel {
    var progress: Float = 0

    func upload(_ photo: URL) async throws -> Bool {
        let r = try await Just.post(
            "https://httpbin.org/post",
            files: ["photo": .url(photo, "image/jpeg")],
            asyncProgressHandler: { [weak self] p in
                guard p.type == .upload else { return }
                Task { @MainActor in self?.progress = p.percent }
            }
        )
        return r.ok
    }
}
```

Requests in parallel and cancellation - cancelling the `Task` cancels the request (`URLError.cancelled` in `error`):

```swift
async let tags = Just.get("https://httpbin.org/get", params: ["ids": [1, 2, 3]]) // ?ids=1&ids=2&ids=3
async let found = Just.get("https://httpbin.org/get", params: ["q": "lamp"])
let (tagsResult, foundResult) = try await (tags, found)

let task = Task { try await Just.get("https://httpbin.org/delay/10").error }
task.cancel()
let isCancelled = (try await task.value as? URLError)?.code == .cancelled // true
```

Read *Getting Started* [on the web][starting link] or
[in this playground][starting playground] to learn more!

[starting playground]: https://github.com/dduan/Just/blob/master/Docs/QuickStart.zip?raw=true
[starting link]: https://JustHTTP.github.io

#  Install

Requirements: Swift 6.4 (Xcode 27), iOS 15 / macOS 12 / tvOS 15 / watchOS 9 / visionOS 1.

## Swift Package Manager

Add the following to your `dependencies`:

```swift
.package(url: "https://github.com/v-ksenofontov/Just.git", from: "0.11.0")
```

… and `"Just"` to your target dependencies. In Xcode: *File → Add Package Dependencies…* with the same URL.

CocoaPods, Carthage and the Xcode project are no longer supported (since 0.10.0) - Swift Package Manager only.

## Concurrency

- The package is built in the Swift 6 language mode with `NonisolatedNonsendingByDefault`. The `async` request of
  an adaptor is `@concurrent`: building it (multipart body, reading `.url` files) never runs on the caller's actor.
  Its `params` / `data` / `json` are `Sendable` (checked by the compiler); the synchronous API keeps `[String: Any]`.
- `asyncCompletionHandler` and `asyncProgressHandler` are `@Sendable`: they are called on the session's delegate
  queue. The completion handler receives the result as `sending`.
- Cancelling the `Task` of an `async` request cancels the underlying `URLSessionTask`.
- A `URLSession` keeps its delegate alive until it is invalidated. The shared `Just` lives for the whole app; if you
  create short-lived clients, release them with `invalidate()` (`JustOf<HTTP>` / `HTTP`).

## Arrays in a query and a form body

Arrays depend on the server. By default the key is repeated (`ids=1&ids=2`) - as OpenAPI (`form` + `explode`),
RFC 6570 and `URLSearchParams`, understood by every server. Choose another format per session:

```swift
let just = JustOf<HTTP>(defaults: JustSessionDefaults(arrayEncoding: .brackets))
just.get("https://example.com/items", params: ["ids": [1, 2]]) // ?ids[]=1&ids[]=2
```

| `ArrayEncoding` | Result | Servers |
|---|---|---|
| `.noBrackets` (default) | `ids=1&ids=2` | Go, Node (`URLSearchParams`, Express), Django / FastAPI, Spring, ASP.NET Core |
| `.brackets` | `ids[]=1&ids[]=2` | PHP / Laravel, Ruby on Rails, Express (`qs`) |
| `.indexInBrackets` | `ids[0]=1&ids[1]=2` | servers that expect indices |

## Migrating to 0.11.0

| Change | What to do |
|---|---|
| arrays in a query and a form body repeat the key (`ids=1&ids=2`), 0.10.0 and the fork before it sent `ids[]=1&ids[]=2` | PHP / Rails servers: `JustSessionDefaults(arrayEncoding: .brackets)` |

## Migrating to 0.10.0

| Change | What to do |
|---|---|
| Swift 6.4 tools, iOS 15 / macOS 12 / tvOS 15 / watchOS 9 / visionOS 1 | update Xcode / deployment targets |
| `Just-Static` / `Just-Dynamic` products removed | depend on `Just` (SwiftPM picks the linkage) |
| CocoaPods / Carthage / `Just.xcodeproj` removed | use Swift Package Manager |
| `asyncProgressHandler` and `asyncCompletionHandler` are `@Sendable` | in the Swift 6 language mode they cannot capture mutable state: hop to your actor (`Task { @MainActor in ... }`) or use a lock |
| `async` API: `params` / `data` are `[String: any Sendable]`, `json` is `(any Sendable)?`; `URLComponentsConvertible` is `Sendable` | literals work as is; values typed `[String: Any]` need a `Sendable` type (heterogeneous arrays: `[1, "b"] as [any Sendable]`) |
| `JustAdaptor` (custom adaptors) is `Sendable`; the `async` requirement is `@concurrent`, takes the `Sendable` parameters above and returns `sending HTTPResult`; `asyncCompletionHandler` is `TaskCompletionHandler?` | make the adaptor `Sendable`, update the signatures |
| server trust is evaluated by the system (was: any certificate accepted) | servers need a valid certificate; for a local debug server install and trust its certificate |
| `urlQuery` is used (was ignored); the URL's own query is kept when `params` are given (was replaced) | check requests that pass both a query in the URL and `params` |
| `session:` passed to `init` lends its `configuration`; the session itself is not used (its delegate cannot be replaced - requests never completed) | configure the session through `URLSessionConfiguration`; a delegate of your own is not called |
| multipart boundary is random by default | set `JustSessionDefaults.multipartBoundary` if you need a fixed one |
| `HTTPProgress.percent` is 0 when the size is unknown (was negative / NaN) | check `bytesExpectedToProcess` for an unknown size |


# Contribute

Pull requests are welcome. Here are some tips for code contributors:

Open `Package.swift` in Xcode or run `swift test` (`make test`). Tests use Swift Testing. Reproducible ones run
without the network: requests are answered by `StubURLProtocol` - `make test-offline` (`JUST_SKIP_NETWORK=1`).
Integration tests talk to httpbin.org (tag `network`).

The test for link headers relies on Github APIs, which has a low per-hour
limit: it runs only with the [environment variable][XcodeEnvVar] `GITHUB_TOKEN`
(set it in the Xcode scheme or before `swift test`). Learn more about
personal tokens [here][GithubToken].

HTML documentation pages are generated by literate programmin tool [docco][]

[docco]: http://jashkenas.github.io/docco/ "docco"
[GithubToken]: https://developer.github.com/v3/#increasing-the-unauthenticated-rate-limit-for-oauth-applications 
[XcodeEnvVar]: http://nshipster.com/launch-arguments-and-environment-variables/

# License

MIT, see [LICENSE.md](https://github.com/dduan/Just/blob/master/LICENSE.md).
