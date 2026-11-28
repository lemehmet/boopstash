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
that raise an error and four that write the wrong text, ten runs each,
with and without input and output, on the three endpoint models of ADR
0014.

| Model | Errors fixed | Wrong output fixed, without / with input and output | Same script sent back |
|---|---|---|---|
| Laguna S 2.1 | 98/100 | 39/40 / 37/40 | 0/180 |
| Qwen3.6-35B, reasoning off | 100/100 | 35/40 / 39/40 | 0/180 |
| Qwen 3.8 Flash Next, reasoning off | 100/100 | 32/40 / 31/40 | 0/180 |

An error with its place, and that line of the script quoted, is fixed
nearly always. A wrong output is fixed when the user's words name one
problem (178 of 180 runs on the three such cases); the one case whose
words name two problems is where 23 of the 24 wrong outputs are, nearly
all with the first problem fixed and the second left. Input and output
helped one model and not the other two. Why the generation retry failed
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
    and column, and that line of the script quoted. Only when they are
    the current script's: once the script is edited they are not sent, and
    the workbench says to run it again to include them;
  - what the user typed in "What's wrong?", and the instruction, if the
    workbench has one;
  - **only when the user ticks "Include input and output"**, which is off
    for each new request: lines of the text, and what the script made of
    them.

  and what is not the user's text, as ADR 0014 lists it: BoopStash's own
  fixed prompt for a fix (how a script is written and the request to fix
  it), the model's name, the generation settings, the user's extra
  request fields and their key. Nothing else: not the rest of the note,
  not the run's whole output, not the diff, no other note, no title.

- **The input lines are the user's to choose, and what is shown is what is
  sent.** They start as the sample Generate shows, and the user may remove
  lines or add others from the note before pressing Fix, within the same
  size allowance as the sample. The output beside them is what the script
  makes of exactly those lines, run in the script service and shown before
  anything is sent; when the lines or the script change, it is run again,
  and Fix waits for it. Neither is read again from the note when Fix is
  pressed, as ADR 0014's amendment (#269) requires of the sample.

- **"What's wrong?" is optional when there is an error and required when
  there is none.** Without an error and without the user's words, the
  model has no way to know what wrong means. The field's hint says that
  one problem at a time is fixed best, which is what the evidence shows.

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
  errors sent for a script they were not raised by, or input and output
  sent without the user's tick, is a defect of the highest severity, as
  ADR 0014 says of Generate.
- The spike's repair mode stays in the tree to be rerun when the prompt
  changes or a model is to be held against these numbers.
