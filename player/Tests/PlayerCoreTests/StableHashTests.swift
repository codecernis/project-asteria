import Testing

@testable import PlayerCore

// Swift's own hashValue changes every launch, which would recolour every generated cover.
@Test func stableHashIsTheSameEveryRun() {
    #expect(stableHash("") == 0xcbf2_9ce4_8422_2325)
    #expect(stableHash("a") == 0xaf63_dc4c_8601_ec8c)
    #expect(stableHash("lord-of-the-mysteries-b6587d") == stableHash("lord-of-the-mysteries-b6587d"))
    #expect(stableHash("a") != stableHash("b"))
}
