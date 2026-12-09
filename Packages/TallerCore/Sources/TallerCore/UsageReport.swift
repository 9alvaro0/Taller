import Foundation

/// Periodo de la ventana de Estadísticas.
public enum StatsPeriod: String, CaseIterable, Identifiable, Sendable {
    case today, week, month, year

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Hoy"
        case .week: "7 días"
        case .month: "30 días"
        case .year: "Año"
        }
    }

    /// Final de "+12 % …" en la cifra de tokens nuevos.
    public var comparison: String {
        switch self {
        case .today: "que ayer a esta hora"
        case .week: "que los 7 días anteriores"
        case .month: "que los 30 días anteriores"
        case .year: "que el año anterior"
        }
    }

    public var barsTitle: String {
        switch self {
        case .today: "Hoy, por hora"
        case .week: "Últimos 7 días"
        case .month: "Últimos 30 días"
        case .year: "Último año, por mes"
        }
    }
}

/// Un nombre con su cifra (proyecto, modelo, herramienta).
public struct NamedCount: Equatable, Sendable, Identifiable {
    public var name: String
    public var value: Int
    public var id: String { name }

    public init(name: String, value: Int) {
        self.name = name
        self.value = value
    }
}

/// Una barra de la gráfica: una hora, un día o un mes.
public struct StatsBar: Equatable, Sendable, Identifiable {
    public var start: Date
    public var usage: TokenUsage
    public var id: Date { start }
}

public struct DayCount: Equatable, Sendable {
    public var date: Date
    public var fresh: Int
}

/// Heatmap del último año (53 semanas de lunes a domingo) y rachas.
public struct YearActivity: Equatable, Sendable {
    public static let weeks = 53
    /// `weeks * 7` celdas por columnas: la semana `w`, día `d` (0 = lunes) es `w * 7 + d`.
    /// `nil` para los días que aún no han llegado.
    public var cells: [DayCount?]
    /// Días seguidos con uso hasta hoy (o hasta ayer si hoy aún no hay nada).
    public var currentStreak: Int
    /// Racha más larga en todos los transcripts.
    public var longestStreak: Int
    /// Día con más tokens nuevos dentro del heatmap.
    public var record: DayCount?
    /// Días con uso entre los últimos `totalDays`.
    public var activeDays: Int
    public var totalDays: Int
    public var maxDay: Int
}

/// Prompts por día de la semana (0 = lunes) y hora, de los últimos `days` días.
public struct HourActivity: Equatable, Sendable {
    public static let days = 90
    public var counts: [[Int]]
    public var total: Int
    public var peak: (weekday: Int, hour: Int)? {
        var best: (Int, Int, Int)?
        for (d, row) in counts.enumerated() {
            for (h, n) in row.enumerated() where n > 0 && n > (best?.2 ?? 0) { best = (d, h, n) }
        }
        return best.map { ($0.0, $0.1) }
    }
    public var maxCell: Int { counts.joined().max() ?? 0 }

    /// Parte de los prompts antes de las 8 o desde las 20 h.
    public var outsideWorkingHours: Double {
        guard total > 0 else { return 0 }
        let outside = counts.reduce(0) { sum, row in
            sum + row.enumerated().reduce(0) { $0 + ($1.offset < 8 || $1.offset >= 20 ? $1.element : 0) }
        }
        return Double(outside) / Double(total)
    }

    public static func == (a: HourActivity, b: HourActivity) -> Bool { a.counts == b.counts && a.total == b.total }
}

/// Bloque de 5 h a la manera de ccusage: empieza en la hora en punto del primer mensaje que llega
/// sin bloque activo y dura 5 h; un hueco de 5 h sin mensajes también abre uno nuevo. Es una
/// aproximación a partir de los transcripts, no el límite oficial del plan.
public struct UsageBlock: Equatable, Sendable {
    public static let length: TimeInterval = 5 * 3600
    public var start: Date
    public var lastActivity: Date
    public var usage: TokenUsage
    public var end: Date { start.addingTimeInterval(Self.length) }
}

/// Una fila de "Conversaciones más grandes".
public struct ConversationStat: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var project: String
    public var folder: String
    public var last: Date
    public var prompts: Int
    public var fresh: Int
    /// Mayor contexto de un mensaje de la conversación principal (sin subagentes).
    public var maxContext: ContextGauge?
}

/// Todo lo que enseña la ventana de Estadísticas para un periodo.
public struct UsageReport: Equatable, Sendable {
    public var period: StatsPeriod
    public var range: DateInterval
    public var total = TokenUsage()
    public var previousFresh = 0
    public var prompts = 0
    /// Días laborables (lunes a viernes) del periodo, al menos 1.
    public var workdays = 1
    public var conversations = 0
    public var projectCount = 0
    public var workingTime: TimeInterval = 0
    public var turns = 0
    public var subagentFresh = 0
    public var bars: [StatsBar] = []
    public var projects: [NamedCount] = []
    public var models: [NamedCount] = []
    public var tools: [NamedCount] = []
    public var largest: [ConversationStat] = []
    public var year: YearActivity
    public var hours: HourActivity
    public var block: UsageBlock?

    public static let topProjects = 7
    public static let topTools = 8
    public static let topConversations = 8
    /// Un turno se da por acabado si pasan más de 10 min sin mensajes del asistente (Claude
    /// esperando un permiso, o el usuario se fue): así no se cuenta como trabajo la espera.
    public static let turnIdleGap: TimeInterval = 10 * 60

    /// Variación frente al periodo anterior, en tanto por uno; `nil` si antes no hubo nada.
    public var change: Double? {
        previousFresh > 0 ? Double(total.fresh) / Double(previousFresh) - 1 : nil
    }

    /// Caché leída sobre todo lo enviado (entrada más caché).
    public var cacheReadShare: Double {
        let sent = total.context
        return sent > 0 ? Double(total.cacheRead) / Double(sent) : 0
    }

    public var averageTurn: TimeInterval { turns > 0 ? workingTime / Double(turns) : 0 }

    public var subagentShare: Double { total.fresh > 0 ? Double(subagentFresh) / Double(total.fresh) : 0 }

    // MARK: Cálculo

    public init(data: UsageData, period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) {
        let bars = Self.barStarts(period: period, now: now, calendar: calendar)
        let start = bars.first ?? calendar.startOfDay(for: now)
        let range = DateInterval(start: start, end: max(start, now))
        self.period = period
        self.range = range
        self.year = Self.yearActivity(data, now: now, calendar: calendar)
        self.hours = Self.hourActivity(data, now: now, calendar: calendar)
        self.block = Self.currentBlock(data.messages.values.map { ($0.time, $0.usage) }, now: now, calendar: calendar)

        let previous = Self.previousRange(period: period, range: range, calendar: calendar)
        var buckets = Array(repeating: TokenUsage(), count: bars.count)
        var projects: [String: Int] = [:]
        var models: [String: Int] = [:]
        var tools: [String: Int] = [:]
        var sessions: [String: ConversationStat] = [:]

        for m in data.messages.values {
            if m.time >= previous.start, m.time < previous.end {
                previousFresh += m.usage.fresh
                continue
            }
            guard m.time >= start, m.time <= now else { continue }
            total = total + m.usage
            if m.sidechain { subagentFresh += m.usage.fresh }
            if let i = Self.bucket(of: m.time, in: bars, now: now) { buckets[i] = buckets[i] + m.usage }
            projects[m.project, default: 0] += m.usage.fresh
            if let model = m.model { models[Self.modelName(model), default: 0] += m.usage.fresh }
            for name in m.tools.values { tools[name, default: 0] += 1 }

            var stat = sessions[m.session] ?? ConversationStat(
                id: m.session, title: data.titles[m.session]?.title ?? "Sin título", project: m.project,
                folder: m.folder, last: m.time, prompts: 0, fresh: 0, maxContext: nil)
            stat.fresh += m.usage.fresh
            stat.last = max(stat.last, m.time)
            if !m.sidechain {
                if !m.folder.isEmpty {
                    stat.folder = m.folder
                    stat.project = m.project
                }
                let gauge = ContextGauge(context: m.usage.context)
                if gauge.context > (stat.maxContext?.context ?? -1) { stat.maxContext = gauge }
            }
            sessions[m.session] = stat
        }

        for p in data.prompts.values where p.time >= start && p.time <= now {
            prompts += 1
            sessions[p.session]?.prompts += 1
        }

        self.bars = zip(bars, buckets).map { StatsBar(start: $0, usage: $1) }
        self.projects = Self.top(projects, Self.topProjects, others: "Otros")
        self.models = Self.top(models, Int.max, others: nil)
        self.tools = Self.top(tools, Self.topTools, others: nil)
        conversations = sessions.count
        projectCount = Set(sessions.values.map(\.project)).count
        largest = sessions.values
            .sorted { $0.fresh != $1.fresh ? $0.fresh > $1.fresh : $0.id < $1.id }
            .prefix(Self.topConversations)
            .map { $0 }
        workdays = Self.workdays(in: range, calendar: calendar)
        (workingTime, turns) = Self.workingTime(data, in: range)
    }

    /// Inicio de cada barra: 24 horas de hoy, 7 o 30 días hasta hoy, o 12 meses hasta este.
    static func barStarts(period: StatsPeriod, now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        switch period {
        case .today:
            return (0..<24).compactMap { calendar.date(byAdding: .hour, value: $0, to: today) }
        case .week, .month:
            let n = period == .week ? 7 : 30
            return (0..<n).compactMap { calendar.date(byAdding: .day, value: $0 - (n - 1), to: today) }
        case .year:
            let month = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? today
            return (0..<12).compactMap { calendar.date(byAdding: .month, value: $0 - 11, to: month) }
        }
    }

    /// El mismo tramo un periodo antes y hasta la misma hora: ayer hasta ahora, los 7 o 30 días
    /// anteriores, o el año anterior. Así el periodo en curso, aún a medias, se compara con algo igual de largo.
    static func previousRange(period: StatsPeriod, range: DateInterval, calendar: Calendar) -> DateInterval {
        let (unit, value): (Calendar.Component, Int) = switch period {
        case .today: (.day, 1)
        case .week: (.day, 7)
        case .month: (.day, 30)
        case .year: (.month, 12)
        }
        let start = calendar.date(byAdding: unit, value: -value, to: range.start) ?? range.start
        let end = calendar.date(byAdding: unit, value: -value, to: range.end) ?? range.start
        return DateInterval(start: start, end: max(start, min(end, range.start)))
    }

    /// Índice de la barra que contiene `time` (las barras van seguidas y la última llega a `now`).
    static func bucket(of time: Date, in starts: [Date], now: Date) -> Int? {
        guard let first = starts.first, time >= first, time <= now else { return nil }
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= time { low = mid } else { high = mid - 1 }
        }
        return low
    }

    static func top(_ values: [String: Int], _ count: Int, others: String?) -> [NamedCount] {
        let sorted = values
            .filter { $0.value > 0 }
            .map { NamedCount(name: $0.key, value: $0.value) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.name < $1.name }
        guard sorted.count > count else { return sorted }
        var result = Array(sorted.prefix(count))
        if let others {
            result.append(NamedCount(name: others, value: sorted.dropFirst(count).reduce(0) { $0 + $1.value }))
        }
        return result
    }

    static func workdays(in range: DateInterval, calendar: Calendar) -> Int {
        var day = calendar.startOfDay(for: range.start)
        var count = 0
        while day < range.end {
            let weekday = calendar.component(.weekday, from: day)
            if weekday != 1 && weekday != 7 { count += 1 }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return max(1, count)
    }

    /// Tiempo con Claude trabajando: de cada prompt del periodo al último mensaje del asistente
    /// de ese turno (antes del siguiente prompt de la conversación), sin cruzar huecos de más de
    /// `turnIdleGap`. Los mensajes de subagentes cuentan (llevan el `sessionId` de la conversación).
    static func workingTime(_ data: UsageData, in range: DateInterval) -> (TimeInterval, Int) {
        var promptsBySession: [String: [Date]] = [:]
        for p in data.prompts.values { promptsBySession[p.session, default: []].append(p.time) }
        var repliesBySession: [String: [Date]] = [:]
        for m in data.messages.values where promptsBySession[m.session] != nil {
            repliesBySession[m.session, default: []].append(m.time)
        }
        var total: TimeInterval = 0
        var turns = 0
        for (session, unsortedPrompts) in promptsBySession {
            let prompts = unsortedPrompts.sorted()
            let replies = (repliesBySession[session] ?? []).sorted()
            var j = 0
            for (i, start) in prompts.enumerated() {
                let next = i + 1 < prompts.count ? prompts[i + 1] : .distantFuture
                while j < replies.count, replies[j] <= start { j += 1 }
                var last = start
                var k = j
                while k < replies.count, replies[k] < next, replies[k].timeIntervalSince(last) <= turnIdleGap {
                    last = replies[k]
                    k += 1
                }
                guard start >= range.start, start <= range.end, last > start else { continue }
                total += last.timeIntervalSince(start)
                turns += 1
            }
        }
        return (total, turns)
    }

    static func yearActivity(_ data: UsageData, now: Date, calendar: Calendar) -> YearActivity {
        var byDay: [Date: Int] = [:]
        for m in data.messages.values where m.usage.fresh > 0 {
            byDay[calendar.startOfDay(for: m.time), default: 0] += m.usage.fresh
        }
        let today = calendar.startOfDay(for: now)
        let weekdayIndex = (calendar.component(.weekday, from: today) + 5) % 7
        let thisMonday = calendar.date(byAdding: .day, value: -weekdayIndex, to: today) ?? today
        let firstMonday = calendar.date(byAdding: .day, value: -7 * (YearActivity.weeks - 1), to: thisMonday) ?? today
        var cells: [DayCount?] = []
        var record: DayCount?
        var day = firstMonday
        for _ in 0..<(YearActivity.weeks * 7) {
            if day > today {
                cells.append(nil)
            } else {
                let cell = DayCount(date: day, fresh: byDay[day] ?? 0)
                if cell.fresh > (record?.fresh ?? 0) { record = cell }
                cells.append(cell)
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }

        let totalDays = 365
        let yearStart = calendar.date(byAdding: .day, value: -(totalDays - 1), to: today) ?? today
        let active = byDay.keys.filter { $0 >= yearStart && $0 <= today }.count

        var current = 0
        var cursor = byDay[today] != nil ? today : (calendar.date(byAdding: .day, value: -1, to: today) ?? today)
        while byDay[cursor] != nil {
            current += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var longest = 0
        var run = 0
        var previous: Date?
        for d in byDay.keys.sorted() {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == d { run += 1 } else { run = 1 }
            longest = max(longest, run)
            previous = d
        }

        return YearActivity(cells: cells, currentStreak: current, longestStreak: longest, record: record,
                            activeDays: active, totalDays: totalDays,
                            maxDay: cells.compactMap { $0?.fresh }.max() ?? 0)
    }

    static func hourActivity(_ data: UsageData, now: Date, calendar: Calendar) -> HourActivity {
        var counts = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        let since = calendar.date(byAdding: .day, value: -(HourActivity.days - 1), to: calendar.startOfDay(for: now)) ?? now
        var total = 0
        for p in data.prompts.values where p.time >= since && p.time <= now {
            let c = calendar.dateComponents([.weekday, .hour], from: p.time)
            guard let weekday = c.weekday, let hour = c.hour else { continue }
            counts[(weekday + 5) % 7][hour] += 1
            total += 1
        }
        return HourActivity(counts: counts, total: total)
    }

    /// Bloque de 5 h en curso, o `nil` si no hay ninguno activo ahora.
    static func currentBlock(_ entries: [(Date, TokenUsage)], now: Date, calendar: Calendar) -> UsageBlock? {
        // Solo pesa lo de las últimas horas: un hueco de 5 h corta cualquier bloque anterior.
        let since = now.addingTimeInterval(-3 * UsageBlock.length)
        var block: UsageBlock?
        for (time, usage) in entries.filter({ $0.0 >= since && $0.0 <= now }).sorted(by: { $0.0 < $1.0 }) {
            if var current = block, time < current.end, time.timeIntervalSince(current.lastActivity) < UsageBlock.length {
                current.usage = current.usage + usage
                current.lastActivity = time
                block = current
            } else {
                let hour = calendar.dateInterval(of: .hour, for: time)?.start ?? time
                block = UsageBlock(start: hour, lastActivity: time, usage: usage)
            }
        }
        guard let block, now < block.end, now.timeIntervalSince(block.lastActivity) < UsageBlock.length else { return nil }
        return block
    }

    /// `claude-opus-5-5` → `Opus 5.5`; `claude-3-5-haiku-20241022` → `Haiku 3.5`. Si no lo
    /// reconoce, el identificador tal cual.
    public static func modelName(_ id: String) -> String {
        let base = id.split(separator: "[").first.map(String.init) ?? id
        let parts = base.lowercased().split(separator: "-").map(String.init)
        let families = ["opus", "sonnet", "haiku", "fable"]
        guard let family = parts.first(where: families.contains) else { return id }
        let version = parts.filter { $0.count <= 2 && Int($0) != nil }.joined(separator: ".")
        let name = family.prefix(1).uppercased() + family.dropFirst()
        return version.isEmpty ? name : "\(name) \(version)"
    }

    /// Nivel de 0 a 5 de una celda de heatmap: 0 sin nada, de 1 a 5 según lo cerca del máximo.
    public static func heatLevel(_ value: Int, max: Int) -> Int {
        guard value > 0, max > 0 else { return 0 }
        return min(5, 1 + Int(Double(value) / Double(max) * 5))
    }
}
