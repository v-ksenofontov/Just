//
//  CaseInsensitiveDictionaryTests.swift
//  Just
//
//  Created by Daniel Duan on 6/16/16.
//  Copyright © 2016 JustHTTP. All rights reserved.
//

import Testing
import Just

struct CaseInsensitiveDictionaryTests {
    @Test func `Init with dictionary literal`() {
        let d: CaseInsensitiveDictionary = ["a": 1]
        #expect(d["a"] != nil)
    }

    @Test func `Init with dictionary`() {
        let d = CaseInsensitiveDictionary(dictionary: ["a": 1])
        #expect(d["a"] == 1)
    }

    @Test func `Inserting new value via subscript`() {
        var d: CaseInsensitiveDictionary<String, Int> = [:]
        #expect(d["a"] == nil)
        d["a"] = 1
        #expect(d["a"] == 1)
    }

    @Test func `Retain all values from init after mutation`() {
        var d = CaseInsensitiveDictionary(dictionary: ["a": 1])
        #expect(d["a"] == 1)
        d["b"] = 2
        #expect(d["a"] == 1)
        #expect(d["b"] == 2)
    }

    @Test func `Retain all values from literal after mutation`() {
        var d: CaseInsensitiveDictionary = ["a": 1]
        #expect(d["a"] == 1)
        d["b"] = 2
        #expect(d["a"] == 1)
        #expect(d["b"] == 2)
    }

    @Test func `Mutating copy does not mutate the original`() {
        let d0: CaseInsensitiveDictionary = ["a": 1]
        var d1 = d0
        d1["a"] = 2
        #expect(d0["a"] == 1)
        #expect(d1["a"] == 2)
    }

    @Test func `Mutating original does not mutate the copy`() {
        var d0: CaseInsensitiveDictionary = ["a": 1]
        let d1 = d0
        d0["a"] = 2
        #expect(d0["a"] == 2)
        #expect(d1["a"] == 1)
    }

    @Test func `Value cases are kept`() {
        let d: CaseInsensitiveDictionary = ["a": "aAaA", "b": "bbBb"]
        #expect(d["a"] == "aAaA")
        #expect(d["b"] == "bbBb")
    }

    @Test(arguments: ["aAaA", "aaaa", "AAAA", "AaAa"])
    func `Case insensitivity for keys`(key: String) {
        let d: CaseInsensitiveDictionary = ["aAaA": "a"]
        #expect(d[key] == "a")
    }
}
