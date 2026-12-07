import Foundation
import TallerCore

/// Estado de git y uso del transcript de cada sesión, leídos en segundo plano.
extension AppModel {
    // MARK: Temporizadores

    func startLoops() {
        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: AppModel.gitRefreshInterval)
                guard let self else { return }
                self.visibleIDs.forEach { self.refreshGit($0) }
            }
        })
        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.dailyUsage.refresh()
                try? await Task.sleep(for: DailyUsageModel.refreshInterval)
            }
        })
    }

    // MARK: Git

    func refreshGit(_ id: UUID) {
        guard let s = session(id) else { return }
        if s.gitRefreshInFlight {
            s.gitRefreshPending = true
            return
        }
        s.gitRefreshInFlight = true
        let url = URL(fileURLWithPath: s.record.path)
        Task { [weak s] in
            let result = await GitInspector.check(at: url)
            let project = await Task.detached(priority: .utility) { XcodeProject.find(in: url) }.value
            guard let s else { return }
            s.gitRefreshInFlight = false
            let repeatRefresh = s.gitRefreshPending
            s.gitRefreshPending = false
            defer { if repeatRefresh { self.refreshGit(id) } }
            // Un tiempo excedido conserva lo último; solo "no es repo" lo borra.
            let info = result.applied(to: s.git)
            if s.git != info { s.git = info }
            if s.xcodeProject != project { s.xcodeProject = project }
            s.gitChecks &+= 1
        }
    }

    // MARK: Tokens

    /// Lee lo nuevo del transcript fuera del hilo principal. Sin solapes: si llega otra
    /// petición mientras hay una en curso, se repite al terminar.
    func refreshUsage(_ id: UUID) {
        guard let s = session(id), let reader = s.usageReader else { return }
        if s.usageRefreshInFlight {
            s.usageRefreshPending = true
            return
        }
        s.usageRefreshInFlight = true
        Task { [weak s] in
            let (updated, window) = await Task.detached(priority: .utility) {
                var r = reader
                r.update()
                // Solo lectura: la misma ventana con la que Claude Code calcula su statusline.
                let window = CompactWindow.resolve(
                    settings: try? Data(contentsOf: CompactWindow.userSettingsURL),
                    model: r.lastModel,
                    environment: ProcessInfo.processInfo.environment
                )
                return (r, window)
            }.value
            guard let s else { return }
            s.usageRefreshInFlight = false
            // Si entretanto cambió la conversación, este resultado ya no vale.
            if s.usageReader?.path == updated.path {
                s.usageReader = updated
                // Sin mensajes (o el fichero se reescribió y está vacío): el chip desaparece.
                let usage = updated.total.total > 0 ? updated.total : nil
                if s.tokenUsage != usage { s.tokenUsage = usage }
                let context = usage == nil ? nil : updated.last?.context
                if s.contextTokens != context { s.contextTokens = context }
                if s.compactWindow != window { s.compactWindow = window }
                if s.conversationTitle != updated.title { s.conversationTitle = updated.title }
                if s.lastPrompt != updated.lastPrompt { s.lastPrompt = updated.lastPrompt }
            }
            if s.usageRefreshPending {
                s.usageRefreshPending = false
                self.refreshUsage(id)
            }
        }
    }
}
