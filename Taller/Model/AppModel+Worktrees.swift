import Foundation
import TallerCore

/// Crear y quitar worktrees de git con su sesión.
extension AppModel {
    /// Crea un worktree del repo de la sesión y abre una sesión en él. Devuelve el error de git
    /// para mostrarlo, o `nil` si fue bien.
    func createWorktree(from id: UUID, branch: String) async -> String? {
        guard let s = session(id) else { return "La sesión ya no existe." }
        switch await GitWorktree.create(repoPath: s.record.path, branch: branch) {
        case .success(let path):
            let newID = openFolder(URL(fileURLWithPath: path, isDirectory: true), remember: false)
            // Los mismos argumentos de Claude Code que el repo de origen.
            if let args = claudeArguments(for: id) {
                setClaudeArguments(args, for: newID)
            }
            return nil
        case .failure(let failure):
            AppLog.error("No se pudo crear el worktree: \(failure.message)", category: "AppModel")
            return failure.message
        }
    }

    /// Cierra la sesión y quita su worktree (git se niega si hay cambios sin commitear: entonces
    /// la sesión se queda abierta y se devuelve el motivo).
    func removeWorktree(_ id: UUID) async -> String? {
        guard let s = session(id), s.git?.isLinkedWorktree == true else { return "No es un worktree." }
        let path = s.record.path
        // Primero comprobar que git lo permite sin cerrar nada: `worktree remove` sin --force
        // falla con cambios sin commitear. Se cierran antes los procesos que lo usan.
        if let git = s.git, git.files > 0 {
            return "El worktree tiene cambios sin commitear. Haz commit o descártalos antes de eliminarlo."
        }
        close(id)
        switch await GitWorktree.remove(path: path) {
        case .success:
            return nil
        case .failure(let failure):
            AppLog.error("No se pudo quitar el worktree: \(failure.message)", category: "AppModel")
            return failure.message + "\nLa sesión se ha cerrado; la carpeta sigue en \(path)."
        }
    }
}
