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

    /// Quita el worktree de la sesión y, solo si git lo ha quitado, cierra la sesión. Si git se
    /// niega (cambios sin commitear, ficheros sin seguimiento, worktree bloqueado…), la sesión
    /// se queda abierta y se devuelve el motivo.
    func removeWorktree(_ id: UUID) async -> String? {
        guard let s = session(id), s.git?.isLinkedWorktree == true else { return "No es un worktree." }
        let path = s.record.path
        // Aviso previo con el estado recién pedido a git: `s.git` puede tener varios segundos y
        // no cuenta los ficheros sin seguimiento, que también impiden quitar el worktree.
        if case .files(_, let files) = await GitChanges.list(at: URL(fileURLWithPath: path, isDirectory: true)),
           let blocker = GitWorktree.removalBlocker(files) {
            return blocker
        }
        // Se quita con la sesión aún abierta (git puede aunque sus procesos tengan la carpeta
        // como directorio de trabajo) y se cierra solo si ha salido bien: un fallo, sea cual
        // sea, no se lleva la sesión por delante.
        switch await GitWorktree.remove(path: path) {
        case .success:
            close(id)
            return nil
        case .failure(let failure):
            AppLog.error("No se pudo quitar el worktree: \(failure.message)", category: "AppModel")
            return failure.message + "\nNo se ha eliminado el worktree; la sesión sigue abierta."
        }
    }
}
