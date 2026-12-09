import Foundation
import Observation
import TallerCore

/// Datos de la ventana de Estadísticas: todos los transcripts de Claude Code, leídos fuera del
/// hilo principal y sin solapes. Lo leído se guarda en una caché en Application Support
/// (`UsageStatsScanner.cacheFileName`): al arrancar se cargan de ahí las cifras y luego solo se
/// lee lo añadido desde la última vez. Sin caché, la primera lectura recorre todo y puede tardar
/// unos segundos. Solo lectura de `~/.claude/projects` y sin red.
@Observable @MainActor
final class UsageStatsModel {
    var period: StatsPeriod = .month {
        didSet { if period != oldValue { recompute() } }
    }
    /// `nil` hasta tener datos (de la caché o de la primera lectura).
    private(set) var report: UsageReport?
    private(set) var isScanning = false
    /// Fin de la última lectura de los transcripts; `nil` mientras solo hay lo de la caché.
    private(set) var updatedAt: Date?

    static let refreshInterval: Duration = .seconds(60)

    /// `nil` desactiva la caché (p. ej. si no se pudo crear Application Support).
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private var scanner = UsageStatsScanner()
    @ObservationIgnored private var hasData = false
    @ObservationIgnored private var cacheChecked = false
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var computeGeneration = 0

    init(cacheURL: URL?) {
        self.cacheURL = cacheURL
    }

    func refresh() {
        guard !inFlight else {
            pending = true
            return
        }
        inFlight = true
        isScanning = true
        Task {
            if !cacheChecked {
                cacheChecked = true
                await loadCache()
            }
            let current = scanner
            let cacheURL = cacheURL
            let updated = await Task.detached(priority: .utility) {
                var s = current
                if s.update(), let cacheURL {
                    do {
                        try s.saveCache(to: cacheURL)
                    } catch {
                        AppLog.error("No se pudo guardar la caché de estadísticas: \(error.localizedDescription)",
                                     category: "Estadísticas")
                    }
                }
                return s
            }.value
            scanner = updated
            hasData = true
            updatedAt = Date()
            recompute()
            inFlight = false
            isScanning = false
            if pending {
                pending = false
                refresh()
            }
        }
    }

    /// Carga la caché y enseña ya sus cifras, mientras se lee lo nuevo.
    private func loadCache() async {
        guard let cacheURL else { return }
        let loaded = await Task.detached(priority: .userInitiated) {
            UsageStatsScanner(cacheAt: cacheURL)
        }.value
        guard let loaded else { return }
        scanner = loaded
        hasData = true
        recompute()
    }

    /// Recalcula el informe del periodo elegido, también fuera del hilo principal. Si mientras
    /// tanto se pide otro, gana el último.
    private func recompute() {
        guard hasData else { return }
        computeGeneration += 1
        let generation = computeGeneration
        let data = scanner.data
        let period = period
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                UsageReport(data: data, period: period)
            }.value
            guard generation == computeGeneration else { return }
            if report != result { report = result }
        }
    }
}
