import AppKit
import Foundation
import TallerCore
import UserNotifications

/// Avisos del sistema cuando una sesión espera o termina. El permiso se pide la primera
/// vez que haría falta notificar. Al pulsar un aviso se activa la app y se abre esa sesión.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let enabledKey = "notificationsEnabled"
    private static let sessionKey = "sessionID"
    private static let permissionKey = "permissionID"
    /// Avisos de permiso: llevan los botones Permitir y Denegar.
    private static let permissionCategory = "permiso"
    private static let allowAction = "permitir"
    private static let denyAction = "denegar"

    /// Se llama al pulsar un aviso para seleccionar la sesión.
    var onOpenSession: ((UUID) -> Void)?
    /// Ids de avisos de permiso ya retirados (crece poco: uno por permiso respondido).
    private var withdrawn: Set<String> = []
    /// Se llama al pulsar Permitir o Denegar en un aviso de permiso: sesión y petición.
    var onAnswerPermission: ((PermissionAnswer, UUID, UUID) -> Void)?

    override init() {
        super.init()
        // Pronto, para que los clics funcionen también al relanzar la app desde un aviso.
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // Sin `.foreground`: responder no trae la ventana delante.
        let allow = UNNotificationAction(identifier: Self.allowAction, title: "Permitir", options: [])
        let deny = UNNotificationAction(identifier: Self.denyAction, title: "Denegar", options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.permissionCategory, actions: [allow, deny], intentIdentifiers: []),
        ])
    }

    /// Quita el aviso de un permiso que ya no está pendiente.
    func withdrawPermission(_ requestID: UUID) {
        // Si su aviso aún se está publicando (va en un Task), se quita al terminar.
        withdrawn.insert(requestID.uuidString)
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [requestID.uuidString])
        center.removePendingNotificationRequests(withIdentifiers: [requestID.uuidString])
    }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    func notifyIfNeeded(
        session: SessionModel,
        old: SessionStatus,
        new: SessionStatus,
        appIsActive: Bool,
        isVisible: Bool
    ) {
        guard let kind = NotificationRule.shouldNotify(
            old: old, new: new, appIsActive: appIsActive, isVisible: isVisible, enabled: Self.isEnabled
        ) else { return }

        let content = UNMutableNotificationContent()
        content.title = session.displayName
        var identifier = UUID().uuidString
        content.userInfo = [Self.sessionKey: session.id.uuidString]
        switch kind {
        case .waiting(let message):
            content.body = message
            if let permission = session.pendingPermission {
                // Con el id de la petición: así se retira al contestarla y sus botones no
                // responden a otra que llegue después.
                identifier = permission.id.uuidString
                content.body = "Pide permiso: \(permission.summary)"
                content.categoryIdentifier = Self.permissionCategory
                content.userInfo[Self.permissionKey] = permission.id.uuidString
            }
        case .finished:
            content.body = "Ha terminado"
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)

        Task {
            let center = UNUserNotificationCenter.current()
            do {
                let settings = await center.notificationSettings()
                if settings.authorizationStatus == .notDetermined {
                    guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
                } else if settings.authorizationStatus == .denied {
                    return
                }
                try await center.add(request)
                // El permiso se contestó mientras se publicaba: no se deja un aviso huérfano.
                if withdrawn.contains(request.identifier) {
                    center.removeDeliveredNotifications(withIdentifiers: [request.identifier])
                }
            } catch {
                AppLog.error("No se pudo enviar la notificación: \(error.localizedDescription)", category: "Notifier")
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // La app puede estar activa con la sesión no visible: se muestra igualmente.
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let raw = info["sessionID"] as? String
        guard let raw, let id = UUID(uuidString: raw) else { return }
        let answer: PermissionAnswer? = switch response.actionIdentifier {
        case "permitir": .allow
        case "denegar": .deny
        default: nil
        }
        if let answer {
            guard let rawRequest = info["permissionID"] as? String,
                  let requestID = UUID(uuidString: rawRequest) else { return }
            await MainActor.run { self.onAnswerPermission?(answer, id, requestID) }
            return
        }
        await MainActor.run {
            NSApp.activate()
            self.onOpenSession?(id)
        }
    }
}
