import AppKit
import SwiftUI
import TallerCore

struct SettingsView: View {
    @AppStorage(Notifier.enabledKey) private var notificationsEnabled = true
    @AppStorage(AppModel.resumeKey) private var resumeOnReopen = true
    @AppStorage(TerminalSession.optionAsMetaKey) private var optionAsMeta = false
    @AppStorage(Theme.appearanceKey) private var appearance = Theme.Appearance.dark.rawValue
    @AppStorage(TerminalSession.fontSizeKey) private var fontSize = Double(TerminalSession.defaultFontSize)
    @AppStorage(SessionModel.contextWindowKey) private var contextWindow = ContextGauge.standardWindow
    @AppStorage(QuickPrompts.key) private var quickPrompts = ""
    @AppStorage(TallerApp.menuBarIconKey) private var showMenuBarIcon = true

    var body: some View {
        Form {
            Section {
                Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
                Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
                Toggle("Usar ⌥ como Meta", isOn: $optionAsMeta)
                Toggle("Mostrar icono en la barra de menús", isOn: $showMenuBarIcon)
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
                Picker("Ventana de contexto", selection: $contextWindow) {
                    Text("200k tokens").tag(ContextGauge.standardWindow)
                    Text("1M tokens").tag(ContextGauge.extendedWindow)
                }
            } footer: {
                Text("El % de contexto se calcula como en la statusline de Claude Code: sobre su autoCompactWindow (de ~/.claude/settings.json, solo lectura). Esta ventana solo se usa si no está configurado. Avisa en amarillo al 50 %, en naranja al 70 % y en rojo al 85 %.")
                    .foregroundStyle(.secondary)
            }

            Section {
                TextEditor(text: $quickPrompts)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 80)
            } header: {
                Text("Prompts rápidos")
            } footer: {
                Text("Uno por línea. Aparecen en ⌘K para enviarlos a la sesión con foco, junto a /compact, /clear y /cost.")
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
