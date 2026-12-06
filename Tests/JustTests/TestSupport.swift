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
