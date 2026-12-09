import Testing
@testable import TallerCore

@Suite struct AppVersionTests {
    @Test func versionConBuild() {
        #expect(AppVersion.text(short: "1.8", build: "8") == "Versión 1.8 (8)")
    }

    @Test func versionSinBuild() {
        #expect(AppVersion.text(short: "1.8", build: nil) == "Versión 1.8")
    }

    @Test func sinVersion() {
        #expect(AppVersion.text(short: nil, build: nil) == "Versión desconocida")
    }
}
