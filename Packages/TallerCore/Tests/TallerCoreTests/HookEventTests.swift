import Foundation
import Testing
@testable import TallerCore

@Suite struct HookEventTests {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    @Test func activityBashShort() {
        let a = HookEvent.activity(tool: "Bash", input: ["command": "xcodebuild -scheme ACME2 build"])
        #expect(a == "Bash · xcodebuild -scheme ACME2 build")
    }

    @Test func activityBashTruncatesAt40() {
        let cmd = String(repeating: "a", count: 60)
        let a = HookEvent.activity(tool: "Bash", input: ["command": cmd])
        #expect(a == "Bash · " + String(repeating: "a", count: 40) + "…")
    }

    @Test func activityEditWriteRead() {
        let input: [String: Any] = ["file_path": "/a/b/PedidosViewModel.swift"]
        #expect(HookEvent.activity(tool: "Edit", input: input) == "Editando PedidosViewModel.swift")
        #expect(HookEvent.activity(tool: "MultiEdit", input: input) == "Editando PedidosViewModel.swift")
        #expect(HookEvent.activity(tool: "Write", input: input) == "Editando PedidosViewModel.swift")
        #expect(HookEvent.activity(tool: "Read", input: ["file_path": "/x/PedidosListView.swift"]) == "Leyendo PedidosListView.swift")
    }

    @Test func activityOtherToolReturnsName() {
        #expect(HookEvent.activity(tool: "Grep", input: ["pattern": "x"]) == "Grep")
    }

    @Test func parseNotificationPermission() {
        let e = HookEvent.parse(event: "Notification", payload: data(#"{"message":"Claude needs your permission to use Bash"}"#))
        #expect(e == .permissionPrompt(message: "Claude needs your permission to use Bash"))
    }

    @Test func parseNotificationIdleByType() {
        let e = HookEvent.parse(event: "Notification", payload: data(#"{"message":"hola","notification_type":"idle_prompt"}"#))
        #expect(e == .notification(message: "hola", isIdleReminder: true))
    }

    @Test func parseNotificationIdleByMessage() {
        let e = HookEvent.parse(event: "Notification", payload: data(#"{"message":"Claude is Waiting For Your Input"}"#))
        #expect(e == .notification(message: "Claude is Waiting For Your Input", isIdleReminder: true))
    }

    @Test func parseNotificationTypesWaiting() {
        let permission = HookEvent.parse(event: "Notification", payload: data(#"{"message":"waiting for your input","notification_type":"permission_prompt"}"#))
        #expect(permission == .permissionPrompt(message: "waiting for your input"))
        let question = HookEvent.parse(event: "Notification", payload: data(#"{"message":"waiting for your input","notification_type":"elicitation_dialog"}"#))
        #expect(question == .notification(message: "waiting for your input", isIdleReminder: false))
    }

    @Test func parseNotificationUnknownTypeIgnored() {
        #expect(HookEvent.parse(event: "Notification", payload: data(#"{"message":"ok","notification_type":"auth_success"}"#)) == nil)
    }

    @Test func parseTruncatedPayloads() {
        let broken = data(#"{"tool_response":"aaaa"#)
        #expect(HookEvent.parse(event: "PostToolUse", payload: broken) == .postToolUse)
        #expect(HookEvent.parse(event: "Stop", payload: broken) == .stop)
        #expect(HookEvent.parse(event: "UserPromptSubmit", payload: broken) == .userPromptSubmit)
        #expect(HookEvent.parse(event: "SessionEnd", payload: broken) == .processExited)
        #expect(HookEvent.parse(event: "PreToolUse", payload: broken) == nil)
        #expect(HookEvent.parse(event: "Notification", payload: broken) == nil)
        #expect(HookEvent.parse(event: "SessionStart", payload: broken) == nil)
    }

    @Test func parseSessionStart() {
        let e = HookEvent.parse(event: "SessionStart", payload: data(#"{"session_id":"abc","source":"startup"}"#))
        #expect(e == .sessionStart(claudeSessionID: "abc"))
        #expect(HookEvent.parse(event: "SessionStart", payload: data("{}")) == .sessionStart(claudeSessionID: nil))
    }

    @Test func parsePreToolUse() {
        let e = HookEvent.parse(event: "PreToolUse", payload: data(#"{"tool_name":"Read","tool_input":{"file_path":"/x/A.swift"}}"#))
        #expect(e == .preToolUse(tool: "Read", activity: "Leyendo A.swift"))
    }

    @Test func parseSimpleEvents() {
        #expect(HookEvent.parse(event: "UserPromptSubmit", payload: data("{}")) == .userPromptSubmit)
        #expect(HookEvent.parse(event: "PostToolUse", payload: data("{}")) == .postToolUse)
        #expect(HookEvent.parse(event: "Stop", payload: data("{}")) == .stop)
        #expect(HookEvent.parse(event: "SessionEnd", payload: data(#"{"reason":"prompt_input_exit"}"#)) == .processExited)
    }

    @Test func parseSessionEndClearIsIgnored() {
        #expect(HookEvent.parse(event: "SessionEnd", payload: data(#"{"reason":"clear"}"#)) == nil)
        #expect(HookEvent.parse(event: "SessionEnd", payload: data(#"{"reason":"logout"}"#)) == .processExited)
        #expect(HookEvent.parse(event: "SessionEnd", payload: data("{}")) == .processExited)
    }

    @Test func parseUnknownAndBroken() {
        #expect(HookEvent.parse(event: "Foo", payload: data("{}")) == nil)
        #expect(HookEvent.parse(event: "PreToolUse", payload: data("{not json")) == nil)
    }

    @Test func parseHugeToolInputDoesNotCrash() {
        let big = String(repeating: "x", count: 1_000_000)
        let json = #"{"tool_name":"Bash","tool_input":{"command":"\#(big)"}}"#
        let e = HookEvent.parse(event: "PreToolUse", payload: data(json))
        #expect(e == .preToolUse(tool: "Bash", activity: "Bash · " + String(repeating: "x", count: 40) + "…"))
    }

    @Test func activityBashColapsaEspaciosYSaltos() {
        let a = HookEvent.activity(tool: "Bash", input: ["command": "git status \\\n  &&\t ls\n\n  -la  "])
        #expect(a == "Bash · git status \\ && ls -la")
        let long = "echo " + String(repeating: "a\n", count: 30)
        let b = HookEvent.activity(tool: "Bash", input: ["command": long])
        #expect(b == "Bash · " + String(("echo " + Array(repeating: "a", count: 30).joined(separator: " ")).prefix(40)) + "…")
        #expect(HookEvent.activity(tool: "Bash", input: ["command": " \n\t "]) == "Bash")
    }

    @Test func envelopeRoundTripAndKeys() throws {
        let id = UUID()
        let env = HookEnvelope(tallerSessionID: id, event: "Stop", payload: Data("{}".utf8))
        let enc = try JSONEncoder().encode(env)
        let obj = try #require(try JSONSerialization.jsonObject(with: enc) as? [String: Any])
        #expect(Set(obj.keys) == ["taller_session", "event", "payload"])
        #expect(obj["payload"] as? String == Data("{}".utf8).base64EncodedString())
        let dec = try JSONDecoder().decode(HookEnvelope.self, from: enc)
        #expect(dec.tallerSessionID == id)
        #expect(dec.event == "Stop")
        #expect(dec.payload == Data("{}".utf8))
    }

    @Test func parseCompactacion() {
        #expect(HookEvent.parse(event: "PreCompact", payload: data(#"{"trigger":"auto"}"#)) == .preCompact)
        #expect(HookEvent.parse(event: "PostCompact", payload: data(#"{"trigger":"manual"}"#)) == .postCompact(manual: true))
        #expect(HookEvent.parse(event: "PostCompact", payload: data(#"{"trigger":"auto"}"#)) == .postCompact(manual: false))
        // Sin trigger se toma como automática: Claude Code sigue con el turno.
        #expect(HookEvent.parse(event: "PostCompact", payload: data("{}")) == .postCompact(manual: false))
    }

    @Test func parseStopFailureTraduceElError() {
        let e = HookEvent.parse(event: "StopFailure", payload: data(#"{"error":"rate_limit","error_details":"429"}"#))
        #expect(e == .stopFailure(message: "Has llegado al límite de uso"))
        let auth = HookEvent.parse(event: "StopFailure", payload: data(#"{"error":"authentication_failed"}"#))
        #expect(auth == .stopFailure(message: "Falló la autenticación con Anthropic"))
        let other = HookEvent.parse(event: "StopFailure", payload: data(#"{"error":"algo_nuevo"}"#))
        #expect(other == .stopFailure(message: "La respuesta falló (algo_nuevo)"))
    }

    @Test func stopFailureConJSONRotoSigueAvisando() {
        #expect(HookEvent.parse(event: "StopFailure", payload: data("{roto")) == .stopFailure(message: "La respuesta falló"))
        #expect(HookEvent.parse(event: "PreCompact", payload: data("{roto")) == .preCompact)
    }
}
