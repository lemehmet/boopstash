import Foundation
import Testing
@testable import BoopstashCore

#if os(macOS)
/// Fix (ADR 0016, #315): what a request carries and nothing more, when it
/// can go, and that it takes Generate's path to the helper.
struct ScriptFixTests {
    static let script = "function main(state) {\n  state.text = \"\\n\".join([]);\n}"
    static let place = ScriptErrorLocation(line: 2, column: 22)

    /// The user's message of a request.
    func sent(_ request: ScriptFixRequest) -> String {
        let messages = ModelChat.messages(for: request)
        #expect(messages.map(\.role) == ["system", "user"])
        #expect(messages.first?.content == ScriptFixPrompt.instructions)
        return messages.last?.content ?? ""
    }

    @Test func aWorkbenchNoteGivesBackItsMessageAndPlace() {
        let response = ScriptResponse(outputs: [], errors: ["TypeError: no", "posted"], infos: ["hi"], errorLocations: [0: Self.place])
        let result = ScriptWorkbenchResult.make(response: response, fullText: "a", selections: [])
        let errors = ScriptFix.errors(of: result)
        #expect(errors == [ScriptFixError(message: "TypeError: no", location: Self.place), ScriptFixError(message: "posted")])
        #expect(errors.map(\.shown) == ["TypeError: no (line 2, column 22)", "posted"])
        #expect(ScriptFix.errors(of: nil).isEmpty)
    }

    @Test func anErrorIsSentWordForWordWithItsLineOfTheScriptQuoted() {
        let text = sent(ScriptFixRequest(script: Self.script, errors: [
            ScriptFixError(message: "TypeError: not a function", location: Self.place),
            ScriptFixError(message: "no number in ticket 4821"),
        ], instruction: " join them "))
        #expect(text == """
        The script was written for this task: join them

        The script:
        ```js
        \(Self.script)
        ```

        Running it failed:
        TypeError: not a function (line 2, column 22)
        Line 2 of the script is: `state.text = "\\n".join([]);`
        no number in ticket 4821
        """)
    }

    /// The messages can quote the note: left out, only places and lines
    /// of the script go, and an error without a place goes not at all.
    @Test func withoutMessagesOnlyPlacesAndScriptLinesAreSent() {
        let request = ScriptFixRequest(script: Self.script, errors: [
            ScriptFixError(message: "TypeError: secret from the note", location: Self.place),
            ScriptFixError(message: "posted secret"),
        ], includesErrorMessages: false)
        let text = sent(request)
        #expect(!text.contains("secret"))
        #expect(text.hasSuffix("Running it failed:\nAn error at line 2, column 22\nLine 2 of the script is: `state.text = \"\\n\".join([]);`"))
        #expect(request.saysWhatFailed)
    }

    @Test func theUsersWordsExamplesAndLinesGoInThatOrder() {
        let text = sent(ScriptFixRequest(script: Self.script, complaint: " All on one line. ",
                                         examples: [ScriptExample(line: 3, text: "a b", expected: "a\nb"), ScriptExample(line: 5, text: "c")],
                                         lines: ScriptFixLines(input: "a b\nc", observed: .output("a,b"))))
        #expect(!text.contains("Running it failed"))
        #expect(!text.contains("written for this task"))
        #expect(text.hasSuffix("""
        What is wrong, in the user's words:
        All on one line.

        Lines of the text marked as examples:
        This line:
        a b
        must become exactly:
        a
        b

        A line the script must handle:
        c

        Some lines of the text:
        a b
        c

        What the script made of those lines:
        a,b
        """))
        let failed = sent(ScriptFixRequest(script: Self.script, complaint: "x", lines: ScriptFixLines(input: "a", observed: .errors(["E (line 1, column 1)"]))))
        #expect(failed.hasSuffix("Some lines of the text:\na\n\nOn those lines the script failed:\nE (line 1, column 1)"))
        let empty = sent(ScriptFixRequest(script: Self.script, complaint: "x", lines: ScriptFixLines(input: "a", observed: .output(""))))
        #expect(empty.hasSuffix("What the script made of those lines:\n(an empty text)"))
    }

    @Test func withoutTheTickNoLinesGo() {
        let text = sent(ScriptFixRequest(script: Self.script, complaint: "x", lines: nil))
        #expect(!text.contains("Some lines of the text"))
    }

    /// The fix prompt cannot say there is no require (ADR 0016).
    @Test func theFixPromptKeepsTheBundledLibraries() {
        #expect(ScriptFixPrompt.instructions.contains("require('@boop/…')"))
        #expect(!ScriptFixPrompt.instructions.contains("There is no require"))
    }

    @Test func observedIsTheOutputOrTheShownErrors() {
        #expect(ScriptFixLines.observed(ScriptResponse(outputs: ["A"])) == .output("A"))
        #expect(ScriptFixLines.observed(ScriptResponse(outputs: [])) == .output(""))
        #expect(ScriptFixLines.observed(ScriptResponse(outputs: [], errors: ["E"], errorLocations: [0: Self.place]))
            == .errors(["E (line 2, column 22)"]))
    }

    // MARK: When Fix can go

    @Test func fixNeedsAScriptAndSomethingThatSaysWhatFailed() {
        #expect(ScriptFix.problem(ScriptFixRequest(script: " \n", complaint: "x")) == "There is no script to fix.")
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script)) == "Say what is wrong, or give a marked line what it should become.")
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, complaint: " \n ")) != nil)
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, complaint: "wrong")) == nil)
        // An example says what failed only when it says what the line should become.
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, examples: [ScriptExample(line: 1, text: "a")])) != nil)
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, examples: [ScriptExample(line: 1, text: "a", expected: "b")])) == nil)
        // An error with its message, or with a place, says what failed.
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, errors: [ScriptFixError(message: "posted")])) == nil)
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, errors: [ScriptFixError(message: "E", location: Self.place)],
                                                   includesErrorMessages: false)) == nil)
    }

    /// Basil's case on #316: a place-less error whose message is left out
    /// says nothing, so the user's words are needed.
    @Test func aPlacelessErrorWithoutItsMessageNeedsTheUsersWords() {
        let request = ScriptFixRequest(script: Self.script, errors: [ScriptFixError(message: "posted")], includesErrorMessages: false)
        #expect(!request.saysWhatFailed)
        #expect(ScriptFix.problem(request) == "The errors have no place in the script and their messages are left out: say what is wrong.")
        var said = request
        said.complaint = "It drops lines."
        #expect(ScriptFix.problem(said) == nil)
    }

    /// Basil, #317 round 2: a blank posted error says nothing (Sum All
    /// posts one); errors of the included lines say what failed.
    @Test func aBlankErrorSaysNothingAndTheLinesErrorsDo() {
        let blank = ScriptFixRequest(script: Self.script, errors: [ScriptFixError(message: " ")])
        #expect(!blank.saysWhatFailed)
        #expect(ScriptFix.problem(blank) != nil)
        #expect(!sent(ScriptFixRequest(script: Self.script, errors: [ScriptFixError(message: "")], complaint: "x")).contains("Running it failed"))
        let failing = ScriptFixRequest(script: Self.script, lines: ScriptFixLines(input: "a", observed: .errors(["TypeError: no"])))
        #expect(failing.saysWhatFailed && ScriptFix.problem(failing) == nil)
        let quiet = ScriptFixRequest(script: Self.script, lines: ScriptFixLines(input: "a", observed: .errors([""])))
        #expect(ScriptFix.problem(quiet) != nil)
    }

    /// Basil, #317 round 2: the quoted line is the line JavaScriptCore
    /// counted, whatever ends the lines.
    @Test func theQuotedLineFollowsJavaScriptsLineEndings() {
        for separator in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}"] {
            let script = ["function main(state) {", "  boom();", "}"].joined(separator: separator)
            #expect(ScriptFixPrompt.quotedLine(2, of: script) == "`boom();`", "\(separator.unicodeScalars.map(\.value))")
            #expect(ScriptFixPrompt.quotedLine(4, of: script) == nil)
        }
    }

    @Test func includedLinesMustHaveTextAndFit() {
        let blank = ScriptFixRequest(script: Self.script, complaint: "x", lines: ScriptFixLines(input: " \n", observed: .output("")))
        #expect(ScriptFix.problem(blank) == "Add the lines to send, or untick Include input and output.")
        let long = ScriptFixRequest(script: Self.script, complaint: "x",
                                    lines: ScriptFixLines(input: String(repeating: "x", count: 2_001), observed: .output("")))
        #expect(ScriptFix.problem(long, allowance: .standard)?.hasPrefix("The request is longer than the model can take.") == true)
        #expect(ScriptFix.problem(long, allowance: .tokens(context: 32_768, reply: 2_048)) == nil)
        #expect(ScriptFix.problem(long, allowance: .tokens(context: 2_048, reply: 1_024)) != nil)
        // The fixed prompt alone takes room in a small context.
        #expect(ScriptFix.problem(ScriptFixRequest(script: Self.script, complaint: "x"), allowance: .tokens(context: 600, reply: 64)) != nil)
    }

    @Test func theHintAsksForTheIntentWhenThereIsNoInstruction() {
        #expect(ScriptFix.hint(hasInstruction: true) == "One problem at a time is fixed best.")
        #expect(ScriptFix.hint(hasInstruction: false).hasPrefix("Say what the script should do as well as what it does wrong"))
    }

    // MARK: The request path

    actor Recorder: ScriptGenerator {
        var fixes: [ScriptFixRequest] = []
        let answer: Result<String, ScriptGenerationFailure>
        init(_ answer: Result<String, ScriptGenerationFailure>) { self.answer = answer }
        func availability() async -> ScriptGeneratorAvailability { .notConfigured }
        func generate(_ request: ScriptGenerationRequest) async -> Result<String, ScriptGenerationFailure> { .failure(.noScript) }
        func fix(_ request: ScriptFixRequest) async -> Result<String, ScriptGenerationFailure> {
            fixes.append(request)
            return answer
        }
    }

    @Test func aRefusedRequestNeverReachesTheGenerator() async {
        let recorder = Recorder(.success("function main(state) {}"))
        #expect(await ScriptFix.run(recorder, ScriptFixRequest(script: Self.script)) == .failure(.failed("Say what is wrong, or give a marked line what it should become.")))
        #expect(await recorder.fixes.isEmpty)
        let request = ScriptFixRequest(script: Self.script, complaint: "x")
        #expect(await ScriptFix.run(recorder, request) == .success("function main(state) {}"))
        #expect(await recorder.fixes == [request])
        #expect(await ScriptFix.run(Recorder(.success(" \n")), request) == .failure(.noScript))
    }

    @Test func theEndpointSendsFixesTwoMessagesThroughTheHelper() async throws {
        let helper = ModelEndpointTests.FakeHelper(ModelServiceResponse(status: 200, body: try JSONSerialization.data(withJSONObject: [
            "choices": [["index": 0, "message": ["role": "assistant", "content": "```js\nfunction main(state) {}\n```"], "finish_reason": "stop"]],
        ])))
        let settings = ModelEndpointSettings(baseURL: "http://localhost:8080", model: "m")
        let generator = ModelEndpointGenerator(settings: { settings }, apiKey: { _ in nil }, transport: { await helper.send($0) })
        let shown = ScriptGeneration.destination(await generator.availability())
        let request = ScriptFixRequest(script: Self.script, complaint: "All on one line.", destination: shown)
        #expect(await generator.fix(request) == .success("function main(state) {}"))
        let sent = try #require(await helper.requests.first)
        #expect(sent.call == .chat)
        let data = try #require(sent.body)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages == ModelChat.messages(for: request).map { ["role": $0.role, "content": $0.content] })

        // Settings that no longer give the destination shown send nothing.
        var moved = request
        moved.destination = ScriptGeneratorDestination(summary: "elsewhere", host: "far.example", locality: .elsewhere)
        guard case .failure(.unavailable) = await generator.fix(moved) else {
            Issue.record("a fix for a destination no longer shown was sent")
            return
        }
        #expect(await helper.requests.count == 1)
    }
}
#endif
