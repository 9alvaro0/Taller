import AppKit
import SwiftUI
import TallerCore

/// Ajustes en pestañas nativas (como Safari o Xcode): cada pestaña es un formulario corto
/// y la ventana se ajusta a su alto al cambiar de pestaña.
struct SettingsView: View {
    let player: PlayerModel
    @Bindable var updater: UpdaterModel

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            TerminalSettingsTab()
                .tabItem { Label("Terminal", systemImage: "terminal") }
            ClaudeSettingsTab()
                .tabItem { Label("Claude Code", systemImage: "text.bubble") }
            MusicSettingsTab(player: player)
                .tabItem { Label("Música", systemImage: "music.note") }
            AdvancedSettingsTab(updater: updater)
                .tabItem { Label("Avanzado", systemImage: "wrench.and.screwdriver") }
        }
    }
}

/// Formulario común a todas las pestañas: mismo ancho y alto ajustado al contenido.
private struct SettingsPane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .frame(width: 500)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Pie de sección corto y en gris.
private struct SettingsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @AppStorage(Notifier.enabledKey) private var notificationsEnabled = true
    @AppStorage(AppModel.resumeKey) private var resumeOnReopen = true
    @AppStorage(TallerApp.menuBarIconKey) private var showMenuBarIcon = true
    @AppStorage(ProjectFolders.rootKey) private var projectsRoot = ""

    var body: some View {
        SettingsPane {
            Section("Al usar Taller") {
                Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
                Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
                Toggle("Mostrar icono en la barra de menús", isOn: $showMenuBarIcon)
            }

            Section {
                let root = ProjectFolders.root(stored: projectsRoot)
                // Sin LabeledContent: el Form lo apila en vertical cuando la ruta no cabe junto a
                // la etiqueta. En un HStack propio la ruta ocupa lo que sobra y es lo único que se recorta.
                HStack(spacing: 8) {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                    Text(ProjectFolders.displayPath(root))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(root.path)
                    if !ProjectFolders.isDefaultRoot(root) {
                        Button("Restablecer") { projectsRoot = "" }
                            .fixedSize()
                            .help("Volver a \(ProjectFolders.displayPath(ProjectFolders.defaultRoot))")
                    }
                    Button("Elegir…") { chooseProjectsRoot(from: root) }
                        .fixedSize()
                }
            } header: {
                Text("Carpeta de proyectos")
            } footer: {
                SettingsFootnote("Sus subcarpetas aparecen en ⌘N, debajo de los recientes.")
            }
        }
    }

    /// Panel del Finder para elegir la carpeta de proyectos; empieza en la actual.
    private func chooseProjectsRoot(from current: URL) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Elegir"
        panel.message = "Elige la carpeta que contiene tus proyectos"
        panel.directoryURL = current
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // La de por defecto se guarda vacía: así sigue al valor por defecto.
        projectsRoot = ProjectFolders.isDefaultRoot(url) ? "" : url.path
    }
}

// MARK: - Terminal

private struct TerminalSettingsTab: View {
    @AppStorage(Theme.appearanceKey) private var appearance = Theme.Appearance.dark.rawValue
    @AppStorage(TerminalSession.fontSizeKey) private var fontSize = Double(TerminalSession.defaultFontSize)
    @AppStorage(TerminalScrollback.key) private var scrollback = TerminalScrollback.defaultLines
    @AppStorage(TerminalSession.optionAsMetaKey) private var optionAsMeta = false

    var body: some View {
        SettingsPane {
            Section {
                Picker("Apariencia", selection: $appearance) {
                    ForEach(Theme.Appearance.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                Stepper(value: $fontSize, in: Double(TerminalSession.fontSizeRange.lowerBound)...Double(TerminalSession.fontSizeRange.upperBound), step: 1) {
                    LabeledContent("Tamaño del texto", value: fontSize.formatted(.number.precision(.fractionLength(0...1))) + " pt")
                }
            } header: {
                Text("Aspecto")
            } footer: {
                SettingsFootnote("El tamaño también con ⌘+, ⌘− y ⌘0. En modo claro, /theme dentro de Claude Code elige sus colores.")
            }

            Section {
                Picker("Historial", selection: $scrollback) {
                    ForEach(TerminalScrollback.options, id: \.self) { lines in
                        Text(TerminalScrollback.title(for: lines)).tag(lines)
                    }
                }
                Toggle("Usar ⌥ como Meta", isOn: $optionAsMeta)
            } header: {
                Text("Comportamiento")
            } footer: {
                SettingsFootnote("El historial es lo que se puede subir y buscar con ⌘F. Al reducirlo se pierden las líneas más antiguas.")
            }
        }
    }
}

// MARK: - Claude Code

private struct ClaudeSettingsTab: View {
    @AppStorage(SessionModel.contextWindowKey) private var contextWindow = ContextGauge.standardWindow
    @AppStorage(QuickPrompts.key) private var quickPrompts = ""

    var body: some View {
        SettingsPane {
            Section {
                Picker("Ventana de contexto", selection: $contextWindow) {
                    Text("200k tokens").tag(ContextGauge.standardWindow)
                    Text("1M tokens").tag(ContextGauge.extendedWindow)
                }
            } header: {
                Text("Contexto")
            } footer: {
                SettingsFootnote("Solo si no hay autoCompactWindow en ~/.claude/settings.json. Avisa al 50, 70 y 85 %.")
            }

            Section {
                TextEditor(text: $quickPrompts)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
            } header: {
                Text("Prompts rápidos")
            } footer: {
                SettingsFootnote("Uno por línea. Salen en ⌘K junto a /compact, /clear y /cost.")
            }
        }
    }
}

// MARK: - Música

private struct MusicSettingsTab: View {
    let player: PlayerModel
    @AppStorage(PlayerSource.key) private var playerSource = PlayerSource.both.rawValue

    var body: some View {
        SettingsPane {
            Section {
                Picker("Mostrar en la barra lateral", selection: $playerSource) {
                    ForEach(PlayerSource.allCases, id: \.self) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
            } footer: {
                SettingsFootnote("Controla la app de este Mac, sin cuentas ni red. Solo aparece con la app abierta y conectada.")
            }

            let services = PlayerSource(stored: playerSource).services
            if !services.isEmpty {
                Section("Apps") {
                    ForEach(services, id: \.self) { service in
                        LabeledContent(service.displayName) { musicStatus(service) }
                    }
                }
            }
        }
        .onAppear(perform: player.refresh)
        // Al volver de Ajustes del Sistema el permiso puede haber cambiado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            player.refresh()
        }
    }

    @ViewBuilder
    private func musicStatus(_ service: MusicService) -> some View {
        switch player.availability(of: service) {
        case .notRunning:
            Text("Ábrela para conectarla").foregroundStyle(.secondary)
        case .notConnected:
            Button("Conectar") { player.connect(service) }
                .help("macOS te pedirá permiso para que Taller controle \(service.displayName)")
        case .denied:
            Button("Abrir Ajustes de Privacidad", action: player.openPrivacySettings)
                .help("Taller no tiene permiso. Si tu Mac lo gestiona la empresa, puede que esté bloqueado.")
        case .connected:
            Label("Conectada", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Avanzado

private struct AdvancedSettingsTab: View {
    @Bindable var updater: UpdaterModel

    var body: some View {
        SettingsPane {
            Section {
                Toggle("Buscar actualizaciones automáticamente", isOn: $updater.automaticallyChecks)
                LabeledContent(UpdaterModel.versionText) {
                    Button("Buscar ahora", action: updater.checkForUpdates)
                        .disabled(!updater.canCheckForUpdates)
                }
            } header: {
                Text("Actualizaciones")
            } footer: {
                SettingsFootnote("Nunca se instala sola. Al actualizar se reabre y las sesiones se retoman.")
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
            } header: {
                Text("Diagnóstico")
            } footer: {
                SettingsFootnote("Se guarda solo en este Mac.")
            }
        }
    }
}
