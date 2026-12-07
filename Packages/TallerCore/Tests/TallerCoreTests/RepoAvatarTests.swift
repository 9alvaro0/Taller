import Testing
@testable import TallerCore

@Suite struct RepoAvatarTests {
    @Test func iniciales() {
        #expect(RepoAvatar.initials("bandeja-front-ios") == "BF")
        #expect(RepoAvatar.initials("MundoTiendas") == "MT")
        #expect(RepoAvatar.initials("ACME2") == "AC")
        #expect(RepoAvatar.initials("x") == "X")
    }

    @Test func paletaEstableYAcotada() {
        for name in ["ACME2", "bandeja-front-ios", "x", ""] {
            let i = RepoAvatar.paletteIndex(name)
            #expect(i == RepoAvatar.paletteIndex(name))
            #expect((0..<6).contains(i))
        }
    }

    @Test func paletaFijaParaAcme2() {
        // FNV-1a 32 bits de "ACME2" = 3127899623; 3127899623 % 6 = 5
        #expect(RepoAvatar.paletteIndex("ACME2") == 5)
    }
}
