import Foundation
import TallerCore

/// Responder a los permisos de Claude Code desde la barra lateral o el aviso del sistema, sin
/// ir a la terminal. Se escriben en ella las mismas teclas que pulsaría el usuario.
extension AppModel {
    /// Cambia el permiso pendiente de la sesión. Si había otro, retira su aviso: sus botones ya
    /// no harían nada.
    func setPendingPermission(_ s: SessionModel, _ new: PendingPermission?) {
        guard s.pendingPermission != new else { return }
        if let old = s.pendingPermission {
            notifier.withdrawPermission(old.id)
        }
        s.pendingPermission = new
    }

    /// Responde a la petición `requestID` de la sesión `id`. No hace nada si esa petición ya no
    /// es la pendiente (se contestó en la terminal, llegó otra o la sesión dejó de esperar).
    func answerPermission(_ answer: PermissionAnswer, requestID: UUID, in id: UUID) {
        guard let s = session(id), let terminal = s.terminal, !s.shellExited,
              PermissionAnswer.canAnswer(requestID: requestID, pending: s.pendingPermission, status: s.status)
        else { return }
        terminal.send(text: answer.keystrokes)
        s.answeredSinceToolStart = true
        // Como si se hubiera pulsado la tecla: deja de esperar y quita botones y aviso. El
        // siguiente evento real (PostToolUse, Stop…) pone el estado correcto.
        setStatus(s, s.status.keypress(now: Date()))
    }
}
