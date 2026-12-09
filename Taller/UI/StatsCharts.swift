import Charts
import SwiftUI
import TallerCore

/// Celda de heatmap con la ayuda (día y cifra) al pasar el ratón.
private struct HeatCell: View {
    let level: Int
    let tip: String
    /// Alto fijo; sin él, la celda es cuadrada y tan ancha como le toque.
    var height: CGFloat?

    var body: some View {
        if let height {
            shape.frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        } else {
            shape.aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
        }
    }

    private var shape: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(Theme.heatScale[level])
            .help(tip)
            .accessibilityLabel(tip)
    }
}

// MARK: Último año

struct YearCard: View {
    let year: YearActivity
    private static let gap: CGFloat = 3

    var body: some View {
        StatsCard(title: "Último año", subtitle: "tokens nuevos por día · pasa el ratón por un día para ver la cifra") {
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .trailing, spacing: 12) {
                    VStack(spacing: Self.gap) {
                        HStack(spacing: 8) {
                            Color.clear.frame(width: 14, height: 1)
                            monthLabels
                        }
                        .padding(.bottom, 1)
                        ForEach(0..<7, id: \.self) { day in
                            HStack(spacing: 8) {
                                Text(Self.weekdayLabels[day])
                                    .font(Theme.chrome(10))
                                    .foregroundStyle(Theme.mutedText)
                                    .frame(width: 14, alignment: .leading)
                                    .accessibilityHidden(true)
                                HStack(spacing: Self.gap) {
                                    ForEach(0..<YearActivity.weeks, id: \.self) { week in
                                        cell(year.cells[week * 7 + day])
                                    }
                                }
                            }
                        }
                    }
                    HeatLegend()
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                side
                    .frame(width: 170, alignment: .leading)
            }
        }
    }

    private static let weekdayLabels = ["L", "", "X", "", "V", "", "D"]

    private var monthLabels: some View {
        HStack(spacing: Self.gap) {
            ForEach(0..<YearActivity.weeks, id: \.self) { week in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) {
                        if let label = monthLabel(week) {
                            Text(label)
                                .font(Theme.chrome(10))
                                .foregroundStyle(Theme.mutedText)
                                .fixedSize()
                        }
                    }
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private func monthLabel(_ week: Int) -> String? {
        guard let monday = year.cells[week * 7]?.date else { return nil }
        let c = Calendar.current.dateComponents([.day, .month], from: monday)
        guard let day = c.day, day <= 7, let month = c.month else { return nil }
        return StatsText.month(month - 1)
    }

    @ViewBuilder
    private func cell(_ day: DayCount?) -> some View {
        if let day {
            HeatCell(level: UsageReport.heatLevel(day.fresh, max: year.maxDay),
                     tip: "\(StatsText.day(day.date)) · " + (day.fresh > 0 ? "\(StatsText.tokens(day.fresh)) tokens" : "sin uso"))
        } else {
            Color.clear.aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 14) {
            SideFigure(label: "Racha actual", value: StatsText.days(year.currentStreak))
            SideFigure(label: "Racha más larga", value: StatsText.days(year.longestStreak))
            SideFigure(label: "Día récord", value: year.record.map { StatsText.tokens($0.fresh) } ?? "—",
                       note: year.record.map { StatsText.day($0.date) })
            SideFigure(label: "Días con uso", value: "\(year.activeDays) de \(year.totalDays)")
        }
        .padding(.top, 18)
    }
}

private struct SideFigure: View {
    let label: String
    let value: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Theme.chrome(12))
                .foregroundStyle(Theme.secondaryText)
            Text(value)
                .font(Theme.mono(18))
                .monospacedDigit()
            if let note {
                Text(note)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.mutedText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("Menos").padding(.trailing, 4)
            ForEach(Theme.heatScale.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(Theme.heatScale[i]).frame(width: 11, height: 11)
            }
            Text("Más").padding(.leading, 4)
        }
        .font(Theme.chrome(11))
        .foregroundStyle(Theme.mutedText)
        .accessibilityHidden(true)
    }
}

// MARK: Barras

struct BarsCard: View {
    let report: UsageReport
    @State private var selected: String?

    private enum Kind: String, CaseIterable {
        case cacheWrite = "Caché escrita"
        case output = "Salida"
        case input = "Entrada"

        var color: Color {
            switch self {
            case .cacheWrite: Theme.statsCacheWrite
            case .output: Theme.statsOutput
            case .input: Theme.statsInput
            }
        }

        func value(_ u: TokenUsage) -> Int {
            switch self {
            case .cacheWrite: u.cacheCreation
            case .output: u.output
            case .input: u.input
            }
        }
    }

    private struct Point: Identifiable {
        let key: String
        let kind: Kind
        let value: Int
        var id: String { key + kind.rawValue }
    }

    var body: some View {
        StatsCard(title: report.period.barsTitle) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Text(selectedTip ?? " ")
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    ForEach(Kind.allCases, id: \.self) { kind in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(kind.color).frame(width: 8, height: 8)
                            Text(kind.rawValue)
                        }
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                    }
                }
                chart
                    .frame(height: 200)
            }
        }
    }

    private var keys: [String] { report.bars.indices.map(String.init) }

    private var points: [Point] {
        report.bars.enumerated().flatMap { i, bar in
            Kind.allCases.map { Point(key: String(i), kind: $0, value: $0.value(bar.usage)) }
        }
    }

    private var chart: some View {
        Chart(points) { p in
            BarMark(x: .value("Tramo", p.key), y: .value("Tokens", p.value), width: .ratio(0.72))
                .foregroundStyle(by: .value("Tipo", p.kind.rawValue))
                .opacity(selected == nil || selected == p.key ? 1 : 0.45)
        }
        .chartForegroundStyleScale(domain: Kind.allCases.map(\.rawValue), range: Kind.allCases.map(\.color))
        .chartLegend(.hidden)
        .chartXScale(domain: keys)
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: keys) { value in
                if let key = value.as(String.self), let label = label(for: key) {
                    AxisValueLabel(label)
                        .font(Theme.chrome(10))
                        .foregroundStyle(Theme.mutedText)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.cardDivider)
                AxisValueLabel {
                    Text(StatsText.tokens(value.as(Int.self) ?? 0))
                        .font(Theme.mono(10))
                        .foregroundStyle(Theme.mutedText)
                }
            }
        }
        .accessibilityLabel(report.period.barsTitle)
    }

    private func bar(_ key: String) -> StatsBar? {
        Int(key).flatMap { report.bars.indices.contains($0) ? report.bars[$0] : nil }
    }

    /// Etiqueta del eje: cada 3 horas, el día de la semana, uno de cada 5 días o el mes.
    private func label(for key: String) -> String? {
        guard let i = Int(key), let bar = bar(key) else { return nil }
        let calendar = Calendar.current
        switch report.period {
        case .today:
            return i % 3 == 0 ? "\(i)h" : nil
        case .week:
            return String(StatsText.weekday((calendar.component(.weekday, from: bar.start) + 5) % 7).prefix(3))
        case .month:
            return i % 5 == 0 || i == report.bars.count - 1 ? "\(calendar.component(.day, from: bar.start))" : nil
        case .year:
            return StatsText.month(calendar.component(.month, from: bar.start) - 1)
        }
    }

    private var selectedTip: String? {
        guard let key = selected, let bar = bar(key) else { return nil }
        let calendar = Calendar.current
        let when: String = switch report.period {
        case .today:
            "\(calendar.component(.hour, from: bar.start)):00–\(calendar.component(.hour, from: bar.start) + 1):00"
        case .week, .month:
            StatsText.day(bar.start)
        case .year:
            "\(StatsText.month(calendar.component(.month, from: bar.start) - 1)) \(calendar.component(.year, from: bar.start))"
        }
        let u = bar.usage
        return "\(when) · \(StatsText.tokens(u.fresh)) (entrada \(StatsText.tokens(u.input)), salida \(StatsText.tokens(u.output)), caché \(StatsText.tokens(u.cacheCreation)))"
    }
}

// MARK: Cuándo trabajas

struct HoursCard: View {
    let hours: HourActivity
    private static let rows = ["L", "M", "X", "J", "V", "S", "D"]

    var body: some View {
        StatsCard(title: "Cuándo trabajas") {
            VStack(alignment: .leading, spacing: 14) {
                Text("prompts por hora, últimos \(HourActivity.days) días")
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.top, -10)
                VStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { d in
                        HStack(spacing: 6) {
                            Text(Self.rows[d])
                                .font(Theme.chrome(10))
                                .foregroundStyle(Theme.mutedText)
                                .frame(width: 14, alignment: .leading)
                                .accessibilityHidden(true)
                            HStack(spacing: 2) {
                                ForEach(0..<24, id: \.self) { h in
                                    let n = hours.counts[d][h]
                                    HeatCell(level: UsageReport.heatLevel(n, max: hours.maxCell),
                                             tip: "\(StatsText.weekday(d)) \(h):00 · \(n == 1 ? "1 prompt" : "\(n) prompts")",
                                             height: 11)
                                }
                            }
                        }
                    }
                    HStack {
                        Text("0h"); Spacer(); Text("6h"); Spacer(); Text("12h"); Spacer(); Text("18h"); Spacer(); Text("23h")
                    }
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.mutedText)
                    .padding(.leading, 20)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                }
                summary
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summary: Text {
        guard let peak = hours.peak else { return Text("Aún no hay prompts en los últimos \(HourActivity.days) días.") }
        return Text("Hora pico: ")
            + Text(StatsText.peak(weekday: peak.weekday, hour: peak.hour)).foregroundColor(Theme.text)
            + Text(". El \(StatsText.percent(hours.outsideWorkingHours)) de los prompts cae fuera de 8–20 h.")
    }
}
