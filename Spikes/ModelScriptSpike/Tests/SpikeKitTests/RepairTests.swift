import Foundation
import Testing
@testable import SpikeKit

@Suite struct RepairTests {
    let script = "function main(state) {\n  state.text = \"\\n\".join([]);\n}"

    @Test func readsWhereAnErrorWasRaised() {
        #expect(ScriptErrorPlace.line(in: "TypeError: no" + ScriptErrorPlace.suffix(line: 12, column: 5)) == 12)
        #expect(ScriptErrorPlace.line(in: "TypeError: no") == nil)
        #expect(ScriptErrorPlace.line(in: "(line 3, column 1) is not at the end, really") == nil)
    }

    @Test func quotesTheLineAnErrorNames() {
        let prompt = RepairPrompts.request(instruction: "Join them.", script: script,
                                           errors: ["TypeError: not a function (line 2, column 22)"], complaint: nil)
        #expect(prompt.hasPrefix("The script was written for this task: Join them.\n\nThe script:\n```js\n"))
        #expect(prompt.contains("Running it failed:\nTypeError: not a function (line 2, column 22)\nLine 2 of the script is: `state.text = \"\\n\".join([]);`"))
        #expect(!prompt.contains("in the user's words"))
        #expect(!prompt.contains("Some lines of the text"))
    }

    @Test func leavesAnErrorWithoutAPlaceOrPastTheEndAsItIs() {
        let prompt = RepairPrompts.request(instruction: nil, script: script,
                                           errors: ["posted", "Oops (line 40, column 1)"], complaint: nil)
        #expect(prompt.hasPrefix("The script:"))
        #expect(prompt.hasSuffix("Running it failed:\nposted\nOops (line 40, column 1)"))
    }

    @Test func sendsTheUsersWordsAndTheLinesWithWhatTheyBecame() {
        let prompt = RepairPrompts.request(instruction: "", script: script, errors: [], complaint: "All on one line.",
                                           sample: "a\nb", observed: .output("a,b"))
        #expect(!prompt.contains("Running it failed"))
        #expect(prompt.hasSuffix("What is wrong, in the user's words:\nAll on one line.\n\nSome lines of the text:\na\nb\n\nWhat the script made of those lines:\na,b"))
        let failed = RepairPrompts.request(instruction: nil, script: script, errors: [], complaint: nil, sample: "a", observed: .errors(["E"]))
        #expect(failed.hasSuffix("Some lines of the text:\na\n\nOn those lines the script failed:\nE"))
        #expect(RepairPrompts.request(instruction: nil, script: script, errors: [], complaint: nil, sample: "a", observed: .output(""))
            .hasSuffix("What the script made of those lines:\n(an empty text)"))
    }

    @Test func sendsNoLinesWithoutWhatTheyBecame() {
        let prompt = RepairPrompts.request(instruction: nil, script: script, errors: [], complaint: "x", sample: "a", observed: nil)
        #expect(!prompt.contains("Some lines of the text"))
    }

    @Test func aCasesSampleIsTheLinesTheUserKept() {
        let kept = RepairCase(id: "t", fixture: .stringTable, kind: .logic, script: "", complaint: "x", sampleLines: [1, 10, 99])
        #expect(kept.sample == "ERR_NONE = 0,\n// reserved: 8")
        let short = RepairCase(id: "t", fixture: .stringTable, kind: .error, script: "")
        #expect(short.sample == Fixture.stringTable.shortSample)
    }

    @Test func everyCaseIsWellFormed() {
        #expect(Set(RepairCase.all.map(\.id)).count == RepairCase.all.count)
        for repair in RepairCase.all {
            #expect(ScriptReply.extract(repair.script) != nil, "\(repair.id)")
            #expect((repair.kind == .logic) == (repair.complaint != nil), "\(repair.id)")
            #expect(!repair.sample.isEmpty, "\(repair.id)")
        }
    }

    @Test func onlyNoTaskLeavesTheTaskOut() {
        #expect(RepairVariation.all.map(\.id) == ["bare", "with-io", "no-task"])
        #expect(RepairVariation.all.filter { !$0.includesTask }.map(\.id) == ["no-task"])
        #expect(RepairVariation.all.filter(\.showsInputAndOutput).map(\.id) == ["with-io"])
    }

    @Test func aRunnerThatFailsIsTriedAgainBeforeItIsGivenUpOn() {
        var calls = 0
        let recovered = RepairPreparation.run {
            calls += 1
            return calls < 3 ? .runnerFailed("trap") : .finished(output: "x", errors: [])
        }
        #expect(recovered == .finished(output: "x", errors: []))
        #expect(calls == 3)
        calls = 0
        #expect(RepairPreparation.run { calls += 1; return .runnerFailed("trap") } == .runnerFailed("trap"))
        #expect(calls == Judge.runnerAttempts)
        calls = 0
        #expect(RepairPreparation.run { calls += 1; return .timedOut } == .timedOut)
        #expect(calls == 1)
    }

    @Test func runsTheReportDoesNotScoreAreNamed() {
        let none = RepairRunnerErrors(cells: [])
        #expect(none.line == "Runner errors: 0.")
        #expect(none.section.isEmpty)
        let some = RepairRunnerErrors(cells: [.init(cell: "urls-syntax, bare", runs: 10, why: "the runner failed while the request was built: trap"),
                                              .init(cell: "urls-unjoined, with-io", runs: 1, why: "exited\nwith 3")])
        #expect(some.total == 11)
        #expect(some.line.hasPrefix("Runner errors: 11 runs are not in the figures below"))
        #expect(some.section == "\n## Runner errors\n\n| Cell | Runs not scored | Why |\n|---|---|---|\n"
            + "| urls-syntax, bare | 10 | the runner failed while the request was built: trap |\n"
            + "| urls-unjoined, with-io | 1 | exited⏎with 3 |\n")
    }

    @Test func casesNeedTheRepairMode() {
        #expect(SpikeArguments.problem(in: ["--cases", "urls-syntax"]) == "--cases is for --repair, which was not given")
        #expect(SpikeArguments.problem(in: ["--repair", "--cases", "urls-syntax", "--variations", "with-io"]) == nil)
    }
}
