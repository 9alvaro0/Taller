import AppKit
import Foundation
import os
import TallerCore
import UserNotifications

/// Avisos del sistema cuando una sesión espera o termina. El permiso se pide la primera
/// vez que haría falta notificar. Al pulsar un aviso se activa la app y se abre esa sesión.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let enabledKey = "notificationsEnabled"
    private static let sessionKey = "sessionID"
    private static let log = Logger(subsystem: "local.taller.app", category: "Notifier")

    /// Se llama al pulsar un aviso para seleccionar la sesión.
    var onOpenSession: ((UUID) -> Void)?

    override init() {
        super.init()
        // Pronto, para que los clics funcionen también al relanzar la app desde un aviso.
        UNUserNotificationCenter.current().delegate = self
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
        switch kind {
        case .waiting(let message): content.body = message
        case .finished: content.body = "Ha terminado"
        }
        content.sound = .default
        content.userInfo = [Self.sessionKey: session.id.uuidString]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)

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
            } catch {
                Self.log.error("No se pudo enviar la notificación: \(error.localizedDescription, privacy: .public)")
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
        let raw = response.notification.request.content.userInfo["sessionID"] as? String
        guard let raw, let id = UUID(uuidString: raw) else { return }
        await MainActor.run {
            NSApp.activate(ignoringOtherApps: true)
            self.onOpenSession?(id)
        }
    }
}
