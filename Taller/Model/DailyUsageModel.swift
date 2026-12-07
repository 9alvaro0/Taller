import Foundation
import Observation
import TallerCore

/// Uso de Claude Code en el día (todas las conversaciones, también las de fuera de Taller), leído
/// de los transcripts fuera del hilo principal y sin solapes.
@Observable @MainActor
final class DailyUsageModel {
    /// `nil` hasta el primer escaneo.
    private(set) var usage: DailyUsage?

    static let refreshInterval: Duration = .seconds(60)

    @ObservationIgnored private var scanner = DailyUsageScanner()
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var pending = false

    func refresh() {
        guard !inFlight else {
            pending = true
            return
        }
        inFlight = true
        let current = scanner
        Task {
            let (updated, result) = await Task.detached(priority: .utility) {
                var s = current
                let result = s.update()
                return (s, result)
            }.value
            scanner = updated
            if usage != result { usage = result }
            inFlight = false
            if pending {
                pending = false
                refresh()
            }
        }
    }
}
