import SwiftUI

struct SettingsView: View {
    @AppStorage(Notifier.enabledKey) private var notificationsEnabled = true
    @AppStorage(AppModel.resumeKey) private var resumeOnReopen = true
    @AppStorage(TerminalSession.optionAsMetaKey) private var optionAsMeta = false

    var body: some View {
        Form {
            Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
            Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
            Toggle("Usar ⌥ como Meta", isOn: $optionAsMeta)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
