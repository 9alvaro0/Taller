import SwiftUI

struct SettingsView: View {
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("resumeOnReopen") private var resumeOnReopen = true

    var body: some View {
        Form {
            Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
            Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
