import AppKit
import SwiftUI
import TallerCore

/// Barra horizontal con su pista; `fraction` de 0 a 1.
private struct MeterBar: View {
    let fraction: Double
    var height: CGFloat = 6
    var color: Color = Theme.statsOutput
    var track: Color = Theme.barTrack

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color)
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct EmptyNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.chrome(12))
            .foregroundStyle(Theme.mutedText)
    }
}

// MARK: Por proyecto

struct ProjectsCard: View {
    let projects: [NamedCount]

    var body: some View {
        StatsCard(title: "Por proyecto") {
            VStack(alignment: .leading, spacing: 12) {
                if projects.isEmpty { EmptyNote(text: "Sin uso en este periodo.") }
                let top = max(1, projects.map(\.value).max() ?? 1)
                ForEach(projects) { p in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(p.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(StatsText.tokens(p.value))
                                .font(Theme.mono(12))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .font(Theme.chrome(12))
                        MeterBar(fraction: Double(p.value) / Double(top))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Por modelo y bloque de 5 h

struct ModelsCard: View {
    let models: [NamedCount]
    let block: UsageBlock?

    private var total: Int { models.reduce(0) { $0 + $1.value } }

    private func color(_ index: Int) -> Color { Theme.modelPalette[index % Theme.modelPalette.count] }

    var body: some View {
        StatsCard(title: "Por modelo") {
            VStack(alignment: .leading, spacing: 14) {
                if models.isEmpty {
                    EmptyNote(text: "Sin uso en este periodo.")
                } else {
                    split
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(models.enumerated()), id: \.element.id) { i, m in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2).fill(color(i)).frame(width: 8, height: 8)
                                Text(m.name).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(StatsText.tokens(m.value)) · \(StatsText.percent(Double(m.value) / Double(max(1, total))))")
                                    .font(Theme.mono(12))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .font(Theme.chrome(12))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Rectangle().fill(Theme.cardDivider).frame(height: 1)
                BlockSection(block: block)
            }
        }
    }

    private var split: some View {
        GeometryReader { proxy in
            let gaps = CGFloat(max(0, models.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(Array(models.enumerated()), id: \.element.id) { i, m in
                    Rectangle().fill(color(i))
                        .frame(width: max(1, (proxy.size.width - gaps) * Double(m.value) / Double(max(1, total))))
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

private struct BlockSection: View {
    let block: UsageBlock?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Bloque de 5 h actual")
                        .font(Theme.chrome(13, .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let block {
                        Text(StatsText.tokens(block.usage.fresh))
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                if let block, context.date < block.end {
                    MeterBar(fraction: context.date.timeIntervalSince(block.start) / UsageBlock.length,
                             color: Theme.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Desde las \(StatsText.clock(block.start))")
                        Text("Se renueva a las \(StatsText.clock(block.end)) (\(StatsText.remaining(until: block.end, now: context.date)))")
                    }
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.secondaryText)
                } else {
                    Text("Sin bloque activo: empieza uno con tu próximo mensaje.")
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                }
                Text("Aproximado a partir de los transcripts; no es el límite oficial de tu plan.")
                    .font(Theme.chrome(11))
                    .foregroundStyle(Theme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: Herramientas

struct ToolsCard: View {
    let tools: [NamedCount]

    var body: some View {
        StatsCard(title: "Herramientas", trailing: "usos") {
            VStack(alignment: .leading, spacing: 12) {
                if tools.isEmpty { EmptyNote(text: "Sin herramientas en este periodo.") }
                let top = max(1, tools.first?.value ?? 1)
                ForEach(tools) { t in
                    HStack(spacing: 10) {
                        Text(StatsText.toolName(t.name))
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.iconText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(width: 110, alignment: .leading)
                            .help(t.name)
                        MeterBar(fraction: Double(t.value) / Double(top), height: 14,
                                 color: Theme.statsToolBar, track: .clear)
                        Text(StatsText.count(t.value))
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 52, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: Conversaciones más grandes

struct ConversationsCard: View {
    let rows: [ConversationStat]
    let app: AppModel
    let actions: AppActions

    var body: some View {
        StatsCard(title: "Conversaciones más grandes", subtitle: "doble clic para retomarla en una sesión") {
            VStack(spacing: 0) {
                header
                if rows.isEmpty {
                    EmptyNote(text: "Sin conversaciones en este periodo.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    ConversationRow(row: row, isLast: i == rows.count - 1) { resume(row) }
                }
            }
        }
    }

    private var header: some View {
        ConversationColumns(
            title: Text("Conversación"), project: Text("Proyecto"), last: Text("Última vez"),
            prompts: Text("Prompts"), fresh: Text("Tokens nuevos"), context: Text("Contexto máx.")
        )
        .font(Theme.chrome(12, .medium))
        .foregroundStyle(Theme.tertiaryText)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func resume(_ row: ConversationStat) {
        guard ConversationHistory.isSafeID(row.id), !row.folder.isEmpty,
              FileManager.default.fileExists(atPath: row.folder) else {
            NSSound.beep()
            return
        }
        // Como elegir la sesión en la barra lateral: cierra Estadísticas y da el teclado a Claude.
        if let id = app.openConversation(folder: row.folder, conversationID: row.id) {
            actions.select(id)
        }
    }
}

/// Las seis columnas con sus anchos, para la cabecera y las filas.
private struct ConversationColumns: View {
    let title: Text
    let project: Text
    let last: Text
    let prompts: Text
    let fresh: Text
    let context: Text

    var body: some View {
        HStack(spacing: 12) {
            title.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            project.lineLimit(1).truncationMode(.middle).frame(width: 150, alignment: .leading)
            last.lineLimit(1).frame(width: 90, alignment: .leading)
            prompts.frame(width: 70, alignment: .trailing)
            fresh.frame(width: 100, alignment: .trailing)
            context.frame(width: 100, alignment: .trailing)
        }
    }
}

private struct ConversationRow: View {
    let row: ConversationStat
    let isLast: Bool
    let resume: () -> Void

    var body: some View {
        ConversationColumns(
            title: Text(row.title).foregroundColor(Theme.text),
            project: Text(row.project).foregroundColor(Theme.secondaryText),
            last: Text(StatsText.lastSeen(row.last)).foregroundColor(Theme.secondaryText),
            prompts: Text(StatsText.count(row.prompts)).font(Theme.mono(13)),
            fresh: Text(StatsText.tokens(row.fresh)).font(Theme.mono(13)),
            context: contextText
        )
        .font(Theme.chrome(13))
        .padding(.vertical, 11)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .hoverHighlight()
        .padding(.horizontal, -6)
        .overlay(alignment: .bottom) {
            if !isLast { Rectangle().fill(Theme.cardDivider).frame(height: 1) }
        }
        .onTapGesture(count: 2, perform: resume)
        .contextMenu {
            Button("Retomar en una sesión", action: resume)
        }
        .help(row.folder)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Retomar en una sesión", resume)
    }

    private var contextText: Text {
        guard let gauge = row.maxContext else { return Text("—").foregroundColor(Theme.mutedText) }
        return Text("\(gauge.percent) %")
            .font(Theme.mono(13))
            .foregroundColor(gauge.level == .normal ? Theme.text : Theme.context(gauge.level))
    }
}
