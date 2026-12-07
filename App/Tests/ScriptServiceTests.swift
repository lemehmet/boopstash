import AppKit
import BoopstashCore
import Testing
@testable import Boopstash

/// Scripts through the real script service (ADR 0007): Boop's API, its
/// bundled scripts, the sandbox and the time limit.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct ScriptServiceTests {
    let runner = LiveScriptRunner()

    func script(_ body: String) -> String {
        "/**\n{\"api\":1,\"name\":\"Test\"}\n**/\n" + body
    }

    func run(_ source: String, on text: String = "abc", selection: String? = nil, timeLimit: Double = 2) async -> ScriptResponse {
        await runner.run(ScriptRequest(scriptName: "Test", source: source,
                                       states: [ScriptState(selection: selection, fullText: text)], timeLimit: timeLimit))
    }

    @Test func aScriptChangesTheText() async {
        let response = await run(script("function main(state) { state.text = state.text.toUpperCase() }"))
        #expect(response == ScriptResponse(outputs: ["ABC"]))
    }

    #if DEBUG
    /// The workbench shot's script (#332) does what the shot shows: the
    /// warnings and errors of its demo note are kept, without their date.
    @Test func theDemoWorkbenchScriptKeepsWarningsAndErrors() async throws {
        let notes = try DemoNotes.store().notes(matching: NoteQuery())
        let log = try #require(notes.dropFirst(DemoNotes.workbenchNote).first).body
        let response = await run(DemoNotes.workbenchScript, on: log)
        #expect(response.errors.isEmpty, "\(response.errors)")
        #expect(response.outputs == ["""
            09:14:03Z WARN  api  slow query id=8f3b table=line_items duration=1240ms
            09:14:05Z ERROR api  upstream timeout id=8f3c host=payments.example.com attempt=2
            """])
    }
    #endif

    @Test func boopLibrariesLoad() async {
        let source = script("const { encode } = require('@boop/base64'); function main(state) { state.text = encode(state.text) }")
        #expect(await run(source).outputs == ["YWJj"])
    }

    @Test func messagesComeBack() async {
        let response = await run(script("function main(state) { state.postInfo('fyi'); state.postError('bad input') }"))
        #expect(response.infos == ["fyi"])
        #expect(response.errors == ["bad input"])
        #expect(response.outputs.isEmpty, "a run that posted an error changes nothing")
    }

    @Test func exceptionsAreReported() async {
        let response = await run(script("function main(state) { null.x }"))
        #expect(response.outputs.isEmpty)
        #expect(response.errors.first?.hasPrefix("[Test] TypeError") == true, "\(response.errors)")
    }

    // MARK: Where an error is (#309)

    @Test func aSyntaxErrorSaysItsLine() async {
        let source = "function main(state) {\n  state.text = 'x'\n  let = = 1\n}\n"
        let response = await run(source)
        #expect(response.errors.first?.hasPrefix("[Test] SyntaxError") == true, "\(response.errors)")
        #expect(response.errorLocations[0]?.line == 3, "\(response.errorLocations)")
        #expect(response.shownErrors.first?.contains("(line 3, column ") == true, "\(response.shownErrors)")
    }

    @Test func anExceptionInMainSaysItsLine() async {
        let source = "function main(state) {\n  const a = 1\n\n    null.x\n}\n"
        let response = await run(source)
        #expect(response.errors.first?.hasPrefix("[Test] TypeError") == true, "\(response.errors)")
        let location = response.errorLocations[0]
        #expect(location?.line == 4, "\(response.errorLocations)")
        // Somewhere in "    null.x", counted from 1.
        #expect((5...11).contains(location?.column ?? 0), "\(response.errorLocations)")
    }

    @Test func anExceptionAtTheTopLevelSaysItsLine() async {
        let response = await run("const a = 1\nmissing()\nfunction main(state) {}\n")
        #expect(response.errors.first?.hasPrefix("[Test] ReferenceError") == true, "\(response.errors)")
        #expect(response.errorLocations[0]?.line == 2, "\(response.errorLocations)")
    }

    @Test func anExceptionInALibrarySaysWhereTheScriptCalledIt() async {
        // js-yaml's `load` throws on a stream of two documents: the place
        // is the script's line that called it, never the library's.
        let source = "const yaml = require('@boop/js-yaml')\nfunction main(state) {\n  state.text = yaml.load('a: 1\\n---\\nb: 2')\n}\n"
        let response = await run(source)
        #expect(response.errors.first?.contains("expected a single document") == true, "\(response.errors)")
        #expect(response.errorLocations[0]?.line == 3, "\(response.errorLocations)")
    }

    @Test func anErrorFromAThrowingToStringKeepsItsOwnPlace() async {
        // Building the message throws again: the outer error keeps its own
        // place, and the inner one, raised while it was read, is dropped (#312).
        let source = "function main(state) {\n  const e = new Error('outer')\n  e.toString = function () { throw new Error('inner') }\n  throw e\n}\n"
        let response = await run(source)
        #expect(response.errors.count == 1, "\(response.errors)")
        let outer = response.errors.firstIndex { !$0.contains("inner") }
        #expect(outer != nil, "\(response.errors)")
        if let outer { #expect(response.errorLocations[outer]?.line == 2, "\(response.errors) \(response.errorLocations)") }
    }

    /// #312: an exception whose `toString` throws the exception itself ran
    /// the handler again from inside it, without end, until the run was
    /// stopped. The nested exception is dropped; the outer one is reported.
    @Test func anExceptionThatThrowsItselfWhileReadIsStillReported() async {
        let source = "function main(state) {\n  const e = { toString() { throw e } }\n  throw e\n}\n"
        let started = Date()
        let response = await run(source)
        #expect(response.errors.count == 1, "\(response.errors)")
        #expect(response.errors.first?.hasPrefix("[Test] ") == true, "\(response.errors)")
        #expect(!response.errors.contains { $0.localizedCaseInsensitiveContains("stopped") })
        #expect(Date().timeIntervalSince(started) < 1.5, "well inside the time limit")
    }

    /// The case #312 was filed with: a getter that throws the exception.
    /// JavaScriptCore does not call the handler for it (the property reads
    /// as nothing), so it never looped; kept so it stays that way.
    @Test func anExceptionWhoseGetterThrowsItselfIsReportedWithItsMessage() async {
        let source = "function main(state) {\n  const e = { get sourceURL() { throw e }, get stack() { throw e }, toString() { return 'boom' } }\n  throw e\n}\n"
        let response = await run(source)
        #expect(response.errors == ["[Test] boom"], "\(response.errors)")
    }

    @Test func aPostedErrorAndAThrownStringHaveNoPlace() async {
        let posted = await run(script("function main(state) { state.postError('bad input') }"))
        #expect(posted.errors == ["bad input"] && posted.errorLocations.isEmpty)
        let thrown = await run("function main(state) {\n  throw 'no'\n}\n")
        #expect(thrown.errors == ["[Test] no"] && thrown.errorLocations.isEmpty, "\(thrown)")
    }

    /// Nothing reaches the network or the disk: none of these exist, and
    /// `require` resolves only Boop's bundled libraries.
    @Test func scriptsHaveNoNetworkFilesOrTimers() async {
        let probe = script("""
        function main(state) {
            state.text = [typeof fetch, typeof XMLHttpRequest, typeof setTimeout, typeof WebSocket,
                          String(require('fs')), String(require('@boop/../../../etc/hosts')),
                          String(require('/etc/hosts'))].join(',')
        }
        """)
        #expect(await run(probe).outputs == [Array(repeating: "undefined", count: 7).joined(separator: ",")])
    }

    @Test func aRunawayScriptIsStoppedAndTheNextRunWorks() async {
        let started = ContinuousClock.now
        let response = await run(script("function main(state) { while (true) {} }"), timeLimit: 1)
        #expect(ContinuousClock.now - started < .seconds(10))
        #expect(response.outputs.isEmpty)
        #expect(response.errors.first?.contains("was stopped") == true, "\(response.errors)")
        #expect(await run(script("function main(state) { state.text = 'ok' }")).outputs == ["ok"])
    }

    @Test func insertGoesAtTheCaret() async {
        let response = await runner.run(ScriptRequest(scriptName: "Test", source: script("function main(state) { state.insert('X') }"),
                                                      states: [ScriptState(selection: nil, fullText: "ab", insertIndex: 1)]))
        #expect(response.outputs == ["aXb"])
    }

    /// Scripts that, as in Boop, throw rather than post an error on input
    /// they cannot read get input they can.
    static let fixtures = [
        "Minify JSON": #"{"a": [1, 2]}"#,
        "Hex To ASCII": "48656c6c6f",
    ]

    /// Every bundled Boop script loads and runs on ordinary text without an
    /// exception. Posting an error (bad input for that script) is fine.
    @Test func everyBundledScriptRuns() async {
        let library = ScriptLibrary.bundled()
        #expect(library.problems.isEmpty, "\(library.problems)")
        #expect(library.scripts.count >= 70)
        var failures: [String] = []
        for script in library.scripts {
            let response = await runner.run(ScriptRequest(
                scriptName: script.name, source: script.source,
                states: [ScriptState(selection: nil, fullText: Self.fixtures[script.name]
                                     ?? "Hello, World! 42\n{\"a\": [1, 2]}\nhttps://example.com/?q=a b")]))
            if let exception = response.errors.first(where: { $0.hasPrefix("[\(script.name)]") }) {
                failures.append(exception)
            }
        }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }

    /// As in Boop, a `fullText` write on a selection changes nothing:
    /// Collapse builds its result from the selection but assigns
    /// `fullText`, and must not replace the whole note.
    @Test func fullTextWritesOnASelectionAreIgnored() async {
        let collapse = try! #require(ScriptLibrary.bundled().scripts.first { $0.name == "Collapse lines" })
        let response = await runner.run(ScriptRequest(scriptName: collapse.name, source: collapse.source,
                                                      states: [ScriptState(selection: "a\nb", fullText: "keep\na\nb\nend")]))
        #expect(response.errors.isEmpty)
        let edits = ScriptEdits.replacements(fullText: "keep\na\nb\nend", selections: [NSRange(location: 5, length: 3)], response: response)
        #expect(edits?.count == 1 && edits?[0].0 == NSRange(location: 5, length: 3), "only the selection is replaced")
    }

    /// A result for a note that was closed meanwhile is not applied to the
    /// editor that is gone.
    @Test func aResultForAClosedNoteIsDropped() async {
        let (_, view) = BoopTextView.makeScrollable()
        view.string = "abc"
        var message: String?
        view.showMessage = { message = $0 }
        let upper = try! BoopScript.parse(script("function main(state) { state.text = state.text.toUpperCase() }"), id: "t/u.js", bundled: false).get()
        await view.run(upper, with: runner)
        #expect(view.string == "abc")
        #expect(message == "Test finished after its note was closed, so its result was not applied.")
    }

    @Test func unchangedSelectionsStaySelected() async {
        let (scroll, view) = BoopTextView.makeScrollable()
        scroll.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        view.string = " one |two"
        view.selectedRanges = [NSValue(range: NSRange(location: 0, length: 5)), NSValue(range: NSRange(location: 6, length: 3))]
        let trim = try! BoopScript.parse(script("function main(state) { state.text = state.text.trim() }"), id: "test/trim.js", bundled: false).get()
        await view.run(trim, with: runner)
        #expect(view.string == "one|two")
        #expect(view.selectedRanges.map(\.rangeValue) == [NSRange(location: 0, length: 3), NSRange(location: 4, length: 3)])
        window.close()
    }

    /// Two windows' pickers each run in their own editor (#85): the model
    /// keeps no shared target for one to overwrite.
    @Test func eachPickerRunsInItsOwnEditor() async throws {
        let model = AppModel(store: try .inMemory())
        func editor(_ text: String) -> (NSWindow, BoopTextView) {
            let (scroll, view) = BoopTextView.makeScrollable()
            scroll.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
            let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = scroll
            view.string = text
            return (window, view)
        }
        let (windowA, a) = editor("first")
        let (windowB, b) = editor("second")
        let pickerA = PickerTarget(editor: a)
        let pickerB = PickerTarget(editor: b)  // opened later in the other window
        // The other window is key now: a picker that looked up the key
        // editor instead of its own would run in B.
        model.keyResponder = { b }
        let upper = try BoopScript.parse(script("function main(state) { state.text = state.text.toUpperCase() }"), id: "t/u.js", bundled: false).get()
        pickerA.run(upper, with: model)
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, a.string != "FIRST" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(a.string == "FIRST")
        #expect(b.string == "second")
        _ = pickerB
        windowA.close()
        windowB.close()
    }

    @Test func theEditorAppliesARunAsOneUndoableEdit() async {
        let (scroll, view) = BoopTextView.makeScrollable()
        scroll.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        view.string = "one two three"
        view.selectedRanges = [NSValue(range: NSRange(location: 0, length: 3)), NSValue(range: NSRange(location: 8, length: 5))]
        let upper = try! BoopScript.parse(script("function main(state) { state.text = state.text.toUpperCase() }"),
                                          id: "test/upper.js", bundled: false).get()
        await view.run(upper, with: runner)
        #expect(view.string == "ONE two THREE")
        #expect(view.selectedRanges.map(\.rangeValue) == [NSRange(location: 0, length: 3), NSRange(location: 8, length: 5)])
        view.undoManager?.undo()
        #expect(view.string == "one two three")
        window.close()
    }
}
