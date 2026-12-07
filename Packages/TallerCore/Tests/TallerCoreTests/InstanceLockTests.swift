import Foundation
import Testing
@testable import TallerCore

@Suite struct InstanceLockTests {
    private func lockURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("taller.lock")
    }

    @Test func segundoAcquireFallaMientrasElPrimeroVive() throws {
        let url = lockURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let first = try #require(InstanceLock.acquire(at: url))
        #expect(InstanceLock.acquire(at: url) == nil)
        withExtendedLifetime(first) {}
    }

    @Test func alLiberarseSePuedeVolverACoger() throws {
        let url = lockURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var first = InstanceLock.acquire(at: url)
        #expect(first != nil)
        first = nil
        #expect(InstanceLock.acquire(at: url) != nil)
    }
}
