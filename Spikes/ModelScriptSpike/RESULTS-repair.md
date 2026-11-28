# Fixing a broken script: a self-hosted model behind an endpoint

The repair mode (`--repair`, see the README): nine made-up broken scripts
on the generation fixtures, each sent once in a new conversation with its
error or the user's words for what is wrong, and judged by running the
reply on the fixture's whole input. Measured on 2026-11-28 from macOS
26.7.4 against the same self-hosted server and models as
`RESULTS-endpoint.md`; the server's address is not recorded. Ten runs per
case and variation, temperature 0.2, top-p 1.0, replies capped at 2,048
tokens, 300 s per request.

| Model | Errors, `bare` | Errors, `with-io` | Wrong output, `bare` | Wrong output, `with-io` | Unchanged | Median s |
|---|---|---|---|---|---|---|
| Laguna S 2.1 | 50/50 | 48/50 | 39/40 | 37/40 | 0/180 | 3.4–49.6 per cell |
| Qwen3.6-35B, reasoning off | 50/50 | 50/50 | 35/40 | 39/40 | 0/180 | 1.6–7.8 per cell |
| Qwen 3.8 Flash Next, reasoning off | 50/50 | 50/50 | 32/40 | 31/40 | 0/180 | 1.4–4.4 per cell |

For comparison, the generation runs' one retry, which fed back the
script's error or the first wrong line, fixed none of 191 failures on the
on-device model and none of 7 on Qwen3.6-35B, and in at least 111 of the
191 the model sent the same script back (`RESULTS.md`,
`RESULTS-endpoint.md`).

## What the numbers say

- **A script error with its place is fixed almost every time.** 298 of
  300 across the three models. The two misses are Laguna's, on the syntax
  error with input and output shown: it closed the parenthesis after the
  whole chain instead of after the match, so `.filter` ran on a match and
  failed on the first line with no number.
- **No model sent the broken script back.** Not once in 540 requests.
- **Wrong output is fixed when the problem is one thing.** The three
  single-fault cases (an array not joined, a rule too narrow, a comment
  taken for a row) were fixed in 178 of 180 runs; one miss was a wrong
  output, the other a reply cut off at the token limit.
- **A complaint with two faults gets the first fixed.** The one case whose
  user's words name two problems (the last register missing, and a double
  space when the description starts on the next line) is where 23 of the 24
  wrong outputs are: 25 of its 60 runs fail, 23 of them by fixing the
  missing register and leaving the double space (the other two: a reply cut
  off, a script that does not parse). Flash Next fixed both in 3 of 20,
  Qwen3.6-35B in 15 of 20, Laguna in 17 of 20.
- **Input and output help a little, or not at all.** Qwen3.6-35B went
  from 35 to 39 of 40 on wrong output with them; Flash Next and Laguna
  did not improve. The error cases did not need them. They are the user's
  choice, which the numbers do not argue against.
- **Reply length matters.** Two of Laguna's replies were cut off at
  2,048 tokens before the script was complete.

The cases are few and made up, ten runs each; they show the shape, not a
rate to quote for any script.


## Report: Laguna S 2.1

- Model `laguna` behind an OpenAI-compatible endpoint (a self-hosted server; its address is not recorded), measured from macOS Version 26.7.4 (Build 25G422)
- 10 runs per case and variation, a new conversation each run, one request and no retry, temperature 0.2, top-p 1.0, replies capped at 2048 tokens, each request limited to 300 s in total
- `bare`: the task, the script and its error (with where it was raised and that line quoted) or the user's words. `with-io`: the same, plus some lines of the text and what the broken script made of them
- A run passes when the fixed script's output on the fixture's whole input equals the expected text (trailing spaces aside)
- "Unchanged" counts replies whose script is the broken one again
- Total time: 52.2 minutes

| Case | Kind | Variation | Fixed | Unchanged | Median s | Failures |
|---|---|---|---|---|---|---|
| urls-syntax | error | bare | 10/10 | 0 | 3.8 | none |
| urls-syntax | error | with-io | 8/10 | 0 | 3.4 | 2 script error |
| urls-python-join | error | bare | 10/10 | 0 | 3.7 | none |
| urls-python-join | error | with-io | 10/10 | 0 | 5.0 | none |
| defines-const | error | bare | 10/10 | 0 | 10.8 | none |
| defines-const | error | with-io | 10/10 | 0 | 12.1 | none |
| defines-comment-null | error | bare | 10/10 | 0 | 31.5 | none |
| defines-comment-null | error | with-io | 10/10 | 0 | 49.6 | none |
| string-table-misspelled | error | bare | 10/10 | 0 | 8.2 | none |
| string-table-misspelled | error | with-io | 10/10 | 0 | 5.3 | none |
| urls-unjoined | logic | bare | 10/10 | 0 | 3.4 | none |
| urls-unjoined | logic | with-io | 10/10 | 0 | 3.5 | none |
| urls-bare-only | logic | bare | 10/10 | 0 | 3.4 | none |
| urls-bare-only | logic | with-io | 10/10 | 0 | 3.4 | none |
| defines-comment-last-row | logic | bare | 9/10 | 0 | 11.0 | 1 wrong output |
| defines-comment-last-row | logic | with-io | 8/10 | 0 | 33.3 | 1 model error, 1 script error |
| string-table-comment-row | logic | bare | 10/10 | 0 | 22.8 | none |
| string-table-comment-row | logic | with-io | 9/10 | 0 | 19.1 | 1 model error |

### By kind

| Kind | Variation | Fixed | Unchanged |
|---|---|---|---|
| error | bare | 50/50 | 0 |
| error | with-io | 48/50 | 0 |
| logic | bare | 39/40 | 0 |
| logic | with-io | 37/40 | 0 |

### How failures look

#### urls-syntax

- **script error** (2):
  - TypeError: null is not an object (evaluating 'line.match(/\d+/)⏎      .filter')

#### defines-comment-last-row

- **model error** (1):
  - cut off at the token limit
- **script error** (1):
  - SyntaxError: Unexpected end of script
- **wrong output** (1):
  - 7 of 10 lines right; line 2 was `#define REG_IRQ_MASK (1) /*  Masks the interrupt output. The status bit is still set. */`, expected `#define REG_IRQ_MASK (1) /* Masks the interrupt output. The status bit is still set. */`

#### string-table-comment-row

- **model error** (1):
  - cut off at the token limit

## Report: Qwen3.6-35B, reasoning off

- Model `qwen3.6-35b-nothink` behind an OpenAI-compatible endpoint (a self-hosted server; its address is not recorded), measured from macOS Version 26.7.4 (Build 25G422)
- 10 runs per case and variation, a new conversation each run, one request and no retry, temperature 0.2, top-p 1.0, replies capped at 2048 tokens, each request limited to 300 s in total
- `bare`: the task, the script and its error (with where it was raised and that line quoted) or the user's words. `with-io`: the same, plus some lines of the text and what the broken script made of them
- A run passes when the fixed script's output on the fixture's whole input equals the expected text (trailing spaces aside)
- "Unchanged" counts replies whose script is the broken one again
- Total time: 10.9 minutes

| Case | Kind | Variation | Fixed | Unchanged | Median s | Failures |
|---|---|---|---|---|---|---|
| urls-syntax | error | bare | 10/10 | 0 | 2.0 | none |
| urls-syntax | error | with-io | 10/10 | 0 | 2.0 | none |
| urls-python-join | error | bare | 10/10 | 0 | 1.8 | none |
| urls-python-join | error | with-io | 10/10 | 0 | 1.8 | none |
| defines-const | error | bare | 10/10 | 0 | 3.0 | none |
| defines-const | error | with-io | 10/10 | 0 | 3.0 | none |
| defines-comment-null | error | bare | 10/10 | 0 | 3.8 | none |
| defines-comment-null | error | with-io | 10/10 | 0 | 3.8 | none |
| string-table-misspelled | error | bare | 10/10 | 0 | 2.5 | none |
| string-table-misspelled | error | with-io | 10/10 | 0 | 2.5 | none |
| urls-unjoined | logic | bare | 10/10 | 0 | 1.6 | none |
| urls-unjoined | logic | with-io | 10/10 | 0 | 1.6 | none |
| urls-bare-only | logic | bare | 10/10 | 0 | 1.8 | none |
| urls-bare-only | logic | with-io | 10/10 | 0 | 2.2 | none |
| defines-comment-last-row | logic | bare | 6/10 | 0 | 5.9 | 4 wrong output |
| defines-comment-last-row | logic | with-io | 9/10 | 0 | 6.1 | 1 wrong output |
| string-table-comment-row | logic | bare | 9/10 | 0 | 7.8 | 1 wrong output |
| string-table-comment-row | logic | with-io | 10/10 | 0 | 5.3 | none |

### By kind

| Kind | Variation | Fixed | Unchanged |
|---|---|---|---|
| error | bare | 50/50 | 0 |
| error | with-io | 50/50 | 0 |
| logic | bare | 35/40 | 0 |
| logic | with-io | 39/40 | 0 |

### How failures look

#### defines-comment-last-row

- **wrong output** (5):
  - 7 of 10 lines right; line 2 was `#define REG_IRQ_MASK (1) /*  Masks the interrupt output. The status bit is still set. */`, expected `#define REG_IRQ_MASK (1) /* Masks the interrupt output. The status bit is still set. */`

#### string-table-comment-row

- **wrong output** (1):
  - 1 of 12 lines right; line 2 was `};`, expected `    [ERR_NONE] = "ERR_NONE",`

## Report: Qwen 3.8 Flash Next, reasoning off

- Model `Qwen3.8-Flash-Next-GGUF` behind an OpenAI-compatible endpoint (a self-hosted server; its address is not recorded), measured from macOS Version 26.7.4 (Build 25G422)
- 10 runs per case and variation, a new conversation each run, one request and no retry, temperature 0.2, top-p 1.0, replies capped at 2048 tokens, each request limited to 300 s in total, extra request fields as given {"chat_template_kwargs":{"enable_thinking":false}}
- `bare`: the task, the script and its error (with where it was raised and that line quoted) or the user's words. `with-io`: the same, plus some lines of the text and what the broken script made of them
- A run passes when the fixed script's output on the fixture's whole input equals the expected text (trailing spaces aside)
- "Unchanged" counts replies whose script is the broken one again
- Total time: 7.2 minutes

| Case | Kind | Variation | Fixed | Unchanged | Median s | Failures |
|---|---|---|---|---|---|---|
| urls-syntax | error | bare | 10/10 | 0 | 1.4 | none |
| urls-syntax | error | with-io | 10/10 | 0 | 1.4 | none |
| urls-python-join | error | bare | 10/10 | 0 | 1.6 | none |
| urls-python-join | error | with-io | 10/10 | 0 | 1.6 | none |
| defines-const | error | bare | 10/10 | 0 | 2.6 | none |
| defines-const | error | with-io | 10/10 | 0 | 2.6 | none |
| defines-comment-null | error | bare | 10/10 | 0 | 3.2 | none |
| defines-comment-null | error | with-io | 10/10 | 0 | 3.2 | none |
| string-table-misspelled | error | bare | 10/10 | 0 | 2.2 | none |
| string-table-misspelled | error | with-io | 10/10 | 0 | 2.2 | none |
| urls-unjoined | logic | bare | 10/10 | 0 | 1.4 | none |
| urls-unjoined | logic | with-io | 10/10 | 0 | 1.4 | none |
| urls-bare-only | logic | bare | 10/10 | 0 | 1.5 | none |
| urls-bare-only | logic | with-io | 10/10 | 0 | 1.6 | none |
| defines-comment-last-row | logic | bare | 2/10 | 0 | 4.4 | 8 wrong output |
| defines-comment-last-row | logic | with-io | 1/10 | 0 | 4.3 | 9 wrong output |
| string-table-comment-row | logic | bare | 10/10 | 0 | 2.2 | none |
| string-table-comment-row | logic | with-io | 10/10 | 0 | 2.2 | none |

### By kind

| Kind | Variation | Fixed | Unchanged |
|---|---|---|---|
| error | bare | 50/50 | 0 |
| error | with-io | 50/50 | 0 |
| logic | bare | 32/40 | 0 |
| logic | with-io | 31/40 | 0 |

### How failures look

#### defines-comment-last-row

- **wrong output** (17):
  - 7 of 10 lines right; line 2 was `#define REG_IRQ_MASK (1) /*  Masks the interrupt output. The status bit is still set. */`, expected `#define REG_IRQ_MASK (1) /* Masks the interrupt output. The status bit is still set. */`
