import AppKit
import SwiftUI
import TallerCore

/// Estadísticas dentro de la ventana principal, en lugar de las terminales (que siguen vivas
/// debajo). Se abre desde «Hoy N» de la barra lateral, Ver › Estadísticas (⌘⇧U), ⌘K y la barra
/// de menús; se cierra con ⌘⇧U, Esc, la ✕ o eligiendo una sesión.
struct StatsPage: View {
    let stats: UsageStatsModel
    let app: AppModel
    let actions: AppActions

    var body: some View {
        VStack(spacing: 0) {
            StatsTopBar(stats: stats, close: actions.closeStats)
            Rectangle().fill(Theme.border).frame(height: 1)
            Group {
                if let report = stats.report {
                    ScrollView {
                        StatsContent(report: report, stats: stats, app: app, actions: actions)
                            .frame(maxWidth: 1280)
                            .padding(.horizontal, 32)
                            .padding(.top, 24)
                            .padding(.bottom, 40)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    StatsLoading()
                }
            }
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        // Tapa del todo las terminales de debajo, también para el ratón.
        .contentShape(Rectangle())
        .onExitCommand(perform: actions.closeStats)
        // Otra sesión elegida por cualquier vía (⌘N, ⌘1…, menú, al retomar): se vuelve a ella.
        .onChange(of: app.selectedID) { actions.closeStats() }
        .task {
            // Mientras se ve; al cerrarla se cancela.
            while !Task.isCancelled {
                stats.refresh()
                try? await Task.sleep(for: UsageStatsModel.refreshInterval)
            }
        }
    }
}

/// Misma altura que la barra de la sesión, para que no salte al cambiar.
private struct StatsTopBar: View {
    let stats: UsageStatsModel
    let close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("Estadísticas")
                .font(Theme.chrome(14, .semibold))
            Spacer(minLength: 0)
            StatsRefreshButton(stats: stats)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.secondaryText)
            .help("Volver a las sesiones (⌘⇧U o Esc)")
            .accessibilityLabel("Cerrar estadísticas")
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.toolbarHeight)
    }
}

private struct StatsLoading: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text("Leyendo los transcripts de Claude Code…")
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.secondaryText)
            Text("La primera vez puede tardar unos segundos.")
                .font(Theme.chrome(12))
                .foregroundStyle(Theme.mutedText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StatsRefreshButton: View {
    let stats: UsageStatsModel

    var body: some View {
        HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(updatedText(now: context.date))
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mutedText)
            }
            if stats.isScanning {
                ProgressView().controlSize(.small)
            } else {
                Button(action: stats.refresh) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Actualizar")
                .accessibilityLabel("Actualizar")
            }
        }
    }

    private func updatedText(now: Date) -> String {
        guard let date = stats.updatedAt else { return "" }
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "Actualizado ahora" : "Actualizado hace \(minutes) min"
    }
}

/// Todo lo de dentro, de arriba abajo como en el boceto.
struct StatsContent: View {
    let report: UsageReport
    let stats: UsageStatsModel
    let app: AppModel
    let actions: AppActions

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StatsHeader(stats: stats)
            StatsKPIRow(report: report)
            YearCard(year: report.year)
            HStack(alignment: .top, spacing: 16) {
                BarsCard(report: report)
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                HoursCard(hours: report.hours)
                    .frame(width: 360)
            }
            HStack(alignment: .top, spacing: 16) {
                ProjectsCard(projects: report.projects)
                ModelsCard(models: report.models, block: report.block)
                ToolsCard(tools: report.tools)
            }
            ConversationsCard(rows: report.largest, app: app, actions: actions)
        }
    }
}

private struct StatsHeader: View {
    @Bindable var stats: UsageStatsModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Uso de Claude Code")
                    .font(Theme.chrome(22, .semibold))
                Text("Todo lo de este Mac, también lo lanzado fuera de Taller y los subagentes. Solo lectura de ~/.claude/projects.")
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 16)
            Picker("Periodo", selection: $stats.period) {
                ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }
}

// MARK: Tarjeta

/// Fondo de tarjeta sin borde, un escalón sobre el de la ventana.
struct StatsCard<Content: View>: View {
    let title: String
    var subtitle: String?
    var trailing: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(Theme.chrome(14, .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.tertiaryText)
                }
                Spacer(minLength: 0)
                if let trailing {
                    Text(trailing)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            content
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: Cifras

private struct StatsKPIRow: View {
    let report: UsageReport

    var body: some View {
        HStack(spacing: 1) {
            ForEach(kpis, id: \.label) { kpi in
                VStack(alignment: .leading, spacing: 6) {
                    Text(kpi.label)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                    Text(kpi.value)
                        .font(Theme.mono(22, .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(kpi.note)
                        .font(Theme.chrome(12))
                        .foregroundStyle(kpi.noteColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(kpi.note)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card)
                .accessibilityElement(children: .combine)
            }
        }
        .background(Theme.cardDivider)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private struct KPI {
        let label: String
        let value: String
        let note: String
        var noteColor: Color = Theme.tertiaryText
    }

    private var kpis: [KPI] {
        let r = report
        let fresh: KPI = if let change = r.change {
            KPI(label: "Tokens nuevos", value: StatsText.tokens(r.total.fresh),
                note: "\(StatsText.change(change)) \(r.period.comparison)",
                noteColor: change >= 0 ? Theme.added : Theme.deleted)
        } else {
            KPI(label: "Tokens nuevos", value: StatsText.tokens(r.total.fresh), note: "sin uso en el periodo anterior")
        }
        let perWorkday = Int((Double(r.prompts) / Double(r.workdays)).rounded())
        return [
            fresh,
            KPI(label: "Caché leída", value: StatsText.tokens(r.total.cacheRead),
                note: "\(StatsText.percent(r.cacheReadShare)) de lo enviado"),
            KPI(label: "Prompts", value: StatsText.count(r.prompts), note: "\(perWorkday) por día laborable"),
            KPI(label: "Conversaciones", value: StatsText.count(r.conversations),
                note: r.projectCount == 1 ? "en 1 proyecto" : "en \(r.projectCount) proyectos"),
            KPI(label: "Claude trabajando", value: StatsText.duration(r.workingTime),
                note: r.turns > 0 ? "media de \(StatsText.duration(r.averageTurn)) por turno" : "sin turnos"),
            KPI(label: "Subagentes", value: StatsText.tokens(r.subagentFresh),
                note: "\(StatsText.percent(r.subagentShare)) de los tokens"),
        ]
    }
}
