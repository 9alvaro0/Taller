import Foundation
import Observation
import TallerCore

/// Estado del panel de cambios: la sesión que muestra, su lista de ficheros y el diff del elegido.
/// Carga con git fuera del hilo principal y sin solapes; un resultado de otra sesión se descarta.
@Observable @MainActor
final class ChangesModel {
    enum State: Equatable {
        case loading
        case files([ChangedFile])
        case notRepo
        /// git falló o tardó demasiado.
        case unavailable
    }

    private(set) var sessionID: UUID?
    private(set) var repo: URL?
    private(set) var state: State = .loading
    /// Fichero elegido (ruta relativa al repo).
    private(set) var selectedPath: String?
    private(set) var diff: FileDiff?
    private(set) var diffLoading = false
    /// El diff del elegido no se pudo sacar.
    private(set) var diffFailed = false

    @ObservationIgnored private var listInFlight = false
    @ObservationIgnored private var listPending = false
    @ObservationIgnored private var diffToken = 0

    var files: [ChangedFile] {
        if case .files(let files) = state { return files }
        return []
    }

    var selectedFile: ChangedFile? { files.first { $0.path == selectedPath } }

    /// Muestra la sesión `id` (carpeta `path`). Si ya es la que se muestra, solo recarga.
    func show(sessionID id: UUID, path: String) {
        if sessionID != id {
            sessionID = id
            repo = URL(fileURLWithPath: path, isDirectory: true)
            state = .loading
            selectedPath = nil
            diff = nil
            diffFailed = false
        }
        reload()
    }

    /// Vuelve a pedir la lista (y el diff del elegido) a git.
    func reload() {
        guard let repo, let id = sessionID else { return }
        if listInFlight {
            listPending = true
            return
        }
        listInFlight = true
        Task {
            let result = await GitChanges.list(at: repo)
            listInFlight = false
            if sessionID == id {
                apply(result)
            }
            if listPending {
                listPending = false
                reload()
            }
        }
    }

    func select(_ path: String) {
        guard path != selectedPath else { return }
        selectedPath = path
        diff = nil
        loadDiff()
    }

    private func apply(_ result: ChangesResult) {
        switch result {
        case .files(let files):
            state = .files(files)
            // El elegido ya no tiene cambios: el primero de la lista.
            if !files.contains(where: { $0.path == selectedPath }) {
                selectedPath = files.first?.path
                diff = nil
            }
            loadDiff()
        case .notRepo:
            state = .notRepo
            selectedPath = nil
            diff = nil
        case .unavailable:
            // Se conserva lo que hubiera; solo si no había nada se dice que falló.
            if state == .loading { state = .unavailable }
        }
    }

    private func loadDiff() {
        guard let repo, let file = selectedFile else {
            diff = nil
            diffLoading = false
            return
        }
        diffToken += 1
        let token = diffToken
        diffLoading = diff == nil
        Task {
            let result = await GitChanges.diff(at: repo, file: file)
            // Entretanto se eligió otro fichero o se recargó: este resultado ya no vale.
            guard token == diffToken else { return }
            diffLoading = false
            diffFailed = result == nil
            if diff != result { diff = result }
        }
    }
}
