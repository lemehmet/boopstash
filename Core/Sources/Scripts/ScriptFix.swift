import Foundation

// macOS only, as Generate is (ADR 0014, ADR 0016).
#if os(macOS)

/// An error of the last run, as Fix may send it (ADR 0016): its message as
/// the script or the engine wrote it, and its place in the script when it
/// has one.
public struct ScriptFixError: Sendable, Hashable {
    /// The message without the place the workbench adds to it. It can
    /// quote the note (a posted message, a thrown line, a parse error), so
    /// it is shown word for word before it is sent, and sent only when the
    /// user keeps "Include error messages" on.
    public var message: String
    public var location: ScriptErrorLocation?

    public init(message: String, location: ScriptErrorLocation? = nil) {
        self.message = message
        self.location = location
    }

    /// The error a workbench note shows: its text is the message with the
    /// place written after it (`ScriptResponse.shownErrors`).
    public init(note: ScriptWorkbenchResult.Note) {
        location = note.location
        if let location = note.location, note.text.hasSuffix(" (\(location.description))") {
            message = String(note.text.dropLast(" (\(location.description))".count))
        } else {
            message = note.text
        }
    }

    /// The message as the workbench shows it, with its place.
    public var shown: String {
        location.map { "\(message) (\($0.description))" } ?? message
    }
}

/// Lines of the text the user chose to send with Fix, and what the script
/// made of exactly those lines in the script service.
public struct ScriptFixLines: Sendable, Hashable {
    public var input: String
    public var observed: Observed

    public enum Observed: Sendable, Hashable {
        case output(String)
        case errors([String])
    }

    public init(input: String, observed: Observed) {
        self.input = input
        self.observed = observed
    }

    /// What a run of the script on `input` gave, as Fix shows and sends it.
    public static func observed(_ response: ScriptResponse) -> Observed {
        if !response.errors.isEmpty { return .errors(response.shownErrors) }
        return .output(response.outputs.first ?? "")
    }
}

/// What Fix sends (ADR 0016), as the workbench showed it: nothing in it is
/// read from the note when Fix is pressed.
public struct ScriptFixRequest: Sendable, Hashable {
    /// The script as the editor holds it.
    public var script: String
    /// The errors of the last run, and only when that run was of this
    /// script: the workbench leaves them out once the script is edited.
    public var errors: [ScriptFixError]
    /// The messages go with the errors. Off, only each error's place and
    /// its line of the script go, which are the script's text.
    public var includesErrorMessages: Bool
    /// What the user says is wrong.
    public var complaint: String
    /// The workbench's instruction, when it has one.
    public var instruction: String
    public var examples: [ScriptExample]
    /// The lines and their output, when the user ticked "Include input and
    /// output"; nil otherwise.
    public var lines: ScriptFixLines?
    /// Where the workbench said the request goes.
    public var destination: ScriptGeneratorDestination?

    public init(script: String, errors: [ScriptFixError] = [], includesErrorMessages: Bool = true, complaint: String = "",
                instruction: String = "", examples: [ScriptExample] = [], lines: ScriptFixLines? = nil,
                destination: ScriptGeneratorDestination? = nil) {
        self.script = script
        self.errors = errors
        self.includesErrorMessages = includesErrorMessages
        self.complaint = complaint
        self.instruction = instruction
        self.examples = examples
        self.lines = lines
        self.destination = destination
    }

    /// The errors as they are sent: each with a place, and, when messages
    /// are included, each with a message that says something. A blank
    /// posted error without a place says nothing and is not sent.
    var sentErrors: [ScriptFixError] {
        errors.filter { $0.location != nil || (includesErrorMessages && !$0.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    }

    /// The request says what failed: it carries an error message or an
    /// error's place, or the included lines failed with one.
    public var saysWhatFailed: Bool {
        if !sentErrors.isEmpty { return true }
        if case .errors(let failed)? = lines?.observed {
            return failed.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        return false
    }
}

/// BoopStash's fixed prompt for Fix, and the request text around the
/// script, the errors and the user's words. The wording is the one the
/// repair spike measured (`Spikes/ModelScriptSpike`, `RepairPrompts`),
/// less its "no require": a script written by hand may load one of the
/// bundled libraries, and a fix must keep it.
public enum ScriptFixPrompt {
    public static let instructions = """
    You fix small scripts for a text editor. A script is plain JavaScript that defines one function, main(state).
    - state.text is the text to transform, a string with lines separated by "\\n". Assign the result to state.text.
    - Use the JavaScript language itself: strings, arrays, regular expressions. There is no console, no files and no network. A script may load one of the editor's bundled libraries with require('@boop/…'): keep any the script loads, and add none.
    - The script runs on the whole text, which may be longer than any lines you are shown, so keep its rules general, never a list of values.
    - If the text cannot be transformed, call state.postError("why") and leave state.text alone.
    Change only what is needed to fix the problem you are told about. Reply with the complete corrected script in one ```js code block and nothing else.
    """

    /// The user's part of the request. Errors with a place quote that line
    /// of the script, so the model need not count lines.
    public static func request(for fix: ScriptFixRequest) -> String {
        var parts: [String] = []
        let instruction = fix.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instruction.isEmpty { parts.append("The script was written for this task: \(instruction)") }
        parts.append("The script:\n```js\n\(fix.script)\n```")
        let errors = fix.sentErrors
        if !errors.isEmpty {
            let described = errors.map { error -> String in
                let said = fix.includesErrorMessages ? error.shown : "An error at \(error.location?.description ?? "")"
                guard let line = error.location?.line, let text = quotedLine(line, of: fix.script) else { return said }
                return "\(said)\nLine \(line) of the script is: \(text)"
            }
            parts.append("Running it failed:\n" + described.joined(separator: "\n"))
        }
        let complaint = fix.complaint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !complaint.isEmpty { parts.append("What is wrong, in the user's words:\n\(complaint)") }
        if !fix.examples.isEmpty {
            let shown = fix.examples.map { example in
                if let expected = example.wanted {
                    return "This line:\n\(example.text)\nmust become exactly:\n\(expected)"
                }
                return "A line the script must handle:\n\(example.text)"
            }
            parts.append("Lines of the text marked as examples:\n" + shown.joined(separator: "\n\n"))
        }
        if let lines = fix.lines {
            let result: String = switch lines.observed {
            case .output(let text): "What the script made of those lines:\n\(text.isEmpty ? "(an empty text)" : text)"
            case .errors(let errors): "On those lines the script failed:\n" + errors.joined(separator: "\n")
            }
            parts.append("Some lines of the text:\n\(lines.input)\n\n\(result)")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Line `number` (from 1) of the script, trimmed and in backticks, or
    /// nil past its end or for a blank line.
    static func quotedLine(_ number: Int, of script: String) -> String? {
        // Lines as JavaScriptCore counts them, as `ScriptErrorLocation.offset`
        // does: LF, CR, CRLF, U+2028 and U+2029 each end one.
        let lines = script.split(omittingEmptySubsequences: false, whereSeparator: {
            $0 == "\n" || $0 == "\r\n" || $0 == "\r" || $0 == "\u{2028}" || $0 == "\u{2029}"
        })
        guard number >= 1, number <= lines.count else { return nil }
        let line = lines[number - 1].trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : "`\(line)`"
    }
}

/// The workbench's side of Fix: whether a request can go, and one request.
public enum ScriptFix {
    /// Why Fix cannot send `request` under `allowance`, in a sentence, or
    /// nil when it can.
    public static func problem(_ request: ScriptFixRequest, allowance: ScriptSampleAllowance = .standard) -> String? {
        if request.script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "There is no script to fix." }
        let complaint = request.complaint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !request.saysWhatFailed, complaint.isEmpty, !request.examples.contains(where: { $0.wanted != nil }) {
            return request.errors.isEmpty
                ? "Say what is wrong, or give a marked line what it should become."
                : "The errors have no place in the script and their messages are left out: say what is wrong."
        }
        if let lines = request.lines, lines.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Add the lines to send, or untick Include input and output."
        }
        if !fits(request, allowance: allowance) {
            return "The request is longer than the model can take. Remove lines, untick Include input and output, or raise the context length in Settings ▸ Model."
        }
        return nil
    }

    /// Whether `request` fits: for a model, its messages and the margin in
    /// what is left of the context after the reply; otherwise the lines in
    /// the sample's characters.
    static func fits(_ request: ScriptFixRequest, allowance: ScriptSampleAllowance) -> Bool {
        switch allowance {
        case .characters(let budget, _):
            return (request.lines?.input.count ?? 0) <= budget
        case .tokens(let context, let reply):
            let used = ModelSampleBudget.tokens(in: ScriptFixPrompt.instructions)
                + ModelSampleBudget.tokens(in: ScriptFixPrompt.request(for: request))
            return used <= context - reply - ModelSampleBudget.margin
        }
    }

    /// Asks `generator` to fix the script, with exactly what the request
    /// holds, unless `problem` refuses it. A cancelled task answers
    /// `.cancelled`, and a blank reply is `.noScript`.
    public static func run(_ generator: any ScriptGenerator, _ request: ScriptFixRequest,
                           allowance: ScriptSampleAllowance = .standard) async -> Result<String, ScriptGenerationFailure> {
        if let problem = problem(request, allowance: allowance) { return .failure(.failed(problem)) }
        guard !Task.isCancelled else { return .failure(.cancelled) }
        let result = await generator.fix(request)
        guard !Task.isCancelled else { return .failure(.cancelled) }
        return result.flatMap { script in
            script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .failure(.noScript) : .success(script)
        }
    }

    /// The errors of a run, from the notes the workbench shows.
    public static func errors(of result: ScriptWorkbenchResult?) -> [ScriptFixError] {
        (result?.notes ?? []).filter { $0.kind == .error }.map(ScriptFixError.init(note:))
    }

    /// The hint under "What's wrong?" (ADR 0016): one problem at a time;
    /// and, with no instruction, what the script is for.
    public static func hint(hasInstruction: Bool) -> String {
        hasInstruction
            ? "One problem at a time is fixed best."
            : "Say what the script should do as well as what it does wrong: the model knows nothing else of what it is for. One problem at a time is fixed best."
    }
}
#endif
