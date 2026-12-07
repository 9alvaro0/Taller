import Foundation
import Testing
import TallerCore

@Suite struct ShellQuoteTests {
    /// Lo que la shell imprime tras interpretar `printf '%s' <entrecomillado>`.
    private func roundTrip(_ s: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "printf '%s' \(ShellQuote.quote(s))"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    @Test func formaBasica() {
        #expect(ShellQuote.quote("abc") == "'abc'")
        #expect(ShellQuote.quote("it's") == #"'it'\''s'"#)
        #expect(ShellQuote.quote("") == "''")
    }

    @Test(arguments: [
        "/Users/x/Library/Application Support/Taller",
        "$HOME y $(whoami)",
        "`date` y ${PATH}",
        "comilla ' simple y \" doble",
        "acentos: canción, año, ñandú",
        "* ? [a] ~ ; & | < > \\ !",
        "salto\nde línea",
    ])
    func laShellLoDevuelveLiteral(_ s: String) throws {
        #expect(try roundTrip(s) == s)
    }
}
