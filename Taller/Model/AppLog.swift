import Foundation
import os
import TallerCore

/// Errores de la app: van al registro unificado de macOS (Consola) y, además, a
/// `Application Support/Taller/taller.log`, que se puede abrir desde Ajustes. Solo local.
enum AppLog {
    static let file = FileLog(url: AppModel.defaultSupportURL().appendingPathComponent("taller.log"))

    static func error(_ message: String, category: String) {
        Logger(subsystem: "local.taller.app", category: category).error("\(message, privacy: .public)")
        file.write(message, category: category)
    }
}
