import AppKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Notifier.enabledKey) private var notificationsEnabled = true
    @AppStorage(AppModel.resumeKey) private var resumeOnReopen = true
    @AppStorage(TerminalSession.optionAsMetaKey) private var optionAsMeta = false
    @AppStorage(Theme.appearanceKey) private var appearance = Theme.Appearance.dark.rawValue
    @AppStorage(TerminalSession.fontSizeKey) private var fontSize = Double(TerminalSession.defaultFontSize)

    var body: some View {
        Form {
            Section {
                Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
                Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
                Toggle("Usar ⌥ como Meta", isOn: $optionAsMeta)
            }

            Section {
                Picker("Apariencia", selection: $appearance) {
                    ForEach(Theme.Appearance.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                Stepper(value: $fontSize, in: Double(TerminalSession.fontSizeRange.lowerBound)...Double(TerminalSession.fontSizeRange.upperBound), step: 1) {
                    LabeledContent("Tamaño del texto", value: fontSize.formatted(.number.precision(.fractionLength(0...1))) + " pt")
                }
            } footer: {
                Text("También con ⌘+, ⌘− y ⌘0. En apariencia clara, `/theme` dentro de Claude Code elige sus colores.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Registro de errores") {
                    Button("Mostrar en Finder") {
                        let url = AppLog.file.url
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } else {
                            NSWorkspace.shared.open(url.deletingLastPathComponent())
                        }
                    }
                }
            } footer: {
                Text("Solo en este Mac, en Application Support/Taller/taller.log.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
