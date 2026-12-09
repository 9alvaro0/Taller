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
    /// Carpeta de la sesión (puede ser una subcarpeta del repo).
    private(set) var folder: URL?
    /// Raíz del repo, de la última lista: las rutas de los ficheros son relativas a ella.
    private(set) var root: URL?
    private(set) var state: State = .loading
    /// Fichero elegido (ruta relativa a la raíz del repo).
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
            folder = URL(fileURLWithPath: path, isDirectory: true)
            root = nil
            state = .loading
            selectedPath = nil
            diff = nil
            diffFailed = false
        }
        reload()
    }

    /// Vuelve a pedir la lista (y el diff del elegido) a git.
    func reload() {
        guard let folder, let id = sessionID else { return }
        if listInFlight {
            listPending = true
            return
        }
        listInFlight = true
        Task {
            let result = await GitChanges.list(at: folder)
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
        // El fallo era del fichero anterior: mientras carga el nuevo se dice "Leyendo diff…".
        diffFailed = false
        loadDiff()
    }

    private func apply(_ result: ChangesResult) {
        switch result {
        case .files(let newRoot, let files):
            root = newRoot
            state = .files(files)
            // El elegido ya no tiene cambios: el primero de la lista.
            if !files.contains(where: { $0.path == selectedPath }) {
                selectedPath = files.first?.path
                diff = nil
                diffFailed = false
            }
            loadDiff()
        case .notRepo:
            state = .notRepo
            selectedPath = nil
            diff = nil
            diffFailed = false
        case .unavailable:
            // Se conserva lo que hubiera; solo si no había nada se dice que falló.
            if state == .loading { state = .unavailable }
        }
    }

    private func loadDiff() {
        guard let root, let file = selectedFile else {
            diff = nil
            diffLoading = false
            diffFailed = false
            return
        }
        diffToken += 1
        let token = diffToken
        diffLoading = diff == nil
        Task {
            let result = await GitChanges.diff(root: root, file: file)
            // Entretanto se eligió otro fichero o se recargó: este resultado ya no vale.
            guard token == diffToken else { return }
            diffLoading = false
            diffFailed = result == nil
            if diff != result { diff = result }
        }
    }
}
