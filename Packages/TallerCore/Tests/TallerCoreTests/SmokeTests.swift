import Testing
@testable import TallerCore

@Suite struct SmokeTests {
    @Test func moduleLoads() {
        _ = TallerCore.self
    }
}
