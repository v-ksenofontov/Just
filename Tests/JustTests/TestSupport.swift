import Foundation
import Testing

extension Tag {
  /// Talks to httpbin.org, fakeresponder.com, GitHub API...
  @Tag static var network: Self
}

extension Trait where Self == ConditionTrait {
  /// Network tests are skipped with `JUST_SKIP_NETWORK=1` (`make test-offline`).
  static var requiresNetwork: Self {
    .enabled(
      if: ProcessInfo.processInfo.environment["JUST_SKIP_NETWORK"] == nil,
      "JUST_SKIP_NETWORK is set"
    )
  }
}

/// Network tests run one at a time: most of them are synchronous and block a thread of the shared pool while
/// waiting, and httpbin.org fails under a burst of parallel requests. Waiting for the turn does not block a thread.
struct OneNetworkTestAtATime: SuiteTrait, TestTrait, TestScoping {
  var isRecursive: Bool { true }

  func provideScope(
    for test: Test,
    testCase: Test.Case?,
    performing function: @Sendable () async throws -> Void
  ) async throws {
    await NetworkTurn.shared.acquire()
    do {
      try await function()
    } catch {
      await NetworkTurn.shared.release()
      throw error
    }
    await NetworkTurn.shared.release()
  }
}

extension Trait where Self == OneNetworkTestAtATime {
  static var oneNetworkTestAtATime: Self { OneNetworkTestAtATime() }
}

actor NetworkTurn {
  static let shared = NetworkTurn()

  private var isBusy = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    guard isBusy else {
      isBusy = true
      return
    }
    await withCheckedContinuation { waiting.append($0) }
  }

  func release() {
    if waiting.isEmpty {
      isBusy = false
    } else {
      waiting.removeFirst().resume()
    }
  }
}
