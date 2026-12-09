/// Texto de la versión instalada que se enseña en Ajustes.
public enum AppVersion {
    /// `short` es `CFBundleShortVersionString` y `build`, `CFBundleVersion`.
    public static func text(short: String?, build: String?) -> String {
        guard let short, !short.isEmpty else { return "Versión desconocida" }
        guard let build, !build.isEmpty else { return "Versión \(short)" }
        return "Versión \(short) (\(build))"
    }
}
