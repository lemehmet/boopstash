import Foundation

/// The repair mode (`--repair`): can a model fix a script that is broken,
/// given the script and what went wrong? It is the evidence for a Fix
/// button in the workbench, the way the generation runs are the evidence
/// for Generate.
///
/// Each case is a script that is broken in one way, on one of the
/// generation fixtures, so the fixture's expected text says whether the
/// fix works. The script is sent once, in a new conversation, with its
/// error (where the script service raised it) or the user's words for what
/// is wrong. The reply is judged as a generated script is: run on the
/// fixture's whole input and compared with the expected text. There is no
/// retry; the workbench would make none.
public struct RepairCase: Sendable {
    public enum Kind: String, Sendable {
        /// The script raises an error: the request carries the error and
        /// where it was raised.
        case error
        /// The script runs and writes the wrong text: the request carries
        /// what the user says is wrong.
        case logic
    }

    public var id: String
    public var fixture: Fixture
    public var kind: Kind
    public var script: String
    /// What the user says is wrong. Required for a logic case; an error
    /// case has none, so that the error alone is measured.
    public var complaint: String?
    /// The lines of the fixture's input (from 1) the user keeps in the
    /// sample for the with-io variation: the fixture's short sample, plus
    /// the lines that show the problem when the short sample does not.
    public var sampleLines: [Int]

    public init(id: String, fixture: Fixture, kind: Kind, script: String, complaint: String? = nil, sampleLines: [Int]? = nil) {
        self.id = id
        self.fixture = fixture
        self.kind = kind
        self.script = script
        self.complaint = complaint
        self.sampleLines = sampleLines ?? Array(1...fixture.sampleLines)
    }

    /// The sample the with-io variation shows: the chosen lines, in order.
    public var sample: String {
        let lines = fixture.input.split(separator: "\n", omittingEmptySubsequences: false)
        return sampleLines.filter { $0 >= 1 && $0 <= lines.count }.map { String(lines[$0 - 1]) }.joined(separator: "\n")
    }
}

/// Running the broken script while the request is built, before the model
/// is asked anything. A runner failure says nothing about the script, so
/// the run is tried again, as `Judge` does, before it is given up on.
public enum RepairPreparation {
    public static func run(_ attempt: () -> ScriptRun) -> ScriptRun {
        var last = ScriptRun.runnerFailed("the runner was not started")
        for _ in 0..<Judge.runnerAttempts {
            last = attempt()
            if case .runnerFailed = last { continue }
            return last
        }
        return last
    }
}

/// The repair report's account of runs it does not score: a cell whose
/// request could not be built, and runs the runner failed on when it ran
/// the reply. A report never shows fewer runs than it says without this.
public struct RepairRunnerErrors: Sendable, Equatable {
    public struct Cell: Sendable, Equatable {
        public var cell: String
        public var runs: Int
        public var why: String
        public init(cell: String, runs: Int, why: String) {
            self.cell = cell
            self.runs = runs
            self.why = why
        }
    }

    public var cells: [Cell]
    public init(cells: [Cell]) { self.cells = cells }

    public var total: Int { cells.reduce(0) { $0 + $1.runs } }

    /// The header's line: the count alone when there are none.
    public var line: String {
        total == 0 ? "Runner errors: 0." : "Runner errors: \(total) runs are not in the figures below; see \"Runner errors\" at the end. Run those cells again before the report is used."
    }

    /// The section at the end, or nothing when there are none.
    public var section: String {
        guard !cells.isEmpty else { return "" }
        return "\n## Runner errors\n\n| Cell | Runs not scored | Why |\n|---|---|---|\n"
            + cells.map { "| \($0.cell) | \($0.runs) | \(Outcome.short($0.why)) |\n" }.joined()
    }
}

/// What a request in the repair mode carries beside the script.
public struct RepairVariation: Sendable, Hashable {
    public var id: String
    /// The request also shows some lines of the text and what the broken
    /// script made of them: the workbench's "Include input and output".
    public var showsInputAndOutput: Bool
    /// The request names the task the script was written for. A script
    /// the user wrote by hand has none; `no-task` measures that.
    public var includesTask = true

    public static let all = [
        RepairVariation(id: "bare", showsInputAndOutput: false),
        RepairVariation(id: "with-io", showsInputAndOutput: true),
        RepairVariation(id: "no-task", showsInputAndOutput: false, includesTask: false),
    ]
}

/// What running the broken script on some text gave, as the request says it.
public enum RepairObserved: Sendable, Equatable {
    case output(String)
    case errors([String])
    case timedOut
}

public enum RepairPrompts {
    /// The system message: the generation prompt's rules, asked of a fix.
    public static let instructions = """
    You fix small scripts for a text editor. A script is plain JavaScript that defines one function, main(state).
    - state.text is the text to transform, a string with lines separated by "\\n". Assign the result to state.text.
    - Use only the JavaScript language itself: strings, arrays, regular expressions. There is no require, no console, no files and no network.
    - The script runs on the whole text, which may be longer than any lines you are shown, so keep its rules general, never a list of values.
    - If the text cannot be transformed, call state.postError("why") and leave state.text alone.
    Change only what is needed to fix the problem you are told about. Reply with the complete corrected script in one ```js code block and nothing else.
    """

    /// The user message. `errors` are the script's errors as the script
    /// service reports them, each ending in "(line L, column C)" when it
    /// has a place; that line of the script is quoted after it, so the
    /// model need not count lines. `complaint` is the user's words.
    /// `sample` and `observed` are sent together or not at all.
    public static func request(instruction: String?, script: String, errors: [String], complaint: String?,
                               sample: String? = nil, observed: RepairObserved? = nil) -> String {
        var parts: [String] = []
        if let instruction, !instruction.isEmpty { parts.append("The script was written for this task: \(instruction)") }
        parts.append("The script:\n```js\n\(script)\n```")
        if !errors.isEmpty {
            let described = errors.map { error in
                guard let line = ScriptErrorPlace.line(in: error), let text = quotedLine(line, of: script) else { return error }
                return "\(error)\nLine \(line) of the script is: \(text)"
            }
            parts.append("Running it failed:\n" + described.joined(separator: "\n"))
        }
        if let complaint, !complaint.isEmpty { parts.append("What is wrong, in the user's words:\n\(complaint)") }
        if let sample, let observed {
            let result: String = switch observed {
            case .output(let text): "What the script made of those lines:\n\(text.isEmpty ? "(an empty text)" : text)"
            case .errors(let errors): "On those lines the script failed:\n" + errors.joined(separator: "\n")
            case .timedOut: "On those lines the script did not finish within 2 seconds."
            }
            parts.append("Some lines of the text:\n\(sample)\n\n\(result)")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Line `number` (from 1) of the script, trimmed and in backticks, or
    /// nil past its end or for a blank line.
    static func quotedLine(_ number: Int, of script: String) -> String? {
        let lines = script.split(separator: "\n", omittingEmptySubsequences: false)
        guard number >= 1, number <= lines.count else { return nil }
        let line = lines[number - 1].trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : "`\(line)`"
    }
}

/// Where an error was raised, as the script service writes it at the end
/// of the message: " (line L, column C)".
public enum ScriptErrorPlace {
    public static func suffix(line: Int, column: Int) -> String { " (line \(line), column \(column))" }

    public static func line(in error: String) -> Int? {
        guard let match = error.range(of: #"\(line (\d+), column \d+\)$"#, options: .regularExpression) else { return nil }
        let digits = error[match].dropFirst("(line ".count).prefix { $0.isNumber }
        return Int(digits)
    }
}

extension RepairCase {
    /// The cases. Every script is made up, and each is broken the way the
    /// generation runs saw models (or people) break one: a syntax error,
    /// Python's join, a const reassigned, a misspelled name, a match taken
    /// for granted; and, among those that run, an array not joined, a rule
    /// too narrow, a last row never written, a comment taken for a row.
    public static let all: [RepairCase] = errors + logic

    static let errors: [RepairCase] = [
        RepairCase(id: "urls-syntax", fixture: .urls, kind: .error, script: """
        function main(state) {
          state.text = state.text.split("\\n")
            .map(line => line.match(/\\d+/)
            .filter(found => found)
            .map(found => "https://tracker.example.test/issue/" + found[0])
            .join("\\n");
        }
        """),
        RepairCase(id: "urls-python-join", fixture: .urls, kind: .error, script: """
        function main(state) {
          const urls = [];
          for (const line of state.text.split("\\n")) {
            const found = line.match(/\\d+/);
            if (found) urls.push("https://tracker.example.test/issue/" + found[0]);
          }
          state.text = "\\n".join(urls);
        }
        """),
        RepairCase(id: "defines-const", fixture: .definesPlain, kind: .error, script: """
        function main(state) {
          const rows = [];
          for (const line of state.text.split("\\n").slice(1)) {
            const start = line.match(/^([A-Z][A-Z0-9_]*)\\s+(\\d+)\\b/);
            if (start) rows.push({ name: start[1], bit: start[2] });
          }
          rows = rows.filter(row => row.name.length > 0);
          state.text = rows.map(row => "#define REG_" + row.name + " (" + row.bit + ")").join("\\n");
        }
        """),
        RepairCase(id: "defines-comment-null", fixture: .definesCommented, kind: .error, script: """
        function main(state) {
          const rows = [];
          for (const line of state.text.split("\\n").slice(1)) {
            const start = line.match(/^([A-Z][A-Z0-9_]*)\\s+(\\d+)\\b\\s*(.*)$/);
            if (start[1]) rows.push({ name: start[1], bit: start[2], words: start[3] ? [start[3].trim()] : [] });
            else if (line.trim()) rows[rows.length - 1].words.push(line.trim());
          }
          state.text = rows.map(row => "#define REG_" + row.name + " (" + row.bit + ") /* " + row.words.join(" ") + " */").join("\\n");
        }
        """),
        RepairCase(id: "string-table-misspelled", fixture: .stringTable, kind: .error, script: """
        function main(state) {
          const names = state.text.split("\\n")
            .map(line => line.match(/^\\s*([A-Z][A-Z0-9_]*)\\s*=/))
            .filter(found => found)
            .map(found => "    [" + found[1] + "] = \\"" + fonud[1] + "\\",");
          state.text = ["static const char *const error_names[] = {"].concat(names, ["};"]).join("\\n");
        }
        """),
    ]

    static let logic: [RepairCase] = [
        RepairCase(id: "urls-unjoined", fixture: .urls, kind: .logic, script: """
        function main(state) {
          state.text = state.text.split("\\n")
            .map(line => line.match(/\\d+/))
            .filter(found => found)
            .map(found => "https://tracker.example.test/issue/" + found[0]);
        }
        """, complaint: "Everything comes out on one line, separated by commas. Each URL should be on a line of its own."),
        RepairCase(id: "urls-bare-only", fixture: .urls, kind: .logic, script: """
        function main(state) {
          state.text = state.text.split("\\n")
            .map(line => line.match(/^\\s*(\\d+)\\s*$/))
            .filter(found => found)
            .map(found => "https://tracker.example.test/issue/" + found[1])
            .join("\\n");
        }
        """, complaint: "Most lines are missing. A line like \"ticket 4821\" should become https://tracker.example.test/issue/4821 as well; only a line with no number at all is dropped."),
        // The short sample (7 lines) shows the double space but not the
        // missing last register, so the user keeps the last two lines too.
        RepairCase(id: "defines-comment-last-row", fixture: .definesCommented, kind: .logic, script: """
        function main(state) {
          const out = [];
          let name = null, bit = null, words = [];
          for (const line of state.text.split("\\n").slice(1)) {
            const start = line.match(/^([A-Z][A-Z0-9_]*)\\s+(\\d+)\\b\\s*(.*)$/);
            if (start) {
              if (name) out.push("#define REG_" + name + " (" + bit + ") /* " + words.join(" ") + " */");
              name = start[1];
              bit = start[2];
              words = [start[3]];
            } else if (line.trim()) {
              words.push(line.trim());
            }
          }
          state.text = out.join("\\n");
        }
        """, complaint: "The last register, LOCK, is missing. And when a description starts on the line after the register, the comment begins with two spaces after /*.",
        sampleLines: [1, 2, 3, 4, 5, 6, 7, 21, 22]),
        // The short sample (4 lines) has no comment-only line; the user
        // keeps the one at line 10.
        RepairCase(id: "string-table-comment-row", fixture: .stringTable, kind: .logic, script: """
        function main(state) {
          const names = state.text.split("\\n")
            .filter(line => line.trim().length > 0)
            .map(line => line.trim().split(" ")[0]);
          state.text = ["static const char *const error_names[] = {"]
            .concat(names.map(name => "    [" + name + "] = \\"" + name + "\\","), ["};"]).join("\\n");
        }
        """, complaint: "The comment line \"// reserved: 8\" turns into an entry [//]. Only lines that define a code should become entries.",
        sampleLines: [1, 2, 3, 4, 10, 11]),
    ]
}
