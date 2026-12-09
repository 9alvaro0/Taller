import Foundation
import Observation
import Sparkle
import TallerCore

/// Actualizaciones con Sparkle: comprueba sola el appcast de la última release de GitHub y avisa
/// con su ventana estándar. Nunca descarga ni instala sin que el usuario lo decida
/// (`SUAllowsAutomaticUpdates` es `NO`), porque reabrir Taller corta las sesiones en marcha.
@MainActor
@Observable
final class UpdaterModel {
    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Falso mientras Sparkle ya está comprobando o instalando.
    private(set) var canCheckForUpdates = false

    /// Comprobación periódica en segundo plano. Sparkle lo guarda en UserDefaults.
    var automaticallyChecks: Bool {
        didSet {
            guard automaticallyChecks != controller.updater.automaticallyChecksForUpdates else { return }
            controller.updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    init() {
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
        // Una compilación sin clave de firma no puede actualizarse: el menú queda deshabilitado.
        guard UpdateKey.isUsable(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String) else { return }
        controller.startUpdater()
        // Sparkle cambia esta propiedad siempre en el hilo principal.
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            MainActor.assumeIsolated { self?.canCheckForUpdates = value }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// "Versión 1.8 (8)", de las claves del bundle.
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        return AppVersion.text(
            short: info?["CFBundleShortVersionString"] as? String,
            build: info?["CFBundleVersion"] as? String
        )
    }
}
