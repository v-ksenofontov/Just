//
//  JustAsyncTests.swift
//  JustTests
//
//  Created by Vyacheslav Ksenofontov on 31.10.2021.
//  Copyright © 2021 JustHTTP. All rights reserved.
//

import Foundation
import Testing
import Just

/// Cancellation and timing - `JustStubTests` (no network; fakeresponder.com is no longer reliable)
@Suite(.tags(.network), .requiresNetwork, .oneNetworkTestAtATime)
struct JustAsyncTests {

    @Test func `Send simple query string with GET`() async throws {
        let r = try await Just.get("http://httpbin.org/get", params: ["a": 1])
        let jsonData = try #require(r.json as? [String: Any])
        let args = try #require(jsonData["args"] as? [String: String])
        #expect(args == ["a": "1"])
    }
}
