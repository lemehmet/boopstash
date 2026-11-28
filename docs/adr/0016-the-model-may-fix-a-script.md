# ADR 0016 — The model the user runs may fix a script

- **Status:** Accepted (2026-11-28)
- **Deciders:** boopstash maintainers
- **Amends:** ADR 0014 (a model the user runs), within ADR 0001 (privacy
  baseline) and ADR 0013 (model-written scripts)
- **Evidence:** `Spikes/ModelScriptSpike/RESULTS-repair.md`

## Context

The workbench has no debugger, and will not get one: a breakpoint and
scope view is far more code than the workbench is worth. What a user can
do instead is run a script, read its error (since #309 with its line and
column, and a double-click that goes there) and print values. When the
user has configured a model endpoint (ADR 0014), the model could do more:
read the script, its error or the user's account of what is wrong, and
propose a fixed script.

Two things stood in the way. ADR 0014 lists what a request may carry, and
the list is closed: the instruction, the sample, the marked examples. A
fix needs the script, its errors, the user's words and, at times, some
input lines with what the script made of them. And the evidence was
against it: the generation spike's one retry, which fed back the error or
the first wrong line, fixed none of 191 failures on the on-device model
and none of 7 on Qwen3.6-35B, and the model often sent the same script
back.

The repair spike asked the question directly: nine broken scripts, five
that raise an error and four that write the wrong text, ten runs each, on
the three endpoint models of ADR 0014. Each was sent with the task the
script was written for, with the task and some input lines with the
script's output on them, and without the task, as for a script written by
hand.

| Model | Errors fixed, with task / with task and input / no task | Wrong output fixed, the same three | Same script sent back |
|---|---|---|---|
| Laguna S 2.1 | 50/50 / 48/50 / 40/50 | 39/40 / 37/40 / 40/40 | 0/270 |
| Qwen3.6-35B, reasoning off | 50/50 / 50/50 / 40/50 | 35/40 / 39/40 / 31/40 | 0/270 |
| Qwen 3.8 Flash Next, reasoning off | 50/50 / 50/50 / 41/50 | 32/40 / 31/40 / 25/40 | 0/270 |

An error with its place, and that line of the script quoted, is fixed
nearly always, with or without the task, when the fix is local to the
line. The one error that was not is a syntax error whose misplaced
parenthesis hides what the script was for: 1 of 30 without the task. With
the task, a wrong output is fixed when the user's words name one problem
(178 of 180 runs on the three such cases); the case whose words name two
problems is where 23 of the 24 wrong outputs are, nearly all with the
first problem fixed and the second left. Without the task, the user's
words carry the whole intent, and the two Qwen models fixed one case
(lines with stray text to be kept, lines without a number dropped) in 1
of 20 runs: the fixed scripts kept the lines without a number. Input and
output helped one model and not the other two. Why the generation retry failed
where this succeeds was not measured. One difference stands out: the
retry asked a model to correct a script it had just written from a wrong
idea of the task, in the same conversation, where the repair names one
fault in a script that is otherwise right, to a model that has not seen
it before.

## Decision

The workbench gets **Fix**, beside Generate, under every rule ADR 0014
sets for Generate: macOS only; only when an endpoint is configured, and
otherwise not in the interface; the request made only by the sandboxed
model helper, only when the user presses Fix, only to the destination the
workbench shows; the warning mark and its wording. The on-device model
gets no Fix: it is held to ADR 0013's bar, which it has not met.

- **What a Fix request carries.** ADR 0014's list, for this request:
  - the script as the workbench's editor holds it when Fix is pressed;
  - the errors the workbench shows for the last run, each with its line
    and column and that line of the script quoted when it has a place. An
    error without one (a posted error, a thrown string) is sent as its
    text alone; the spike measured only errors with a place. Only when
    they are the current script's: once the script is edited they are not
    sent, and the workbench says to run it again to include them;
  - what the user typed in "What's wrong?", and the instruction, if the
    workbench has one;
  - the lines the user marked as examples, with what each should become,
    as Generate sends them;
  - **only when the user ticks "Include input and output"**, which is off
    for each new request: lines of the text, and what the script made of
    them.

  and what is not the user's text, as ADR 0014 lists it: BoopStash's own
  fixed prompt for a fix (how a script is written and the request to fix
  it), the model's name, the generation settings, the user's extra
  request fields and their key. Nothing else: no other part of the note
  is read for the request, not the run's whole output, not the diff, no
  other note, no title.

- **An error's text can quote the note, so it is shown as it is sent.**
  The run that raised the errors ran on the whole note, or the selection,
  and an error message is whatever the script or the engine made it:
  `state.postError("no number in " + line)`, a thrown line, a parse error
  that quotes the token it stopped at. So each error is listed in What Is
  Sent word for word, as the sample is, and "Include error messages",
  on for each new request, lets the user leave the messages out: then
  only each error's place and its line of the script are sent, which are
  the script's text, not the note's. Nothing is drawn from the note
  through an error that the user has not been shown.

- **The input lines are the user's to choose, and what is shown is what is
  sent.** They start as the sample Generate shows, and the user may remove
  lines or add others from the note before pressing Fix, within the same
  size allowance as the sample. The output beside them is what the script
  makes of exactly those lines, run in the script service and shown before
  anything is sent; when the lines or the script change, it is run again,
  and Fix waits for it. Neither is read again from the note when Fix is
  pressed, as ADR 0014's amendment (#269) requires of the sample.

- **"What's wrong?" is optional only when the request says what failed,**
  that is, when it carries an error message or an error's place. When it
  carries neither (no error, or only errors without a place whose
  messages the user left out), "What's wrong?" or a marked example with
  what the line should become is required. Without one of these, the
  model has no way to know what wrong means. The field's hint says that
  one problem at a time is fixed best and, when the workbench has no
  instruction, asks for what the script is meant to do as well as what
  it does wrong: without the task, the user's words are all the model
  knows of the intent, which is where the spike's misses were.

- **The reply is untrusted text, as for Generate.** It replaces the script
  in the workbench's editor, as one change the editor's own undo (#308)
  takes back. It runs only when the user runs it, in the script service,
  and reaches the note only through the diff and Keep. There is no
  automatic retry and no "fix and apply". A reply without a script, a
  reply cut off and a failed request are said as Generate says them, and
  leave the script as it was.

- **The request is a new conversation each time,** with one system message
  and one user message: the helper keeps nothing between requests, and no
  earlier request or reply is sent.

What ADR 0014 and ADR 0001 forbid is unchanged. This ADR widens only what
a request may carry, and only for a request the user makes by pressing
Fix.

## Consequences

- The "What Is Sent" part of the workbench names, for Fix, the script,
  the errors, the user's words and, when ticked, the input lines and the
  output, as it names the sample and examples for Generate.
- `SECURITY.md`, the README's privacy section, the privacy policy page,
  the App Store review notes and the project's `CLAUDE.md` change when Fix
  lands, not before: until then ADR 0014's list is true.
- Review of changes: a Fix request that carries more than this ADR lists,
  errors sent for a script they were not raised by, an error message
  sent that What Is Sent did not show or that the user left out, or input
  and output sent without the user's tick, is a defect of the highest severity, as
  ADR 0014 says of Generate.
- The fix prompt cannot say, as Generate's and the spike's do, that there
  is no `require`: a script written by hand may load a bundled library
  with `require('@boop/…')`, and a fix must keep it. The spike did not
  measure such a script.
- The spike's repair mode stays in the tree to be rerun when the prompt
  changes or a model is to be held against these numbers.
