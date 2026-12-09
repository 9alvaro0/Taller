import Foundation

/// Clave pública EdDSA de las actualizaciones (`SUPublicEDKey` del Info.plist).
public enum UpdateKey {
    /// Una clave válida son 32 bytes en base64. Con una vacía o rota Sparkle no arranca y lo dice
    /// con un aviso modal en cada apertura: mejor no arrancarlo (una compilación sin clave).
    public static func isUsable(_ key: String?) -> Bool {
        guard let key, let data = Data(base64Encoded: key) else { return false }
        return data.count == 32
    }
}
