import Foundation
import SpikeKit

/// The repair mode's measurement and report: see `RepairCase`.
enum RepairRun {
    /// What each case's broken script does on the fixture's whole input
    /// must be its kind: an error case raises an error that says where, a
    /// logic case runs and writes the wrong text. Problems, in words.
    static func selfCheck() -> [String] {
        RepairCase.all.compactMap { repair in
            guard ScriptReply.extract(repair.script) != nil else { return "\(repair.id): the broken script defines no main" }
            let outcome = Judge.judge(repair.script, input: repair.fixture.input, expected: repair.fixture.expected) { source, text in
                ScriptRunner.run(source: source, text: text, locate: true)
            }
            switch (repair.kind, outcome) {
            case (.error, .scriptError(let message)):
                return ScriptErrorPlace.line(in: message) == nil ? "\(repair.id): the error does not say where: \(message)" : nil
            case (.logic, .wrong):
                return repair.complaint?.isEmpty == false ? nil : "\(repair.id): a logic case needs the user's words"
            default:
                return "\(repair.id): the broken script was reported as \(outcome.kind), not as a \(repair.kind.rawValue) case"
            }
        }
    }

    struct Result {
        var outcome: Outcome
        var seconds: Double
        /// The reply's script is the broken one, unchanged.
        var unchanged: Bool
    }

    static func observed(_ run: ScriptRun) -> RepairObserved? {
        switch run {
        case .finished(let output?, _): .output(output)
        case .finished(nil, let errors): .errors(errors)
        case .timedOut: .timedOut
        case .runnerFailed: nil
        }
    }

    /// The request for a case in a variation, built as the workbench would
    /// build it: the errors are those of a run on the whole text. On
    /// failure, why the cell could not be prepared.
    static func prompt(_ repair: RepairCase, _ variation: RepairVariation) -> Swift.Result<String, PreparationFailure> {
        var errors: [String] = []
        if repair.kind == .error {
            switch RepairPreparation.run({ ScriptRunner.run(source: repair.script, text: repair.fixture.input, locate: true) }) {
            case .finished(nil, let raised): errors = raised
            case .runnerFailed(let why): return .failure(.runner(why))
            case .finished: return .failure(.notBroken("the broken script raised no error on the whole text"))
            case .timedOut: return .failure(.notBroken("the broken script timed out on the whole text"))
            }
        }
        var sample: String?
        var seen: RepairObserved?
        if variation.showsInputAndOutput {
            sample = repair.sample
            let run = RepairPreparation.run({ ScriptRunner.run(source: repair.script, text: repair.sample, locate: true) })
            if case .runnerFailed(let why) = run { return .failure(.runner(why)) }
            seen = observed(run)
        }
        return .success(RepairPrompts.request(instruction: variation.includesTask ? repair.fixture.instruction : nil, script: repair.script, errors: errors,
                                     complaint: repair.complaint, sample: sample, observed: seen))
    }

    enum PreparationFailure: Error {
        /// The runner failed on every attempt: nothing is known of the script.
        case runner(String)
        /// The case's script did not fail as its case says; the self-check
        /// should have caught it.
        case notBroken(String)

        var words: String {
            switch self {
            case .runner(let why): "the runner failed while the request was built: \(why)"
            case .notBroken(let why): why
            }
        }
    }

    static func measure(cases: [RepairCase], variations: [RepairVariation], runs: Int, endpoint: Endpoint?,
                        settings: String, dump: URL?) async -> (report: String, runnerErrors: Int) {
        var results: [String: [Result]] = [:]
        var skipped: [String: String] = [:]
        var runnerErrors = 0
        let started = Date()
        for repair in cases {
            for variation in variations {
                let key = "\(repair.id)|\(variation.id)"
                let prompt: String
                switch self.prompt(repair, variation) {
                case .success(let built): prompt = built
                case .failure(let failure):
                    FileHandle.standardError.write(Data("\(key): skipped, \(failure.words)\n".utf8))
                    skipped[key] = failure.words
                    runnerErrors += runs
                    continue
                }
                for index in 1...runs {
                    let start = ContinuousClock.now
                    var reply = ""
                    var outcome: Outcome
                    do {
                        // A new conversation per run, as each Fix would be.
                        if let endpoint {
                            reply = try await EndpointChat(endpoint: endpoint, instructions: RepairPrompts.instructions).ask(prompt)
                        } else {
                            reply = try await ModelChat(instructions: RepairPrompts.instructions).ask(prompt)
                        }
                        outcome = .pass
                    } catch {
                        outcome = .modelError(endpoint != nil ? EndpointChat.name(of: error) : ModelChat.name(of: error))
                    }
                    let elapsed = ContinuousClock.now - start
                    let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                    if case .pass = outcome {
                        outcome = Judge.judge(reply, input: repair.fixture.input, expected: repair.fixture.expected) { source, text in
                            ScriptRunner.run(source: source, text: text)
                        }
                    }
                    if case .runnerError = outcome { runnerErrors += 1 }
                    let unchanged = ScriptReply.sameScript(reply, repair.script)
                    results[key, default: []].append(Result(outcome: outcome, seconds: seconds, unchanged: unchanged))
                    if let dump {
                        let log = "## prompt\n\(prompt)\n\n## reply (\(String(format: "%.1f", seconds)) s)\n\(reply)\n\n## outcome\n\(outcome.kind) \(outcome.detail)\n"
                        try? log.write(to: dump.appendingPathComponent("repair-\(repair.id)-\(variation.id)-\(index).md"),
                                       atomically: true, encoding: .utf8)
                    }
                    FileHandle.standardError.write(Data("\(key) run \(index): \(outcome.kind)\(unchanged ? " (unchanged)" : "") (\(String(format: "%.1f", seconds)) s)\n".utf8))
                }
            }
        }
        return (report(cases: cases, variations: variations, runs: runs, endpoint: endpoint, settings: settings,
                       results: results, skipped: skipped, minutes: Date().timeIntervalSince(started) / 60), runnerErrors)
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
    }

    static func tally(_ outcomes: [Outcome]) -> String {
        let kinds = Dictionary(grouping: outcomes.filter { !$0.passed }, by: \.kind).map { "\($0.value.count) \($0.key)" }.sorted()
        return kinds.isEmpty ? "none" : kinds.joined(separator: ", ")
    }

    static func report(cases: [RepairCase], variations: [RepairVariation], runs: Int, endpoint: Endpoint?, settings: String,
                       results: [String: [Result]], skipped: [String: String] = [:], minutes: Double) -> String {
        func scored(_ key: String) -> [Result] {
            (results[key] ?? []).filter { if case .runnerError = $0.outcome { false } else { true } }
        }
        var unscored: [RepairRunnerErrors.Cell] = []
        for repair in cases {
            for variation in variations {
                let key = "\(repair.id)|\(variation.id)"
                if let why = skipped[key] {
                    unscored.append(.init(cell: "\(repair.id), \(variation.id)", runs: runs, why: why))
                    continue
                }
                let failed = (results[key] ?? []).compactMap { result -> String? in
                    if case .runnerError(let why) = result.outcome { why } else { nil }
                }
                if let first = failed.first {
                    unscored.append(.init(cell: "\(repair.id), \(variation.id)", runs: failed.count, why: first))
                }
            }
        }
        let runnerErrors = RepairRunnerErrors(cells: unscored)
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        var report = """
        # Fixing a broken script: spike results

        - \(endpoint.map { "Model `\($0.model)` behind an OpenAI-compatible endpoint (a self-hosted server; its address is not recorded), measured from macOS \(system)" } ?? "macOS \(system), on-device model `SystemLanguageModel.default`")
        - \(runs) runs per case and variation, a new conversation each run, one request and no retry, \(settings)
        - `bare`: the task, the script and its error (with where it was raised and that line quoted) or the user's words. `with-io`: the same, plus some lines of the text and what the broken script made of them. `no-task`: `bare` without the task
        - A run passes when the fixed script's output on the fixture's whole input equals the expected text (trailing spaces aside)
        - "Unchanged" counts replies whose script is the broken one again
        - \(runnerErrors.line)
        - Total time: \(String(format: "%.1f", minutes)) minutes

        | Case | Kind | Variation | Fixed | Unchanged | Median s | Failures |
        |---|---|---|---|---|---|---|

        """
        for repair in cases {
            for variation in variations {
                let done = scored("\(repair.id)|\(variation.id)")
                if skipped["\(repair.id)|\(variation.id)"] != nil {
                    report += "| \(repair.id) | \(repair.kind.rawValue) | \(variation.id) | not run | | | see Runner errors |\n"
                    continue
                }
                report += "| \(repair.id) | \(repair.kind.rawValue) | \(variation.id) | \(done.filter(\.outcome.passed).count)/\(done.count) | \(done.filter(\.unchanged).count) | \(String(format: "%.1f", median(done.map(\.seconds)))) | \(tally(done.map(\.outcome))) |\n"
            }
        }
        report += "\n## By kind\n\n| Kind | Variation | Fixed | Unchanged |\n|---|---|---|---|\n"
        for kind in [RepairCase.Kind.error, .logic] {
            for variation in variations {
                let done = cases.filter { $0.kind == kind }.flatMap { scored("\($0.id)|\(variation.id)") }
                guard !done.isEmpty else { continue }
                report += "| \(kind.rawValue) | \(variation.id) | \(done.filter(\.outcome.passed).count)/\(done.count) | \(done.filter(\.unchanged).count) |\n"
            }
        }
        report += "\n## How failures look\n"
        for repair in cases {
            let failures = variations.flatMap { scored("\(repair.id)|\($0.id)") }.map(\.outcome).filter { !$0.passed }
            guard !failures.isEmpty else { continue }
            report += "\n### \(repair.id)\n\n"
            for (kind, group) in Dictionary(grouping: failures, by: \.kind).sorted(by: { $0.key < $1.key }) {
                var seen: [String] = []
                for detail in group.map(\.detail) where !seen.contains(detail) && seen.count < 3 { seen.append(detail) }
                report += "- **\(kind)** (\(group.count)):\n" + seen.map { "  - \($0)\n" }.joined()
            }
        }
        return report + runnerErrors.section
    }
}
