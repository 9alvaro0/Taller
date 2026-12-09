import Foundation
import Testing
@testable import TallerCore

@Suite struct UpdateKeyTests {
    @Test func claveDe32BytesEsValida() {
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        #expect(UpdateKey.isUsable(key))
    }

    @Test func claveVaciaNoVale() {
        #expect(!UpdateKey.isUsable(""))
    }

    @Test func sinClaveNoVale() {
        #expect(!UpdateKey.isUsable(nil))
    }

    @Test func claveQueNoEsBase64De32BytesNoVale() {
        #expect(!UpdateKey.isUsable("no es una clave"))
        #expect(!UpdateKey.isUsable(Data(repeating: 7, count: 16).base64EncodedString()))
    }
}
