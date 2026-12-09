import AppKit
import SwiftUI
import TallerCore

struct SettingsView: View {
    let player: PlayerModel
    @Bindable var updater: UpdaterModel
    @AppStorage(Notifier.enabledKey) private var notificationsEnabled = true
    @AppStorage(AppModel.resumeKey) private var resumeOnReopen = true
    @AppStorage(TerminalSession.optionAsMetaKey) private var optionAsMeta = false
    @AppStorage(Theme.appearanceKey) private var appearance = Theme.Appearance.dark.rawValue
    @AppStorage(TerminalSession.fontSizeKey) private var fontSize = Double(TerminalSession.defaultFontSize)
    @AppStorage(TerminalScrollback.key) private var scrollback = TerminalScrollback.defaultLines
    @AppStorage(SessionModel.contextWindowKey) private var contextWindow = ContextGauge.standardWindow
    @AppStorage(QuickPrompts.key) private var quickPrompts = ""
    @AppStorage(TallerApp.menuBarIconKey) private var showMenuBarIcon = true
    @AppStorage(PlayerSource.key) private var playerSource = PlayerSource.both.rawValue
    @AppStorage(ProjectFolders.rootKey) private var projectsRoot = ""

    var body: some View {
        Form {
            Section {
                Toggle("Avisarme cuando una sesión espera o termina", isOn: $notificationsEnabled)
                Toggle("Retomar conversaciones al reabrir", isOn: $resumeOnReopen)
                Toggle("Usar ⌥ como Meta", isOn: $optionAsMeta)
                Toggle("Mostrar icono en la barra de menús", isOn: $showMenuBarIcon)
            }

            Section {
                let root = ProjectFolders.root(stored: projectsRoot)
                // Sin LabeledContent: el Form lo apila en vertical cuando la ruta no cabe junto a
                // la etiqueta, y aun en una línea le limita el ancho al contenido. En un HStack
                // propio la ruta ocupa todo lo que sobra y es lo único que se recorta.
                HStack(spacing: 8) {
                    Text("Carpeta de proyectos")
                        .fixedSize()
                    Text(ProjectFolders.displayPath(root))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .help(root.path)
                    Button("Elegir…") { chooseProjectsRoot(from: root) }
                        .fixedSize()
                    if !ProjectFolders.isDefaultRoot(root) {
                        Button("Restablecer") { projectsRoot = "" }
                            .fixedSize()
                            .help("Volver a \(ProjectFolders.displayPath(ProjectFolders.defaultRoot))")
                    }
                }
            } footer: {
                Text("Sus subcarpetas son las que ofrece ⌘N debajo de los recientes, y donde empieza «Otra carpeta…». Por defecto, \(ProjectFolders.displayPath(ProjectFolders.defaultRoot)). Si la carpeta no existe, ⌘N solo muestra los recientes.")
                    .foregroundStyle(.secondary)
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
                Picker("Historial de la terminal", selection: $scrollback) {
                    ForEach(TerminalScrollback.options, id: \.self) { lines in
                        Text(TerminalScrollback.title(for: lines)).tag(lines)
                    }
                }
            } footer: {
                Text("El tamaño del texto, también con ⌘+, ⌘− y ⌘0. El historial es lo que se puede subir a leer y buscar con ⌘F en cada terminal; al reducirlo se pierden las líneas más antiguas. En apariencia clara, `/theme` dentro de Claude Code elige sus colores.")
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
                Picker("Reproductor en la barra lateral", selection: $playerSource) {
                    ForEach(PlayerSource.allCases, id: \.self) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                ForEach(PlayerSource(stored: playerSource).services, id: \.self) { service in
                    LabeledContent(service.displayName) { musicStatus(service) }
                }
            } header: {
                Text("Música")
            } footer: {
                Text("Controla la app instalada en este Mac, sin cuentas ni red. La tarjeta solo aparece con la app abierta y conectada; con «Ninguno» no aparece nunca.")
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

            Section {
                Toggle("Buscar actualizaciones automáticamente", isOn: $updater.automaticallyChecks)
                LabeledContent(UpdaterModel.versionText) {
                    Button("Buscar ahora", action: updater.checkForUpdates)
                        .disabled(!updater.canCheckForUpdates)
                }
            } header: {
                Text("Actualizaciones")
            } footer: {
                Text("Taller avisa cuando hay una versión nueva; nunca se instala sola. Al actualizar se reabre y las sesiones se retoman.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: player.refresh)
        // Al volver de Ajustes del Sistema el permiso puede haber cambiado.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            player.refresh()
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
            Text("Conectada").foregroundStyle(.secondary)
        }
    }
}
