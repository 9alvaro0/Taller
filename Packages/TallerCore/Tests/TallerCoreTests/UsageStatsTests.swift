import Foundation
import Testing
@testable import TallerCore

@Suite struct UsageStatsTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        c.firstWeekday = 2
        return c
    }()

    /// Miércoles 9 de diciembre de 2026, 15:00 en Madrid (14:00 UTC).
    private let now = Date(timeIntervalSince1970: 1_796_824_800)

    private func iso(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private func assistant(_ id: String, at time: Date, session: String = "s1", cwd: String = "/Users/a/acme2",
                           model: String = "claude-opus-5-5", input: Int = 0, output: Int = 0,
                           cacheRead: Int = 0, cacheCreation: Int = 0, sidechain: Bool = false,
                           tools: [(String, String)] = []) -> String {
        let content = tools.map { #"{"type":"tool_use","id":"\#($0.0)","name":"\#($0.1)","input":{}}"# }.joined(separator: ",")
        return #"{"type":"assistant","isSidechain":\#(sidechain),"sessionId":"\#(session)","timestamp":"\#(iso(time))","cwd":"\#(cwd)","message":{"id":"\#(id)","model":"\#(model)","content":[\#(content)],"usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":\#(cacheRead),"cache_creation_input_tokens":\#(cacheCreation)}}}"#
    }

    private func user(_ uuid: String, at time: Date, session: String = "s1", text: String = "Arregla el login",
                      cwd: String = "/Users/a/acme2", sidechain: Bool = false, meta: Bool = false) -> String {
        #"{"type":"user","uuid":"\#(uuid)","isSidechain":\#(sidechain),"isMeta":\#(meta),"sessionId":"\#(session)","timestamp":"\#(iso(time))","cwd":"\#(cwd)","message":{"role":"user","content":"\#(text)"}}"#
    }

    private func toolResult(_ uuid: String, at time: Date, session: String = "s1") -> String {
        #"{"type":"user","uuid":"\#(uuid)","sessionId":"\#(session)","timestamp":"\#(iso(time))","message":{"role":"user","content":[{"tool_use_id":"t1","type":"tool_result","content":"ok"}]}}"#
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("p1/s1/subagents"), withIntermediateDirectories: true)
        return root
    }

    private func write(_ lines: [String], to url: URL) throws {
        try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: url)
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    private func hours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }

    // MARK: Lectura

    @Test("Lee mensajes, prompts, herramientas y títulos, sin contar dos veces un mensaje partido en líneas")
    func leeTranscripts() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appendingPathComponent("p1/s1.jsonl")
        try write([
            user("u1", at: hours(-1)),
            assistant("m1", at: hours(-0.9), input: 10, output: 5, cacheCreation: 100, tools: [("t1", "Bash")]),
            assistant("m1", at: hours(-0.9), input: 10, output: 5, cacheCreation: 100, tools: [("t2", "Read")]),
            toolResult("u2", at: hours(-0.8)),
            user("u3", at: hours(-0.7), text: "<command-name>/compact</command-name>"),
            user("u4", at: hours(-0.7), meta: true),
            #"{"type":"ai-title","aiTitle":"Login nuevo","sessionId":"s1"}"#,
        ], to: main)
        try write([
            user("u5", at: hours(-0.85), text: "subtarea", sidechain: true),
            assistant("m2", at: hours(-0.85), input: 1, output: 1, sidechain: true),
        ], to: root.appendingPathComponent("p1/s1/subagents/agent-a.jsonl"))

        var scanner = UsageStatsScanner(root: root, chunkSize: 64)
        let changed = scanner.update()
        #expect(changed)
        let data = scanner.data
        #expect(data.messages.count == 2)
        #expect(data.messages["m1"]?.usage.fresh == 115)
        #expect(Set(data.messages["m1"]?.tools.values ?? [:].values) == ["Bash", "Read"])
        #expect(data.messages["m2"]?.sidechain == true)
        #expect(data.prompts.keys.sorted() == ["u1"])
        #expect(data.titles["s1"]?.title == "Login nuevo")
        let again = scanner.update()
        #expect(!again)
    }

    @Test("Solo lee lo añadido y, si el fichero se reescribe, no duplica")
    func lecturaIncremental() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appendingPathComponent("p1/s1.jsonl")
        try write([assistant("m1", at: hours(-2), output: 10)], to: main)
        var scanner = UsageStatsScanner(root: root, chunkSize: 64)
        scanner.update()
        // Línea a medias: aún no cuenta.
        let partial = assistant("m2", at: hours(-1), output: 20)
        try append(String(partial.prefix(40)), to: main)
        scanner.update()
        #expect(scanner.data.messages.count == 1)
        try append(String(partial.dropFirst(40)) + "\n", to: main)
        scanner.update()
        #expect(scanner.data.messages.count == 2)
        try write([assistant("m1", at: hours(-2), output: 10)], to: main)
        scanner.update()
        #expect(scanner.data.messages.count == 2)
    }

    @Test("Sin título ni prompt la conversación se llama «Sin título»; sin título, el primer prompt")
    func tituloDeConversacion() {
        #expect(ConversationTitle().title == "Sin título")
        #expect(ConversationTitle(firstPrompt: "  Revisa   el test  ").title == "Revisa el test")
        #expect(ConversationTitle(custom: "Mío", ai: "Auto", firstPrompt: "x").title == "Mío")
    }

    // MARK: Periodos

    private func data(_ lines: [String]) throws -> UsageData {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write(lines, to: root.appendingPathComponent("p1/s1.jsonl"))
        var scanner = UsageStatsScanner(root: root)
        scanner.update()
        return scanner.data
    }

    @Test("Hoy: 24 barras por hora, tokens nuevos sin caché leída y comparación con ayer a esta hora")
    func periodoHoy() throws {
        let d = try data([
            assistant("a", at: hours(-1), input: 100, output: 50, cacheRead: 1000, cacheCreation: 10),
            assistant("b", at: hours(-24.5), output: 80),
            assistant("c", at: hours(-23), output: 999),
            assistant("d", at: hours(-1), cwd: "/Users/a/taller", output: 40, sidechain: true),
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.bars.count == 24)
        #expect(r.total.fresh == 200)
        #expect(r.total.cacheRead == 1000)
        #expect(r.bars[14].usage.fresh == 200)
        // Ayer hasta las 15:00: entra "b" (14:30) y no "c" (16:00).
        #expect(r.previousFresh == 80)
        #expect(r.subagentFresh == 40)
        #expect(r.projectCount == 1)
        #expect(r.projects.map(\.name) == ["acme2"])
    }

    @Test("Proyecto: la carpeta donde se abrió la conversación aunque Claude haga cd a una subcarpeta")
    func proyectoDeLaConversacion() throws {
        let d = try data([
            user("u1", at: hours(-2), cwd: "/Users/a/taller"),
            assistant("a", at: hours(-2), cwd: "/Users/a/taller", output: 10),
            assistant("b", at: hours(-1), cwd: "/Users/a/taller/Packages/Core", output: 20),
            assistant("c", at: hours(-1), session: "s2", cwd: "/Users/a/acme2/Sources", output: 5),
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.projects == [NamedCount(name: "taller", value: 30), NamedCount(name: "Sources", value: 5)])
        #expect(r.largest.first?.folder == "/Users/a/taller")
    }

    @Test("Año: 12 barras por mes; 7 y 30 días acaban hoy")
    func barrasPorPeriodo() {
        let year = UsageReport.barStarts(period: .year, now: now, calendar: calendar)
        #expect(year.count == 12)
        #expect(calendar.component(.month, from: year[0]) == 1)
        #expect(calendar.component(.month, from: year[11]) == 12)
        let week = UsageReport.barStarts(period: .week, now: now, calendar: calendar)
        #expect(week.count == 7)
        #expect(week.last == calendar.startOfDay(for: now))
        #expect(UsageReport.barStarts(period: .month, now: now, calendar: calendar).count == 30)
        #expect(UsageReport.bucket(of: hours(-0.5), in: week, now: now) == 6)
        #expect(UsageReport.bucket(of: hours(1), in: week, now: now) == nil)
    }

    @Test("Proyectos: los 7 primeros y el resto en «Otros»")
    func proyectosConOtros() {
        let values = Dictionary(uniqueKeysWithValues: (1...9).map { ("p\($0)", $0 * 10) })
        let top = UsageReport.top(values, 7, others: "Otros")
        #expect(top.count == 8)
        #expect(top.first == NamedCount(name: "p9", value: 90))
        #expect(top.last == NamedCount(name: "Otros", value: 30))
    }

    @Test("Días laborables del periodo, al menos uno")
    func diasLaborables() {
        let week = DateInterval(start: calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!, end: now)
        #expect(UsageReport.workdays(in: week, calendar: calendar) == 5)
        let sunday = calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: now))!
        #expect(UsageReport.workdays(in: DateInterval(start: sunday, duration: 3600), calendar: calendar) == 1)
    }

    @Test("Modelos con nombre corto y herramientas por número de usos")
    func modelosYHerramientas() throws {
        #expect(UsageReport.modelName("claude-opus-5-5") == "Opus 5.5")
        #expect(UsageReport.modelName("claude-sonnet-4-5-20250929") == "Sonnet 4.5")
        #expect(UsageReport.modelName("claude-3-5-haiku-20241022") == "Haiku 3.5")
        #expect(UsageReport.modelName("claude-opus-4-6[1m]") == "Opus 4.6")
        #expect(UsageReport.modelName("gpt-x") == "gpt-x")
        let d = try data([
            assistant("a", at: hours(-1), output: 30, tools: [("t1", "Bash"), ("t2", "Bash")]),
            assistant("b", at: hours(-1), model: "claude-haiku-5-5", output: 10, tools: [("t3", "Read")]),
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.models == [NamedCount(name: "Opus 5.5", value: 30), NamedCount(name: "Haiku 5.5", value: 10)])
        #expect(r.tools == [NamedCount(name: "Bash", value: 2), NamedCount(name: "Read", value: 1)])
    }

    // MARK: Tiempo trabajando y conversaciones

    @Test("Tiempo trabajando: del prompt a la última respuesta del turno, sin cruzar huecos de más de 10 min")
    func tiempoTrabajando() throws {
        let d = try data([
            user("u1", at: hours(-3)),
            assistant("a", at: hours(-3).addingTimeInterval(60), output: 1),
            assistant("b", at: hours(-3).addingTimeInterval(300), output: 1),
            // Hueco de 20 min: ya no es el mismo trabajo.
            assistant("c", at: hours(-3).addingTimeInterval(1500), output: 1),
            user("u2", at: hours(-2)),
            assistant("d", at: hours(-2).addingTimeInterval(120), output: 1),
            user("u3", at: hours(-1)),
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.turns == 2)
        #expect(r.workingTime == 420)
        #expect(r.averageTurn == 210)
        #expect(r.prompts == 3)
    }

    @Test("Conversaciones más grandes: por tokens nuevos, con prompts y contexto máximo de la principal")
    func conversacionesMasGrandes() throws {
        let d = try data([
            user("u1", at: hours(-2)),
            assistant("a", at: hours(-2), input: 10, cacheRead: 150_000, cacheCreation: 10_000),
            assistant("b", at: hours(-1.5), session: "s2", cwd: "/Users/a/taller", output: 5),
            assistant("c", at: hours(-1), input: 1, cacheRead: 190_000, sidechain: true),
            #"{"type":"custom-title","customTitle":"Mi conversación","sessionId":"s1"}"#,
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.conversations == 2)
        #expect(r.largest.map(\.id) == ["s1", "s2"])
        let first = try #require(r.largest.first)
        #expect(first.title == "Mi conversación")
        #expect(first.prompts == 1)
        #expect(first.fresh == 10_011)
        #expect(first.maxContext?.percent == 80)
        #expect(first.last == hours(-1))
        #expect(first.folder == "/Users/a/acme2")
    }

    // MARK: Año, horas y bloques

    @Test("Heatmap del año: 53 semanas de lunes a domingo, días futuros vacíos, rachas y récord")
    func heatmapYRachas() throws {
        let day: (Int) -> Date = { self.now.addingTimeInterval(Double(-$0) * 86_400) }
        var lines: [String] = []
        // Racha actual: hoy y los 3 días anteriores. Antes, un hueco y una racha de 5.
        for n in 0...3 { lines.append(assistant("r\(n)", at: day(n), output: 10)) }
        for n in 10...14 { lines.append(assistant("l\(n)", at: day(n), output: n == 12 ? 500 : 10)) }
        let r = UsageReport(data: try data(lines), period: .month, now: now, calendar: calendar)
        let year = r.year
        #expect(year.cells.count == 371)
        #expect(calendar.component(.weekday, from: try #require(year.cells[0]).date) == 2)
        // Miércoles: el jueves a domingo de esta semana aún no han llegado.
        #expect(year.cells.suffix(4).allSatisfy { $0 == nil })
        #expect(year.currentStreak == 4)
        #expect(year.longestStreak == 5)
        #expect(year.record?.fresh == 500)
        #expect(year.activeDays == 9)
    }

    @Test("Racha actual: si hoy aún no hay uso, cuenta hasta ayer")
    func rachaHastaAyer() throws {
        let d = try data([assistant("a", at: now.addingTimeInterval(-86_400), output: 1)])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.year.currentStreak == 1)
    }

    @Test("Cuándo trabajas: prompts por día de la semana y hora, hora pico y fuera de 8–20 h")
    func cuandoTrabajas() throws {
        let d = try data([
            user("u1", at: hours(-1)), user("u2", at: hours(-0.9)),
            user("u3", at: hours(-14)),
            user("u4", at: now.addingTimeInterval(-100 * 86_400)),
        ])
        let r = UsageReport(data: d, period: .today, now: now, calendar: calendar)
        #expect(r.hours.total == 3)
        #expect(r.hours.counts[2][14] == 2)
        #expect(r.hours.peak?.weekday == 2)
        #expect(r.hours.peak?.hour == 14)
        #expect(abs(r.hours.outsideWorkingHours - 1.0 / 3) < 0.001)
    }

    @Test("Bloque de 5 h: empieza en la hora en punto y se abre otro al acabar o tras 5 h sin uso")
    func bloqueDeCincoHoras() {
        let u = TokenUsage(output: 10)
        // 9:40 abre el bloque de 9:00 a 14:00; 14:20 abre otro de 14:00 a 19:00.
        let block = UsageReport.currentBlock([(hours(-5.33), u), (hours(-1), u), (hours(-0.67), u)],
                                             now: now, calendar: calendar)
        #expect(block?.start == hours(-1))
        #expect(block?.usage.output == 20)
        #expect(block?.end == hours(4))
        // Nada en las últimas 5 h: sin bloque.
        #expect(UsageReport.currentBlock([(hours(-6), u)], now: now, calendar: calendar) == nil)
    }

    @Test("Nivel del heatmap: 0 sin uso y de 1 a 5 hasta el máximo")
    func nivelesDelHeatmap() {
        #expect(UsageReport.heatLevel(0, max: 100) == 0)
        #expect(UsageReport.heatLevel(1, max: 100) == 1)
        #expect(UsageReport.heatLevel(50, max: 100) == 3)
        #expect(UsageReport.heatLevel(100, max: 100) == 5)
    }
}
