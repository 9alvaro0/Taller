import Foundation
import Observation
import TallerCore

/// Datos de la ventana de Estadísticas: todos los transcripts de Claude Code, leídos fuera del
/// hilo principal y sin solapes. La primera lectura recorre todo (puede tardar unos segundos);
/// las siguientes solo lo añadido. Solo lectura de `~/.claude/projects` y sin red.
@Observable @MainActor
final class UsageStatsModel {
    var period: StatsPeriod = .month {
        didSet { if period != oldValue { recompute() } }
    }
    /// `nil` hasta terminar la primera lectura.
    private(set) var report: UsageReport?
    private(set) var isScanning = false
    private(set) var updatedAt: Date?

    static let refreshInterval: Duration = .seconds(60)

    @ObservationIgnored private var scanner = UsageStatsScanner()
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var computeGeneration = 0

    func refresh() {
        guard !inFlight else {
            pending = true
            return
        }
        inFlight = true
        isScanning = true
        let current = scanner
        Task {
            let updated = await Task.detached(priority: .utility) {
                var s = current
                s.update()
                return s
            }.value
            scanner = updated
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

    /// Recalcula el informe del periodo elegido, también fuera del hilo principal. Si mientras
    /// tanto se pide otro, gana el último.
    private func recompute() {
        guard updatedAt != nil else { return }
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
