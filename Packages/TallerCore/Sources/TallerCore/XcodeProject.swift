import Foundation

/// Proyecto de Xcode que abre el botón "Abrir en Xcode".
public enum XcodeProject {
    /// Entre los nombres de la raíz del repo, el primer `.xcworkspace` (por orden
    /// alfabético) o, si no hay, el primer `.xcodeproj`. `nil` si no hay ninguno.
    public static func pick(from names: [String]) -> String? {
        let sorted = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return sorted.first { $0.hasSuffix(".xcworkspace") }
            ?? sorted.first { $0.hasSuffix(".xcodeproj") }
    }

    /// Busca en la raíz de `folder` (sin recorrer subcarpetas).
    public static func find(in folder: URL) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return pick(from: names).map { folder.appendingPathComponent($0) }
    }
}
