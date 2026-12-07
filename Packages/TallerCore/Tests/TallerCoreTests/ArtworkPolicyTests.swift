import Foundation
import Testing
@testable import TallerCore

@Suite struct ArtworkPolicyTests {
    private func allows(_ s: String) -> Bool {
        guard let url = URL(string: s) else { return false }
        return ArtworkPolicy.allows(url)
    }

    @Test func permiteImagenesDeSpotify() {
        #expect(allows("https://i.scdn.co/image/ab67"))
        #expect(allows("https://mosaic.scdn.co/640/x"))
        #expect(allows("https://I.SCDN.CO/image/x"))
        #expect(allows("https://i.scdn.co:443/image/x"))
    }

    @Test func rechazaOtrosHostsYFormas() {
        #expect(!allows("http://i.scdn.co/x"))
        #expect(!allows("https://scdn.co.evil.com/x"))
        #expect(!allows("https://evilscdn.co/x"))
        #expect(!allows("https://i.scdn.co:8443/x"))
        #expect(!allows("https://user:pw@i.scdn.co/x"))
        #expect(!allows("https://user@i.scdn.co/x"))
        #expect(!allows("https://1.2.3.4/x"))
        #expect(!allows("file:///tmp/x"))
        #expect(!allows("https://i.scdn.co./x"))
    }

    @Test func tamanoMaximo() {
        #expect(ArtworkPolicy.maxBytes == 2 * 1024 * 1024)
    }
}
