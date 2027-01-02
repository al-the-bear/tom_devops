# Test Tracking — Concept and Workflow

This document defines the test tracking concept supported by Tom Test Kit's `testkit` CLI. It describes the test-code-fix cycle, test description conventions, and how each command supports the workflow.

How the workspace uses testkit together with buildkit (baselines before and after a change, build-tool tests on the
workspace clone, releases and locks): [buildkit and testkit best practices](../../../basics/tom_build_kit/doc/best_practices.md).
Known failures (a passing test recorded as `--`, a test failing only under load, `NOT MEASURED`, pub-cache damage):
[troubleshooting](../../../basics/tom_build_kit/doc/troubleshooting.md).

---

## Table of Contents

1. [Overview](#overview)
2. [Test Description Convention](#test-description-convention)
3. [The Test-Code-Fix Cycle](#the-test-code-fix-cycle)
4. [Tracking File](#tracking-file)
5. [Command Reference (Quick)](#command-reference-quick)
6. [Full Command Reference](#full-command-reference)
7. [Flutter Packages](#flutter-packages)
8. [Line Coverage](#line-coverage)
9. [Exit Code](#exit-code)
10. [Common Options](#common-options)
11. [Output Formats](#output-formats)
12. [Project Traversal](#project-traversal)
13. [TUI Mode](#tui-mode)
14. [Help System](#help-system)
15. [Related Documentation](#related-documentation)
16. [Test Profiles](#test-profiles)
17. [Test Families](#test-families)
18. [Other Languages](#other-languages)

---

## Overview

`testkit` provides automated test result tracking across multiple runs of `dart test` (`flutter test` for Flutter packages, see [Flutter Packages](#flutter-packages); the other languages' runners, see [Other Languages](#other-languages)). It captures structured JSON test output, parses test descriptions for metadata (IDs, creation dates, expected outcomes), and maintains a persistent CSV tracking file that shows how test results evolve over time.

The core idea is that test descriptions carry structured metadata that enables:

- **Identification** — Each test has a unique ID for cross-referencing
- **Expectation management** — Tests declare whether they are expected to pass or fail
- **Temporal tracking** — Creation dates enable sorting and age analysis
- **Regression detection** — Comparing runs reveals new failures vs. known issues

---

## Test Description Convention

Test descriptions follow a structured naming convention:

```dart
test('I-BUG-14a: Records with named fields should return native record [2026-02-10 08:00] (FAIL)', () {
  // test code
});
```

### Format

```text
<ID>: <description> [<creation date>] (<expected result>)
```

| Component | Required | Format | Description |
| --- | --- | --- | --- |
| ID | Optional | `PREFIX-CATEGORY-number` | Unique test identifier |
| Description | Required | Free text | What the test validates |
| Creation date | Optional | `YYYY-MM-DD HH:MM` | When the test was created |
| Expected result | Optional | `PASS` or `FAIL` | Expected outcome; defaults to `PASS` if absent |

### ID Conventions

Projects define their own ID prefixes and categories. Common patterns:

- `I-BUG-n` — Interpreter bugs
- `G-CB-n` — Generator callback tests
- `T-REG-n` — Regression tests
- `TC-alfkqd-PAR-7` — a test of the issue `TC-alfkqd` (issuekit's issue-linked
  form: the issue id, then a module part; the issue id alone is a stub)

The tool does not enforce ID formats: the ID is the text before the first colon
when it starts with a letter and holds only letters, digits, `_` and `-` (a
colon followed by another, `module::test`, is no end of an ID). Besides ASCII
the letters of an issue id's date code count: `ä`, `ñ`, `ö`, `ß`, `ü`, `Ä`,
`Ö`, `Ü`, `Œ` and `œ` (`TC-alßkŒœ-PAR-7`).

### Expected Result

The expected result in parentheses at the end of the description tells the tracker whether a failure is expected:

- `(PASS)` or absent — Test is expected to succeed
- `(FAIL)` — Test is a known limitation or open bug; failure is expected

This distinction is critical for sorting and reporting: an unexpected failure (expected PASS but got FAIL) is a **regression** and ranks higher in the output than an expected failure.

---

## The Test-Code-Fix Cycle

The test-code-fix cycle is the core development workflow that testkit supports.

### Phase 1: Establish Baseline

Before starting work, capture the current state of all tests. This creates a reference point for measuring progress.

```bash
testkit :baseline                       # Run dart test, create baseline file
testkit :baseline -c "before refactor"  # With a comment label
```

### Phase 2: Write Code / Write Tests

Make changes to the codebase — implement features, fix bugs, add tests. New tests should follow the test description convention with creation dates and expected outcomes.

### Phase 3: Run Tests and Track

After changes, run tests and append results to the tracking file. Each run adds a column so you can see how results change over time.

```bash
testkit :test                           # Run dart test, append results column
testkit :test -c "fixed parser bug"     # Run with comment label
```

### Phase 4: Analyze Results

Use the analysis commands to understand what changed:

```bash
testkit :status                         # Quick summary: counts, regressions, fixes
testkit :basediff                       # What changed since baseline?
testkit :lastdiff                       # What changed since the previous run?
testkit :history TK-RUN-5               # How did a specific test evolve?
testkit :flaky                          # Which tests are non-deterministic?
```

### Phase 5: Fix and Iterate

Fix regressions and bugs, then repeat Phase 3–4 until satisfied.

### Phase 6: Manage Tracking Files

When the tracking file grows too large, trim old runs. When starting a new development cycle, reset and create a fresh baseline.

```bash
testkit :trim 5                         # Keep only last 5 runs + baseline
testkit :reset                          # Delete all tracking files, start fresh
```

### Phase 7: Generate Reports

Generate reports for documentation or code review:

```bash
testkit :basediff --report=progress.md           # Markdown report (baseline → latest)
testkit :lastdiff --full --report=lastdiff.md    # With error details
testkit :basediff --output csv:results.csv       # Export as CSV
testkit -s . -r :report --output ztmp/report.md   # One table over every project
```

---

## Tracking File

### File Location and Naming

Tracking files are stored in the project's `testlog/` directory — a folder next
to `doc/` that is **fully gitignored**. Test artifacts are never versioned;
`doc/` holds hand-authored documentation only.

- **Baseline CSV:** `testlog/baseline_<MMDD_HHMM>.csv`
- **Raw JSON output:** `testlog/last_testrun.json` (overwritten each run)
- **Run record:** every `:test` and `:baseline` run is also written in the
  build tools' one result format (tom_build_base's run record, kind `test`,
  one item per test with its file, groups, result and expectation) to
  `testlog/results/` of the folder testkit ran in; the build tools' result
  history reads it with the records of every other tool.

When multiple baseline files exist, testkit automatically uses the most recent one (sorted alphabetically by filename, which orders by timestamp). You can override this with `--baseline-file=<path>`.

### CSV Format

The tracking file is a CSV with metadata rows and a data grid:

```text
ID,Groups,Description,Creation Date,Suite,Expectation,Baseline [02-10 14:30],[02-10 15:45],[02-11 09:00]
TK-1,parser,parses JSON,2026-02-10 08:00,test/parser_test.dart,OK,OK/OK,OK/OK,X/OK
TK-2,,known limitation,2026-02-10 08:00,test/edge_test.dart,X,X/X,X/X,X/X
```

Each column after the metadata columns represents a test run. The first run column is the baseline.

### Result Format

Each result cell uses the format: `<result>/<expectation>`

| Value | Meaning |
| --- | --- |
| `OK` | Test passed |
| `X` | Test failed |
| `-` | Test was skipped |
| `--` | Test was not present in this run |

| Expectation | Source | Meaning |
| --- | --- | --- |
| `OK` | No annotation or `(PASS)` | Test is expected to pass |
| `X` | `(FAIL)` in description | Test is a known failure |

### Result/Expectation Combinations

| Cell | Interpretation |
| --- | --- |
| `OK/OK` | Passed as expected — healthy |
| `X/OK` | Failed unexpectedly — **regression** |
| `X/X` | Failed as expected — known issue |
| `OK/X` | Passed unexpectedly — **progress** (bug may be fixed) |
| `-/OK` | Skipped — needs attention |
| `-/X` | Skipped known failure — acceptable |
| `--/OK` | Not present in this run |

### Sorting Order

Rows in the tracking file are sorted by priority based on the **latest run**:

1. **Failed (unexpected)** — `X/OK` — Regressions come first
2. **Failed (expected)** — `X/X` — Known issues
3. **Passed (unexpected)** — `OK/X` — Potential fixes to verify
4. **Passed (expected)** — `OK/OK` — Healthy tests
5. **Skipped** — `-/*` — Last
6. **Absent** — `--/*` — Not present

Within each group, tests are sorted by creation date (oldest first). Tests without a creation date sort after dated tests.

### Column Timestamps

Run column headers use the compact format `MM-DD HH:MM`:

```text
Baseline [02-10 14:30],[02-10 15:45],[02-11 09:00]
```

Comments, if provided via `-c`, appear in the column header. A run measured with `--coverage` carries its line coverage there too, before the comment: `[11-13 22:00] cov:1234/1520 after fix` (see [Line Coverage](#line-coverage)).

---

## Command Reference (Quick)

| Command | Description |
| --- | --- |
| `:baseline` | Run `dart test`, create a new baseline tracking file |
| `:test` | Run `dart test`, append results to the existing tracking file |
| `:runs` | List all run timestamps in the tracking file |
| `:status` | Quick summary: pass/fail counts, regressions, fixes |
| `:basediff` | Diff baseline vs latest run |
| `:lastdiff` | Diff previous run vs latest run |
| `:diff <ts> [<ts2>]` | Diff two arbitrary runs by timestamp |
| `:history <search>` | Show all results for a test across runs |
| `:flaky` | List tests with inconsistent results across runs |
| `:report` | One table of the latest results of every project; projects without `testlog/` are not measured |
| `:crossreference` | Map tests to source files (aliases: `:crossref`, `:xref`) |
| `:trim <n>` | Remove old runs, keeping last N (baseline always preserved) |
| `:reset` | Delete all tracking files in testlog/ |
| `:fuzz` | Run the package's fuzz campaigns (`fuzz/*_fuzz.dart`, tom_fuzz); exits 1 when a target failed |
| `:mutations` | Catalogued mutation sweep (`tool/mutations.yaml`): killed / survived / invalid, report and `--min-killed` gate |
| `:parity` | Prove a `conformance:` corpus file is read: flip one expectation, every runner the parity table names must fail ([Test Families](#test-families)) |
| `:coverage` | Line coverage of a Dart or Flutter package per file and for the package, generated files left out; exits 1 below the threshold (80 % unless set), naming the files that pull it down |

All commands support project traversal options for multi-project operation. Run `testkit help` for the overview and `testkit help <command>` or `testkit :<command> --help` (e.g. `testkit help report`) for per-command details.

---

## Full Command Reference

### :baseline

Creates a new baseline tracking file by running `dart test` and capturing all test results. This becomes the reference point for comparing future test runs.

**Process:**

1. Repairs the repository's stale library locks ([Lock repair before a run](#lock-repair-before-a-run))
2. Checks that the pub cache can supply every package the project has locked,
   and stops naming them if it cannot (see below)
3. Runs `dart test --reporter json` to capture structured output
4. Saves raw JSON to `testlog/last_testrun.json`
5. Parses test descriptions for IDs, creation dates, and expected outcomes
6. Creates `testlog/baseline_<MMDD_HHMM>.csv` with metadata columns and one result column
7. Sorts tests by the standard sorting order

**A locked package the pub cache cannot supply stops the run.** It is not a
resolution error — `dart pub get` reports success, because the lock is
satisfiable — so without this check it arrives as `Undefined name` at every use
site and reads as an API renamed upstream. testkit stats every hosted lock entry
first and names what is missing, with the path and the repair.

### Lock repair before a run

A library keeps its `pubspec.lock` ignored, so each host's lock freezes where it
was resolved: a new `tom_*` release reaches a host only when someone upgrades
there, and the frozen-lock guards of a suite go red for locks nobody moved.
`:test` and `:baseline` therefore repair the **library** locks of the tested
project's repository first (the repository holding the project; a nested clone's
locks are its own), once per repository and run: each lock with a `tom_*`
resolution behind the newest version on pub.dev that its constraints allow gets
`dart|flutter pub upgrade --unlock-transitive <those packages>` (tom_aibuild_base's
lock repair; nothing else moves, never `--major-versions`). One summary line
follows, e.g. `locks: 1 moved, 0 held in tom_ai/devops (tom_test_kit: tom_build_base 2.79.0 -> 2.81.0)`.

- A **tracked** lock (an application's) is never moved, since that needs a
  commit; a stale one is reported with its repair:
  `locks: tracked <package>/pubspec.lock is stale (...), not moved: buildkit :locks --upgrade --path <package>, then commit it`.
- A resolution that cannot move is counted as **held**; a failed upgrade is named
  with pub's last line. Neither stops the run.
- **Offline** (pub.dev cannot be read) the step is skipped and says so:
  `locks: skipped in <repository>, not measured (...)`.
- With `--dry-run` the summary lists what would move (`locks: <n> to move, ...,
  dry run`); `--no-lock-repair` turns the step off.

**A run that measured nothing writes no baseline.** If no test ran, or a test
file failed to load (an import that does not resolve, a compile error), the
command writes no CSV, prints why — the files that failed to load with the
runner's error, or the exit code and the text `dart test` printed — and exits
non-zero. A baseline is what every later run is compared with; one that is
empty, or silently missing a file's tests, would carry that loss into every
comparison after it. The raw output is still saved to `testlog/last_testrun.json`.

**A failing test is recorded and fails the command.** The baseline is written
with the failing test as `X`, and the command exits 1 (see
[Exit Code](#exit-code)).

**Options:**

| Option | Description |
| --- | --- |
| `-c, --comment=<text>` | Short label shown in the baseline column header |
| `--file=<path>` | Output file path (overrides default `testlog/baseline_<ts>.csv`) |
| `--coverage` | Measure line coverage: `coverage/lcov.info`, and the percentage in the column header ([Line Coverage](#line-coverage)) |
| `--profile=<name>` | Run the test profile `<name>` of `buildkit.yaml` (repeatable; [Test Profiles](#test-profiles)) |
| `--family=<name>` | Only these project families (`conformance`, `golden`, `examples`; repeatable), without the project's own tests; `none`: no family ([Test Families](#test-families)) |
| `--services-keep` | Leave a profile's services running after the tests, for debugging; the commands that remove them are printed |
| `--drive=<file>` | Only these files of a companion-app profile's `drive:` (a path, a file name or a glob of either; repeatable) |
| `--run-id=<id>` | The run id of a companion-app profile (its log folder's `{id}`), instead of its `run-id:`; two runs given the same id share the folder |
| `--test-args=<args>` | Additional arguments passed to `dart test` |
| `--no-lock-repair` | Do not repair the repository's stale library locks first ([Lock repair before a run](#lock-repair-before-a-run)) |

**Examples:**

```bash
testkit :baseline                            # Baseline current project
testkit :baseline -c "v2.0 release"          # Baseline with comment
testkit :baseline --test-args="--tags e2e"   # Only include e2e tests
testkit :baseline -r                         # Baseline all subprojects
```

---

### :test

Runs `dart test` and appends a new result column to the most recent tracking file.

**Process:**

1. Finds the most recent `baseline_*.csv` file in the project's `testlog/` directory
2. Repairs the repository's stale library locks ([Lock repair before a run](#lock-repair-before-a-run))
3. Checks that the pub cache can supply every package the project has locked
4. Runs `dart test --reporter json` to capture structured output
5. Saves raw JSON to `testlog/last_testrun.json`
6. Parses results and appends a new column with timestamp header
7. New tests (not in the tracking file) are added as new rows
8. Missing tests (in tracking file but not in run) are marked as absent (`--`)
9. Re-sorts rows by the standard sorting order based on the latest results

**Runs that cannot be trusted fail.** A run in which no test ran records no
column and exits non-zero. A run in which a test file failed to load records
the tests that did run — their results are real — then names the file that did
not load and exits non-zero, so its missing tests are never mistaken for a
smaller suite. A failing test is recorded as `X`, and the command exits 1, as
`dart test` does (see [Exit Code](#exit-code)).

**Options:**

| Option | Description |
| --- | --- |
| `-c, --comment=<text>` | Short label shown in the run column header |
| `--file=<path>` | Tracking file to update (instead of most recent) |
| `--baseline` | Create baseline if no tracking file exists |
| `--no-update` | Run tests and print summary without updating baseline; needs no baseline (it then compares with no expectations), except with `--failed` / `--mismatched` |
| `--coverage` | Measure line coverage: `coverage/lcov.info`, and the percentage in the run's column header ([Line Coverage](#line-coverage)) |
| `--profile=<name>` | Run the test profile `<name>` of `buildkit.yaml` (repeatable; [Test Profiles](#test-profiles)) |
| `--family=<name>` | Only these project families (`conformance`, `golden`, `examples`; repeatable), without the project's own tests; `none`: no family ([Test Families](#test-families)) |
| `--services-keep` | Leave a profile's services running after the tests, for debugging; the commands that remove them are printed |
| `--drive=<file>` | Only these files of a companion-app profile's `drive:` (a path, a file name or a glob of either; repeatable) |
| `--run-id=<id>` | The run id of a companion-app profile (its log folder's `{id}`), instead of its `run-id:`; two runs given the same id share the folder |
| `--test-args=<args>` | Additional arguments passed to `dart test` |
| `--no-lock-repair` | Do not repair the repository's stale library locks first ([Lock repair before a run](#lock-repair-before-a-run)) |

**Test args:** Arguments are passed through to `dart test`. testkit always adds `--reporter json` internally. Forbidden args (will be rejected): `--reporter`, `--file-reporter`, `--pause-after-load`, `--debug`.

Common dart test options:

| dart test option | Description |
| --- | --- |
| `-n, --name=<regex>` | Filter tests by name (regex) |
| `-N, --plain-name=<text>` | Filter tests by plain-text name |
| `-t, --tags=<tags>` | Run only tests with specified tags |
| `-x, --exclude-tags=<tags>` | Exclude tests with specified tags |
| `--fail-fast` | Stop after first failure |
| `--timeout=<duration>` | Test timeout (e.g. `15s`, `2x`, `none`) |

**Examples:**

```bash
testkit :test                                # Append run to latest baseline
testkit :test -c "after refactor"            # Run with comment
testkit :test --baseline                     # Create baseline if missing
testkit :test --test-args="--name parser"    # Only run parser tests
testkit :test --no-update                    # Run tests, show summary without updating
testkit :test --profile nats                 # Run the nats profile with its NATS server
```

---

### :runs

Lists all run timestamps in the tracking file. Use these timestamps with `:diff`.

**Output columns:** `#` (index), Timestamp, Type (baseline/run), Comment

**Options:**

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `plain`, `csv`, `json`, `md` or `<format>:<filename>` |

**Example output:**

```text
Runs in baseline_0210_1430.csv

#  Timestamp    Type      Comment
-  -----------  --------  ----------------
1  02-10 14:30  baseline  initial
2  02-10 15:45  run       after refactor
3  02-11 09:00  run       fixed parser bug
```

---

### :status

Shows a quick summary of the current tracking state without running tests.

**Output includes:**

- File path and number of runs
- Total tests, pass/fail/skip/absent counts from the latest run
- Regressions and fixes since baseline (if ≥2 runs exist)
- Regressions and fixes since the previous run (if ≥2 runs exist)

A regression is a test that was OK in the older run but X in the newer run. A fix is the reverse.

**Example output:**

```text
  File: testlog/baseline_0210_1430.csv
  Runs: 3
  Tests: 87 (82 passed, 3 failed, 2 skipped)

  Since baseline:
    Regressions: 1
    Fixes:       4

  Since last run:
    Regressions: 0
    Fixes:       2
```

---

### :basediff

Shows all tests that changed between the baseline (first run) and the latest run. Useful for seeing overall progress since tracking began.

**Process:**

1. Loads the tracking file
2. Computes differences between the first and last run columns
3. Sorts by priority: regressions first, then other changes, then fixes
4. Outputs a table with change labels

**Options:**

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `plain`, `csv`, `json`, `md` or `<format>:<filename>` |
| `--full` | Include error messages and stack traces from `last_testrun.json` |
| `--report=<file>` | Generate a detailed Markdown report (mutually exclusive with `--output`) |

**Change labels:**

| Label | Meaning |
| --- | --- |
| `REGRESSION` | Was passing, now failing |
| `FIXED` | Was failing, now passing |
| `REMOVED` | Test no longer present |
| `NEW` | Test appeared since baseline |
| `- → OK`, `OK → -`, etc. | Other status changes |

**Examples:**

```bash
testkit :basediff                            # Show changes since baseline
testkit :basediff --full                     # Include error details
testkit :basediff --report=progress.md       # Write Markdown report
testkit :basediff --output csv:changes.csv   # Export as CSV
```

---

### :lastdiff

Shows all tests that changed between the second-to-last run and the most recent run. Useful for seeing what changed in the last test cycle.

Same options and output format as `:basediff`. Requires at least 2 runs.

**Examples:**

```bash
testkit :lastdiff                        # Changes since previous run
testkit :lastdiff --full                 # Include error details
testkit :lastdiff --output md            # Output as Markdown
```

---

### :diff

Compares two arbitrary runs by timestamp. Use `:runs` to see available timestamps.

**Usage:**

```text
testkit :diff <timestamp>              # Compare that run vs latest
testkit :diff <timestamp1> <timestamp2>  # Compare two specific runs
```

**Timestamp formats:** `MM-DD_HHMM`, `MM-DD HH:MM`. These match the timestamps shown by `:runs`.

Same options as `:basediff` (`--output`, `--full`, `--report`).

**Examples:**

```bash
testkit :diff 02-10_1430                     # Compare 02-10 14:30 vs latest
testkit :diff 02-10_1430 02-11_0900          # Compare two specific runs
testkit :diff "02-10 14:30" --full           # With error details
```

---

### :history

Shows all results for one or more tests across all runs, making it easy to track regressions and fixes over time.

**Usage:**

```text
testkit :history <search>
```

The search term is matched case-insensitively against:

- **Test ID** (e.g., `TK-RUN-5`) — an exact ID match returns only that test
- **Test description** text
- **Group path**
- **Full test path** (groups + description combined)

If multiple tests match, all are shown in the same table.

**Options:**

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `plain`, `csv`, `json`, `md` or `<format>:<filename>` |

**Example output:**

```text
History: test A

Test          B 02-10 14:30  02-11 10:00  02-12 16:45
------------  -------------  -----------  -----------
TK-A: test A  OK/OK          X/OK         OK/OK
```

**Examples:**

```bash
testkit :history TK-RUN-5                # By exact test ID
testkit :history "parse JSON"            # By description substring
testkit :history parser                  # All tests matching "parser"
testkit :history TK-RUN --output csv     # Export as CSV
```

---

### :flaky

Lists tests with inconsistent results across runs — tests that sometimes pass and sometimes fail. Useful for identifying non-deterministic or environment-sensitive tests.

Requires at least 2 runs. Only considers OK and X results (skip and absent are ignored for flakiness).

**Output columns:** ID, Description, Pass count, Fail count, Flips, Fail Rate%

A **flip** is a transition between OK and X in consecutive runs (e.g., OK→X or X→OK). More flips indicate higher flakiness. Tests are sorted by flip count (most flaky first).

**Options:**

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `plain`, `csv`, `json`, `md` or `<format>:<filename>` |

**Examples:**

```bash
testkit :flaky                           # Show flaky tests
testkit :flaky --output json             # Export as JSON
testkit :flaky -r                        # Check all subprojects
```

---

### :report

One table of the latest results of every project the traversal visits, read
from each project's `testlog/`; nothing runs and nothing is written into the
projects. Use it after a workspace run to see which projects are green, which
regressed and which were never measured.

Rows are sorted by project path. **Columns:** Project (relative to the execution root), State, Last run,
Passed, Failed, Skipped (the latest run), Regressions (tests that passed in
the baseline and fail in the latest run, as `:status` counts them), Flaky
(tests that passed in one run and failed in another, as `:flaky` finds them),
Coverage (the latest run's line coverage, when measured). A line under the
table counts the projects per state.

**State:**

| State | Meaning |
| --- | --- |
| `green` | Every test of the latest run passed or was skipped |
| `failing` | Tests fail in the latest run, none of them a regression |
| `regressed` | A test that passed in the baseline fails in the latest run |
| `not measured` | No tracking file in `testlog/`: nothing is known, so never counted as clean |

**Options:**

| Option | Description |
| --- | --- |
| `--output=<file>` | Also write the report: `<file>.md` (Markdown) or `<file>.json` (JSON), or `md:<file>` / `json:<file>`. A file inside a `doc/` folder is refused (exit 1): `doc/` holds hand-authored documents only. |

**Examples:**

```bash
testkit -s tom_ai -r -p 'tom_ai/basics/*' -p 'tom_ai/devops/*' :report   # basics and devops packages in one table
testkit -s . -r :report --output ztmp/test_report.md              # whole workspace, also as Markdown
testkit :report --output json:ztmp/test_report.json               # this project, as JSON
```

---

### :crossreference

Maps each test in the tracking file to its source file and line number. Useful for navigating from tracking results back to code.

**Aliases:** `:crossref`, `:xref`

**Process:** Searches the source file (recorded during test execution as the test suite path) for the test description string to find the line number.

**Output columns:** ID, Group, Description, Source File, Line, Link

**Options:**

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `plain`, `csv`, `json`, `md` or `<format>:<filename>` |

**Examples:**

```bash
testkit :crossreference                  # Map tests to source
testkit :xref --output csv:xref.csv      # Export as CSV
testkit :crossref --output md:xref.md    # Export as Markdown
```

---

### :trim

Removes old run columns from the tracking file, keeping only the last N runs. The baseline (first run) is **always preserved** regardless of N.

**Usage:**

```text
testkit :trim <n>
```

Where `<n>` is the number of most recent runs to keep. The baseline is always included, so the file will contain baseline + last N-1 non-baseline runs (= N total columns). Runs in between are removed. Prompts for confirmation unless `--force` is used.

**Options:**

| Option | Description |
| --- | --- |
| `--force` | Skip the confirmation prompt |

**Examples:**

```bash
testkit :trim 5                          # Keep baseline + last 4 runs
testkit :trim 3 --force                  # Trim without confirmation
testkit :trim 10 -r                      # Trim all subprojects
```

---

### :reset

Deletes all tracking files from the project's `testlog/` directory. This removes all `baseline_*.csv` files and `last_testrun.json`. Other files in `testlog/` are preserved. Prompts for confirmation unless `--force` is used.

**Options:**

| Option | Description |
| --- | --- |
| `--force` | Skip the confirmation prompt |

**Examples:**

```bash
testkit :reset                           # Delete with confirmation
testkit :reset --force                   # Delete without prompt
testkit :reset -r                        # Reset all subprojects
```

---

### :fuzz

Runs the package's fuzz campaigns: every `fuzz/*_fuzz.dart` file, each a `main` calling
[tom_fuzz](https://pub.dev/packages/tom_fuzz)'s `fuzzMain` with the package's fuzz targets. Each campaign runs as
`dart run <file>` in the package and shows its own report as it runs; testkit reads the reports back, prints the totals
and exits 1 when a target failed, or a campaign ended without a report. A package without a campaign file is skipped
by name.

The short, fixed-seed run belongs in the unit suite instead (tom_fuzz's `fuzzTest`); `:fuzz` is the long campaign a
person starts.

**Options:**

| Option | Description |
| --- | --- |
| `-n, --iterations=<count>` | Inputs per target (default 100000 without `--duration`) |
| `-d, --duration=<seconds>` | Seconds per target |
| `--seed=<n>` | Seed of the mutations (default from the clock; each report names its seed) |
| `-t, --target=<name>` | Only these targets |
| `--campaign=<name>` | Only campaign files whose name contains this |
| `--timeout-ms=<ms>`, `--memory-mb=<mb>` | Bounds per input (2000 ms, 512 MB) |
| `--report=<path>` | Write all reports as one JSON list |
| `--no-coverage` | Do not measure coverage (no VM service) |

Failures are saved as the input plus a description (seed, iteration, error, stack trace) under
`fuzz/corpus/<target>/failures/`, where the next run replays them first.

**Coverage.** Each target runs in a process of its own. A target that names coverage libraries
(`FuzzCampaignTarget(..., coverage: ['package:my_app/src/saml/'])`, tom_fuzz 0.2.0) runs under the VM service, paused on
exit; testkit collects the line coverage of those libraries (package:coverage) before letting it go, and the report
gives it (`coverage: 85.7 % (6/7 lines) of package:my_app/src/saml/`, and `coveredLines` / `coverableLines` in the
JSON). Hits from the fuzzer's worker isolates count, killed ones included. Only lines the VM records (calls, function
entries) count. A target that names no library, a campaign on an older tom_fuzz (no `--describe`; it runs whole) or
`--no-coverage` reports `not measured`.

**Examples:**

```bash
testkit :fuzz --duration 600                         # ten minutes per target
testkit :fuzz --iterations 1000000 --seed 42 --target saml_response
testkit :fuzz --report ztmp/fuzz_report.json         # gate evidence
```

---

### :mutations

A catalogued mutation sweep (alias `:mutate`): break each recorded behaviour of the package on purpose and see whether
the tests that name it notice. A test that *names* a behaviour is not one that *pins* it; a mutation the named tests
still pass is a behaviour the suite does not test.

**The catalogue** is committed in the package, `tool/mutations.yaml` by default. Module, then one entry per behaviour:
the smallest `find`/`replace` edit that removes the promise, and the test files that must fail.

```yaml
cache:
  - behaviour: a read promotes the entry to most-recently-used
    file: lib/src/cache/server_cache.dart
    find: "        if (_first != entry) {"
    replace: "        if (false) {"
    tests: test/cache_test.dart test/cache_lru_test.dart
    requires: db
```

The file is read line by line, not as YAML: an unindented `name:` starts a module, a dash and a space an entry, every other line is
`key: value` split at the first colon and space (so an unquoted value may contain one); a double-quoted value has its escapes
decoded (`\n`, `\t`, `\"`); `tests` and `requires` are space-separated.

**Preconditions.** A behaviour covered only by tests that self-skip without a database or a service names it in
`requires:`; the package declares each in `tool/mutation_requirements.yaml`, with one check:

```yaml
db:
  description: the MariaDB the db-tagged suites need
  tcp: 127.0.0.1:3309        # or env: NAME, file: path, command: shell line (exit 0 within 10 s)
```

An entry whose precondition is not met is **skipped**, not run: its suites would self-skip, pass, and report the
mutation as surviving. A `requires:` the file does not declare stops the sweep.

**What the sweep does, in order:**

1. Every `find` of the selected modules must occur in its file exactly once; every drifted entry is named, and nothing
   runs until the catalogue is fixed.
2. The named tests run once unmutated (`dart test -j 1`, `flutter test` for a Flutter package). A red baseline stops
   the sweep: a red suite would call every mutation killed.
3. Each entry: the edit is applied, its tests run, and the file is restored whatever happens, a timeout, an error,
   SIGINT and SIGTERM included. A run past `--timeout` is stopped with its whole process tree (the test VMs `dart test`
   started) and counts as **killed (hung)**: the suite noticed.
4. Verdicts: **killed** (the tests failed), **survived** (they passed), **invalid** (the mutant does not compile: it
   fails every test without asking anything of them, so the entry has to be rewritten), **skipped**.

**The report** is written to `testlog/mutations_<MMDD_HHMM>.json` and `.md`: killed, survived, invalid and skipped per
module, the kill rate (killed / run), and every survivor and invalid mutant with its behaviour; the survivors are also
printed with their edit.

**Exit code and gate.** Without `--min-killed` every survivor and invalid mutant fails the run, and the exit code is
their number (1 when the sweep stopped early; capped at 125). With `--min-killed <percent>` the run passes when the kill
rate reaches the threshold, and fails when no mutation ran (NOT MEASURED).

**Options:**

| Option | Description |
| --- | --- |
| `<module> ...`, `--module=<name>` | Modules to sweep (default all) |
| `--list` | List the selected entries and run nothing |
| `--min-killed=<percent>` | Pass when at least this percentage of the mutations run was killed |
| `--timeout=<seconds>` | Time bound of one test run (default 600) |
| `--catalogue=<path>`, `--requirements=<path>` | Other files than `tool/mutations.yaml` / `tool/mutation_requirements.yaml` |
| `--report=<path>` | Report path without extension (default `testlog/mutations_<MMDD_HHMM>`) |

**Examples:**

```bash
testkit :mutations --list
testkit :mutations cache endpoints
testkit :mutations --min-killed 80          # the gate: at least 80 % killed
```

Run it by hand from the repository; a sweep runs the named tests once per mutation, so a large catalogue takes a while.

---

## Flutter Packages

Flutter packages use the same commands as Dart packages: `testkit :baseline`,
`testkit :test` and every analysis command work on them unchanged.

**Detection.** testkit runs `flutter test` for a package whose `pubspec.yaml`
declares the Flutter SDK, and `dart test` for every other package:

```yaml
dependencies:
  flutter:
    sdk: flutter
```

That is the signal the Flutter tooling itself uses. `flutter` as a hosted
dependency, or `flutter_test` in `dev_dependencies` alone, does not count; a
missing or unreadable pubspec falls back to `dart test`. With `-v` testkit
prints the command it runs (`Running: flutter test --reporter json ...`).

**Same protocol, same tracking.** `flutter test --reporter json` emits the
package:test JSON protocol `dart test` does, so the parser, the
`testlog/baseline_<MMDD_HHMM>.csv` tracking file, `testlog/last_testrun.json`,
the test description convention and the exit code are identical. Widget tests
are recorded like any other test.

**Running it.** The Flutter SDK must be on `PATH` (`flutter.bat` on Windows);
when the launcher is missing, testkit says so and exits 1. `flutter test`
resolves the package itself, so a stale `.dart_tool/` is repaired by `flutter
pub get`, not `dart pub get`.

**`--test-args` are passed to `flutter test`**, which accepts most of the
`dart test` options but not all:

| Options | `dart test` | `flutter test` |
| --- | --- | --- |
| `--name`, `--plain-name`, `--tags`, `--exclude-tags`, `--timeout`, `--concurrency`, `--fail-fast`, `--run-skipped`, `--total-shards` / `--shard-index`, `--test-randomize-ordering-seed`, `--coverage` | yes | yes |
| `--platform`, `--compiler`, `--chain-stack-traces` | yes | no |
| `--update-goldens`, `--dart-define`, `--device-id`, `--flavor` | no | yes |

The options testkit rejects (`--reporter`, `--file-reporter`,
`--pause-after-load`, `--debug`) are rejected for both runners.

## Line Coverage

`--coverage` on `:baseline` and `:test` measures the run's line coverage:

```bash
testkit :baseline --coverage            # baseline with its coverage
testkit :test --coverage -c "after fix" # run column with its coverage
testkit -s . -r :test --coverage        # every project of the workspace
```

- **Dart packages** run `dart test --coverage-path=coverage/lcov.info`; this
  needs package:test 1.27.0 or later in the project's lock. With an older one
  testkit says so and runs the tests without coverage.
- **Flutter packages** run `flutter test --coverage
  --coverage-path=coverage/lcov.info`.
- A project with another runner (a `testkit:` section, a `test:` step, a
  runner template) runs without coverage, with a note.

The lcov report is written to `coverage/lcov.info` in the project (a report
left by an earlier run is deleted first); add `coverage/` to the project's
`.gitignore`; testkit notes it when git would track the file. The run's
covered and coverable lines (summed over the report: lcov's `LH` / `LF`) are
printed (`Line coverage: 81.2% (1234/1520 lines)`) and kept in the run's
column header as `cov:<covered>/<coverable>`, so they stay with the tracking
file:

```text
Baseline [11-13 22:00] cov:1234/1520,[11-13 23:10] cov:1240/1520 after fix
```

`:status` shows the latest measured coverage (and the baseline's), `:runs` a
*Line coverage* column and `:history` a *Line coverage* row, whenever a run
measured it. A run without `--coverage` records none.

### The coverage gate: `:coverage`

`:baseline --coverage` and `:test --coverage` record a run's figure; `:coverage`
measures a Dart or Flutter package's line coverage file by file and holds the
package to a threshold:

```bash
testkit :coverage                      # run the tests with coverage, judge them
testkit :coverage --threshold 85       # another threshold for this run
testkit :coverage --no-run             # judge coverage/lcov.info as it is
testkit :coverage --exclude "lib/src/legacy/**"
testkit -s . -r :coverage              # every Dart and Flutter package
```

1. It runs `dart test` / `flutter test` with coverage into
   `coverage/lcov.info` (a Dart package needs package:test 1.27.0 or later;
   `--no-run` reads the report there instead).
2. It counts the package's `lib/` files and leaves out generated ones:
   `*.g.dart`, `*.reflection.dart`, `*.reflection_segment.dart`, `*.b.dart`
   and `*.versioner.dart` by default, and the patterns the package adds.
3. It prints the line coverage of every file, lowest first, and of the
   package, and names the files it left out.
4. It records the figure and the time in `testlog/coverage.json` (with the
   per-file figures, the threshold and the patterns), so the last run's result
   stays readable.
5. Below the threshold it exits 1 and lists the files below it, the most
   uncovered lines first: the files that pull the figure down. Failing tests
   also exit 1, with the figure still measured.

A package sets its threshold and further patterns in its `buildkit.yaml`:

```yaml
testkit:
  coverage:
    threshold: 85            # percent, default 80
    exclude:                 # globs relative to the package, added to the defaults
      - lib/src/legacy/**
    defaultExcludes: true    # false: only exclude: applies
```

`--threshold` wins over the file's; `--exclude` adds to the patterns. The
command is started by a person or a pipeline step, never on a schedule.

---

## Exit Code

`:baseline` and `:test` exit with the verdict of the run, as `dart test` does,
so a script can tell a red suite from a green one by the exit code alone:

| Exit code | Meaning |
| --- | --- |
| `0` | Every test passed (an `--failed` / `--mismatched` run with nothing to re-run included) |
| `1` | A test failed, no test ran, a test file failed to load, or the command could not run (no tracking file, an unreadable tracking file, a pub cache that cannot supply the lock) |

A failing test does not stop the tracking: its run is still recorded (`:test`)
or its baseline still written (`:baseline`), and stderr names the reason,
e.g. `[<project>] 1 test failed.`. A test whose description expects a failure
(`(FAIL)`) is a failing test here too: the expectation steers the `X/X` result,
not the exit code. Over several projects the process exits 1 when any project's
run failed.

## Common Options

These options are available on every command:

| Option | Description |
| --- | --- |
| `-v, --verbose` | Enable verbose output (shows file paths, extra details) |
| `-l, --list` | List projects that would be processed, without running the command |
| `-h, --help` | Show help for this command |
| `--baseline-file=<path>` | Use a specific baseline file instead of the most recent |

---

## Output Formats

Several commands accept `--output=<spec>` to control the output format and destination:

```text
--output=plain               # Plain text table to stdout (default)
--output=csv                 # CSV to stdout
--output=json                # JSON to stdout
--output=md                  # Markdown to stdout
--output=csv:results.csv     # CSV to file
--output=json:data.json      # JSON to file
--output=md:report.md        # Markdown to file
```

The `--report=<file>` option (on diff commands) generates a detailed Markdown report with error messages and stack traces, which is different from `--output=md` (which outputs just the diff table).

---

## Project Traversal

testkit supports multi-project operation through the standard tom_build_base navigation system. This lets you run any command across multiple projects in a workspace (every language testkit can run; see [Other Languages](#other-languages)).

### Default Behavior

By default, testkit operates on **the current directory only** (non-recursive). It checks if the current directory is a testable project (has both `pubspec.yaml` and a `test/` directory). If so, the command runs on that project.

### Traversal Options

| Option | Description |
| --- | --- |
| `-s, --scan=<path>` | Scan a directory for projects (default: `.`) |
| `-r, --recursive` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `-R, --root[=<path>]` | Workspace mode: detect or specify workspace root, scan recursively |
| `-p, --project=<pattern>` | Process projects matching a glob pattern |
| `-b, --build-order` | Process in dependency order (default: on) |
| `-i, --include=<pattern>` | Include only projects matching pattern |
| `-o, --exclude=<pattern>` | Exclude projects matching pattern |

### Inside a Project

When running inside a project directory (the most common case), testkit:

1. Verifies the directory has `pubspec.yaml` and `test/`
2. Looks for the tracking file in `testlog/` (the most recent `baseline_*.csv`)
3. Runs the command on that single project

```bash
cd my_package
testkit :status          # Status for my_package only
```

### Workspace Tree Traversal

Use `-R` to scan an entire workspace, or `-r` to recurse from the current location:

```bash
# From the workspace root — process ALL projects with test/ directories
testkit :status -R

# From a subdirectory — recurse into child projects
cd packages/
testkit :status -r

# Scan a specific directory
testkit :status -s packages/core

# Only specific projects
testkit :status -p "tom_*"

# Exclude projects
testkit :status -R --exclude="*_example"
```

A project is considered **testable** if it has both:

- A `pubspec.yaml` file
- A `test/` directory

Projects with a `.skip` file are always skipped during traversal.

### Listing Projects

Use `-l` to preview which projects would be processed without running the command:

```bash
testkit :test -R -l      # List all workspace projects that would be tested
```

### Multi-Project Output

When processing multiple projects, testkit prints each project path as a header, followed by the command output. A summary is printed at the end:

```text
packages/core:
  File: testlog/baseline_0210_1430.csv
  Runs: 3
  Tests: 45 (42 passed, 3 failed)

packages/utils:
  File: testlog/baseline_0210_1430.csv
  Runs: 2
  Tests: 23 (23 passed, 0 failed)

testkit: Processed 2 project(s)
```

Each project has its own independent tracking file in its own `testlog/` directory.

---

## TUI Mode

testkit includes an interactive TUI (terminal user interface) mode:

```bash
testkit --tui                    # Launch TUI for current project
testkit --tui -R                 # Launch with workspace root
```

The TUI provides a full-screen dashboard for running baselines and tests interactively.

---

## Help System

```bash
testkit help                     # Overview of all commands
testkit help <command>           # Detailed help for a specific command
testkit :<command> --help        # The same
testkit :baseline --help         # Example: detailed :baseline help
testkit :crossref --help         # Aliases work too: crossref, xref
testkit --help                   # Same as testkit help
testkit version                  # Show version information
```

---

## Related Documentation

- [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) — Standard navigation options
- [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md) — Configuration and project discovery

## Test Profiles

A test profile is a named test run with what it needs around it, declared in
the `test-profiles:` section of the project's `buildkit.yaml` (typed by
tom_aibuild_base, `doc/test_profiles.md`): files written for the run, services
and processes started before the tests and removed after them, environment,
test tags, a time-zone matrix, a narrowed PATH, the tokens it needs. `testkit :test --profile <name>` (and `:baseline`)
runs it; `--profile` repeats, one run per profile, in order. In a traversal a
project that does not declare the profile runs nothing and says so, naming the
profiles it has.

```yaml
test-profiles:
  nats:
    services:
      - image: nats:2.10-alpine
        args: [-js, -m, "8222"]
        ports: {"4222": 14222, "8222": 18222}   # container port: host port (127.0.0.1)
        ready: {http: "http://127.0.0.1:18222/healthz?js-enabled-only=true", timeout: 60s}
    env: {TOM_NATS_TEST_URL: "nats://127.0.0.1:14222"}
    tags: [nats]
    all-skipped: fail
  db:
    services:
      - compose: docker-compose.test.yaml       # its health checks are the readiness
        ready: {timeout: 3m}
    tags: [db]
    all-skipped: fail
  integration:
    write: {".env": "APP_ENV=dev\nDB_URL=postgres://127.0.0.1:15432/app\n"}
    services:
      - compose: docker-compose.yaml
        services: [db]
      - process: dart run bin/server_start.dart port=8080   # in the background
        ready: {http: "http://127.0.0.1:8080/health", log: "environment: dev", timeout: 90s}
      - process: [dart, run, bin/migrate.dart, --migrate-only]
        background: false                                    # runs to completion first
    files: [test/todo_endpoints_integration_test.dart]
    all-skipped: fail
```

| Key | What the run does with it |
| --- | --- |
| `write` | Files written into the project before the services start (path relative to the project: content) and removed after the run. A file that already exists fails the run: it is never overwritten |
| `services` | `image:` a container (`args`, `ports`, `env`); `compose:` the services of a Compose file of the project (`services:` a subset), started with `docker compose up --wait`; `process:` a program (a command line or a list, no shell; `name`, `cwd` relative to the project, `env`). A process gets `COMPOSE_PROJECT_NAME` set to the profile's Compose project, so a `docker compose run --rm <job>` step reaches the profile's Compose services. A process runs in the background beside the tests and is stopped after them (SIGTERM to it and its children, SIGKILL after 5 s); with `background: false` it runs to completion before the next service, and a non-zero exit (or outliving `ready: timeout:`) fails the run. Each service is started and waited for (`ready:`) before the next |
| `ready` | `http:` a URL polled until it answers 2xx; `port:` a port on 127.0.0.1 polled until it takes a connection; `log:` a regular expression a line the process printed matches (a process only); `eval:` a D4rt eval callback polled until it answers true; `timeout:` how long they may take (default 60 s). Every check given must hold. A service that does not start, exits or does not become ready fails the run with its last log lines |
| `tests-in` | The folder whose tests run (relative to the project, e.g. `../advanced_openapi_client`): `files:`, tags and concurrency select among its tests; the results are recorded for the project. Not with a family |
| `env` | Added to the tests' environment, the processes' and docker's (a Compose file's `${SERVER_IMAGE:-...}` reads it) |
| `files` | Only these test files (paths or globs, relative to the project; sorted), given to `dart test` / `flutter test`; a pattern matching no file fails the run. Not with a family |
| `concurrency` | `--concurrency=<n>` for `dart test` / `flutter test` (a whole number from 1) |
| `tags`, `exclude-tags` | `--tags` / `--exclude-tags` for `dart test` / `flutter test`; another runner runs every test, which is said |
| `zones` | The suite runs once per zone with `TZ` set; each test is recorded per zone (`UTC > <test>`) |
| `path` | `prepend:` folders put before the PATH; `exclude:` executable names (globs, `git*`) made unreachable: the tests get a PATH of one folder linking every other executable of it |
| `needs-token` | Environment variables holding tokens; without one the profile is skipped |
| `all-skipped: fail` | A run in which every test skipped (the service never answered) fails: a failing result `every test of the profile skipped` is added; else each test file whose every test skipped, while others ran, adds `every test of <file> skipped`. In a companion-app run each driven file whose every test skipped fails as `companion-app > drive > <file>`, also when the other files ran |
| `when` | A D4rt eval callback; the profile runs only when it answers true |

**Services.** Containers are named per run
(`tk-<project id>-<profile>-<service>-<n>-<run>`) and labelled
`tom.testkit.profile=<project id>.<profile>`; a Compose file runs as the
Compose project `tk-<project id>-<profile>`. They are removed after the tests,
also when the run is stopped (Ctrl-C, SIGTERM), and what a crashed run left is
removed by the next run of the same profile. `--services-keep` leaves them up
and prints the commands that remove them. Docker is found on the PATH, else
where Docker Desktop and Homebrew install it (a program started from a desktop
launcher has no `/usr/local/bin` on its PATH).

**Skipped profiles.** A profile that cannot run here is a named skip, never a
failure: a token it needs is not set, its `when:` answers false, or it has
an image, a Compose file or a platform and this host has no Docker (the CLI
not found, or its daemon not answering); processes alone need no Docker. The run says `profile <name> skipped: <reason>`, records nothing in
the tracking file, and its run record holds an item `profile:<name>` skipped as
cannot-run with the reason, counted apart from pass and fail.

**Eval callbacks** (`when:`, `ready: eval:`) are one Dart expression with
`project`, `env`, `tool(name)`, `exists(path)` and `succeeds(command, args)`
in scope, e.g. `succeeds('docker', ['exec', 'db', 'pg_isready'])`. They run in
the process's one D4rt interpreter, created at the first callback and kept for
the rest of the process (tom_aibuild_base `doc/d4rt.md`).

**The column** of a profile run is commented `profile <name>` unless
`--comment` says otherwise.

---

## Test Families

The families of tests most projects do not have, declared in the project's
`buildkit.yaml` (typed by tom_aibuild_base, `doc/test_families.md`). Every item
is recorded as a test, so `:status`, the diffs, `:history` and `:flaky` cover
them like any other test; each item's output is kept in
`testlog/families/`.

**Beside the project's tests.** `conformance:`, `golden:` and `examples:` join
`testkit :test` and `:baseline` after the project's own runner and its testers:

| Section | Recorded as | Passed when |
| --- | --- | --- |
| `conformance:` (corpus, a runner per language, parity table) | `conformance > <language>` | the runner exits 0 over the corpus |
| `golden:` (a writer per language, the `reference`) | `golden > <language>` | the writer wrote its log and the log equals the reference writer's byte for byte (without a reference: its committed version) |
| `examples:` (command, expected output, exit code, placeholders) | `example > <name>` (with `files:` `> <file>`, with `zones:` `> TZ=<zone>`) | it exits with its code and prints its expected output (a `{{name}}` placeholder matches its regular expression); with `check: exit` the exit code alone. `files:` globs run the command once per matched file (`{file}` in it), `zones:` once per time zone (`TZ` set); `timeout:` stops an item that runs longer, a failure |

A runner, writer or example names the programs it `needs:`; without one it is
skipped with the reason. `--family <name>` (repeatable, comma-separated) runs
only those families, without the project's own tests; `--family none` runs the
project's tests alone.

```bash
testkit :test --family conformance           # the nine languages' runners only
testkit :test --family none                  # the project's own tests only
```

**The parity gate.** `testkit :parity --file <corpus file> --from <regex> --to
<text>` replaces the one match of `--from` in the corpus file (it must match
exactly once), runs every runner the parity table names for that file (a file
the table does not name: every runner) and requires every one of them to fail:
a runner that stays green does not read the file, a skipped one proves nothing;
both fail the gate. `--runner <name>` (repeatable, comma-separated) names the
runners instead of the table, for a case of the file that more runners read
than the table names; one the `conformance:` section does not declare is
refused. The corpus is restored whatever happens.

```bash
testkit :parity --file editor_cases.json --from '"expect": "2\.0"' --to '"expect": "2"'
```

**Instead of the project's tests.** A test profile with one of these keys runs
that family when `testkit :test --profile <name>` names it:

| Key | Recorded as | What runs |
| --- | --- | --- |
| `memcheck:` | `memcheck > <target> > sanitizers`, `memcheck > <target> > leaks` | Each target is built; its sanitizer build must exit 0 and print what the plain build prints; the leak checker (`leaks --atExit` on macOS, else valgrind, else LeakSanitizer on Linux) must find nothing |
| `companion-app:` | `companion-app > build`, `> start`, `> stage > <name>`, each test the driven files report | The app is built and started (ready when its output matches `ready:`), the stages before run, each `drive:` file is run with the drive command under the idle watchdog (`idle-timeout:`) and the wall-clock limit (`timeout:`), the stages after run, the app is stopped |
| `platform:` | `platform > <profile>`; with `reporter: json` each test of the report | The image is built (or taken; `dockerfile:` a folder holding a `Dockerfile`, or a Dockerfile itself, built with its folder as the context), `prepare:` runs here, then the `setup:` commands and the command run in the container (each only after the one before succeeded; `{project}` in them is the project's folder there, `/src/<its path from the workspace root>`) with the workspace at `/src`, the run's folder at `/check` and the `mounts:`. With `closure: true` nothing is mounted: the `path:` dependency closure (the files git does not ignore, with the repository and workspace markers) is archived here, copied in as `/packages.tar` and unpacked at `/src` before the command, the run's folder and the `mounts:` copied in with `docker cp`, `/check` copied back after the run; `os: windows` runs an amd64 container for Wine. An image built from the profile's `dockerfile:` (`testkit-<project>-<profile>`) is removed by its name after the run, passed or failed (never a prune or `-f`); its layers stay in the build cache, so the next run builds it quickly. An `image:` the profile names stays. With `reporter: json` the command prints a `dart test --reporter json` report on stdout: each of its tests is recorded (`all-skipped: fail` then judges them), and a failing command without a failing test fails as `platform > <os>` |

**A companion-app run's folder.** Each run writes into `logs:` (default
`testlog/families/companion_{profile}_{id}`), `{id}` being `run-id:` (default
`{date}`) or `--run-id`. The drive command may name `{file}`, `{base}` (the
file's name without `.dart`), `{out}` (the run's folder) and `{id}`. With
`drive-report:` the command writes its package:test JSON report to that file
(`--file-reporter json:{out}/{base}.result.json`) and testkit reads the
results from there: the file's log keeps the readable reporter's output. What a
stage prints is shown on the console as it ends (and kept in
`{out}/stage_<name>.log`). Each driven file's command runs with a temp folder
of its own (`TMPDIR`; `TEMP` and `TMP` on Windows), removed when the command
ends, also when the watchdog stops it: what `flutter test` leaves in the temp
folder does not pile up. Each
file's output goes to `{out}/<base>.log.txt`; a file the idle watchdog or the
wall-clock limit stops gets the line `== testkit: killed after <n>s without
output ==` (or `... in all ==`) at the end of its log, and `{out}/drives.json`
records every driven file after it ends: `file`, `base`, `exitCode`, `killed`
(`idle`, `timeout` or null), `seconds`, `passed`, `skipped`, `failed`. `--drive`
narrows the run to some of the files; one matching none fails it.

A companion-app stage's `skip:` is a D4rt eval callback, evaluated on the
process's one D4rt interpreter like `when:`: one warm interpreter serves every
callback of the run. A platform profile on a host without Docker is skipped
with the reason, like a profile with services.

---

## Other Languages

testkit tracks the tests of every project it can run, not only Dart and
Flutter packages: Go, Rust, Python, Java, Kotlin, Scala, JavaScript,
TypeScript, C and C++.
The tracking file, the result format, `:lastdiff`, `:status`, `:history`,
`:flaky`, `:trim` and `:reset` are the same; only how the tests run differs.

### Which runner

The runner of a project is the first that applies:

| # | Source | Runner | Report |
| --- | --- | --- | --- |
| 1 | `testkit:` section of `buildkit.yaml` | its `runner:` (a template, changed by the section's other keys), else its `command:`, else its [`each:`](#programs-run-one-by-one) | the template's, or its `report:` (default `testkit`), at `report-path:` or `{report}`; with `each:` each run's exit code |
| 2 | Dart or Flutter project with a `test/` folder | `dart test` / `flutter test` | package:test JSON |
| 3 | `test:` step of `buildkit.yaml` | the step's command(s) | testkit line protocol in `$TESTKIT_REPORT` |
| 4 | a [runner template](#runner-templates) whose `applies:` holds | the template's `command:` | the template's `report:` |

A Dart project without a `test/` folder has no runner of its own: its
families and testers run alone (a sample whose tests are its examples), and
with neither testkit says it found nothing to run.

### Programs run one by one

A project whose tests are programs run one by one — a script per test file, a
class with a `main`, a sample compiled and run — declares them with `each:` in
its `testkit:` section, in place of `runner:` and `command:`:

```yaml
testkit:
  build: make --no-print-directory unit-bins     # first; a failing build runs no test
  env: {PYTHONPATH: .}                            # for every run
  each:
    - files: tests/*_test.c                       # a glob or a list of globs
      command: ./build/{file-name}                # once per matching file
      name: '{file}'                              # the test's name (the default)
    - command: make --no-print-directory test     # once, without files:
      name: tests/conformance.c
```

- Each entry runs its `command:` once for every file its `files:` globs match
  (files only, relative to the project, sorted, each once), or once without
  `files:`; each run is one test, passed when it exits 0.
- `{file}` is the file's path relative to the project and `{file-name}` its
  name without the extension; in the command they are quoted for the shell.
  `name:` takes the same placeholders and defaults to `{file}`; an entry
  without `files:` needs one. Write a command or name holding `{file}` in
  block style or quoted: YAML reads `{` in a flow mapping as a mapping.
- A glob that matches no file fails the run, as a failing `build:` does.
- `each:` beside `runner:`, `command:`, `report:`, `report-path:`, `filter:`
  or `binaries:` is refused. The tests run in order and one at a time; a run
  with `each:` runs every test (`--failed` selects none by name).

### Custom testers

A project's tests may also come from external test programs: a conformance
runner, a golden-file check, a program of the project's own. Each is a
**custom tester** under `testkit: testers:` in `buildkit.yaml`. It runs after
the project's runner (above; a project without one runs only its testers), and
its tests are recorded in the same run, in the same tracking file and format
as the project's own: `:test`, `:lastdiff`, `:flaky` and the rest treat them
alike.

```yaml
tools:
  conformance: {entry: tool/conformance.dart}
testkit:
  testers:
    - name: conformance
      tool: conformance        # a program of tools:, compiled AOT by buildkit's cache
      args: ["{report}"]
    - name: golden
      command: sh tool/golden.sh   # or a shell command, run in the project folder
      report: tap                  # any report format above; default testkit
```

- A tester names a program of the project's `tools:` (`tool:`, with `args:`),
  compiled AOT on first use into the workspace folder's
  `.dart_tool/buildkit/tools/` as `buildkit :tool` does, a shell `command:`,
  or programs run one by one: `each:` with its `build:` and `env:`, as in
  [Programs run one by one](#programs-run-one-by-one), each run one test by
  its exit code — the samples of a package whose own tests run with
  `dart test`, `go test` or `cargo test`:

  ```yaml
  testkit:
    testers:
      - name: samples
        each:
          - files: example/[abc]_*.dart
            command: dart run {file}
  ```

- A `tool:` or `command:` tester reports in a format testkit reads
  (`report:`, default testkit's line protocol: one JSON object per line in the
  file `$TESTKIT_REPORT` names;
  `{report}` in its command or arguments is that path), at `report-path:` when
  it writes elsewhere.
- A test a tester reports under a name the run already has is recorded as
  `<tester> > <name>`. A run with testers runs every test (`--failed` selects
  none by name).
- The project's runner keeps its own output in `testlog/` (`last_testrun.json`
  for `dart test`); each tester's output is kept as
  `testlog/last_tester_<name>.txt`.

testkit's built-in templates, tried in this order after the project's and the
workspace's own:

| Template | Applies to | Command | Report | Selects by name |
| --- | --- | --- | --- | --- |
| `npm-test-jest` | TypeScript or JavaScript whose `test` script runs jest | `npm test -- --json --outputFile={report}` | `jest-json` | `-t '(<names>)$'` |
| `jest` | TypeScript (ts-jest, babel) or JavaScript with jest in `package.json` | `npx jest --json --outputFile={report}` | `jest-json` | `-t '(<names>)$'` |
| `vitest` | TypeScript or JavaScript with vitest | `npx vitest run --reporter=junit --outputFile={report}` | `junit` | `-t '(<titles>)$'` |
| `mocha` | TypeScript or JavaScript with mocha | `npx mocha --reporter json --reporter-option output={report}` | `mocha-json` | `--grep '(<names>)$'` |
| `ava` | TypeScript or JavaScript with ava | `npx ava --tap` | `tap` on the output | `--match '<name>'` per test |
| `jasmine` | TypeScript or JavaScript with jasmine-reporters | `npx jasmine` with jasmine-reporters' JUnit reporter (`--reporter`) | `junit`, `junitresults.xml` | no (see below) |
| `node-test` | JavaScript | `node --test --test-reporter=junit --test-reporter-destination={report}` | `junit` | `--test-name-pattern '(<names>)$'` |
| `node-tsx` | TypeScript with tsx | `node --import tsx --test ... '**/*.{test,spec}.ts'` | `junit` | `--test-name-pattern '(<names>)$'` |
| `node-ts-node` | TypeScript with ts-node | `node --require ts-node/register --test ... '**/*.{test,spec}.ts'` | `junit` | `--test-name-pattern '(<names>)$'` |
| `pytest` | Python marked by pytest: `pytest.ini`, a `conftest.py` (top, `tests/`, `test/`), pytest in `pyproject.toml` / `Pipfile` / a `requirements*.txt`, `[tool:pytest]` in `setup.cfg`, `[pytest]` in `tox.ini` | `{python} -m pytest -q --continue-on-collection-errors --junitxml={report}` | `junit` | `-k '<a> or <b>'` (a parametrized test by its function) |
| `pytest-doctest` | picked by name | `pytest` with `--doctest-modules` | `junit` | as `pytest` |
| `nose2` | Python with `nose2.cfg` / `unittest.cfg`, or nose2 in `pyproject.toml` / `setup.cfg` / a `requirements*.txt` | `{python} -m nose2 --plugin nose2.plugins.junitxml --junit-xml --junit-xml-path {report}` | `junit` | the dotted names (`module.Class.method`) |
| `tox` | Python whose `tox.ini` hands `{posargs}` on | `tox -q -- --continue-on-collection-errors --junitxml={report}` | `junit` | as `pytest` |
| `nox` | Python whose `noxfile.py` uses `posargs` | `nox -- --continue-on-collection-errors --junitxml={report}` | `junit` | as `pytest` |
| `unittest` | any other Python project | `{python} {script:unittest} {report}`: testkit's own unittest runner | `testkit` | `-k '*module.Class.method'` per test |
| `unittest-doctest` | picked by name | `unittest` with the doctests of the project's modules | `testkit` | as `unittest` |
| `junit-console` | Java with `lib/junit-platform-console-standalone*.jar`: a project javac builds | javac into `testlog/classes`, then the JUnit Platform Console Standalone (`--scan-class-path`, `--reports-dir`) | `junit`, `testlog/junit-platform/TEST-*.xml` | no |
| `testng` | Java with `lib/testng*.jar` and a `testng.xml` suite | javac into `testlog/classes`, then `org.testng.TestNG testng.xml` | `testng`, `testlog/testng/testng-results.xml` | no |
| `maven-verify` | Java whose `pom.xml` or a module's names `maven-failsafe-plugin` | `mvn -B verify -Dmaven.test.failure.ignore=true` | `junit`, `**/target/{surefire,failsafe}-reports/TEST-*.xml` | `-Dtest=<Class#method,...>`, `-Dit.test=` the same |
| `maven` | Java with a `pom.xml` | `mvn -B test -Dmaven.test.failure.ignore=true` | `junit`, `**/target/surefire-reports/TEST-*.xml` | `-Dtest=<Class#method,...>` (a parametrized test by its method) |
| `gradle` | Java or Kotlin with `build.gradle(.kts)` or `settings.gradle(.kts)` | `{gradle} testkitTests --init-script {script:gradle-testkit}` | `junit`, `**/build/test-results/**/*.xml` | `-Ptestkit.tests=<Class.method\|...>` |
| `sbt2` | Scala whose `project/build.properties` names sbt 2 | `sbt -batch testFull` | `junit`, `**/target/**/test-reports/TEST-*.xml` | no |
| `sbt` | Scala (`build.sbt`) | `sbt -batch test` | `junit`, `**/target/**/test-reports/TEST-*.xml` | no |
| `ginkgo` | Go whose `go.mod` requires `github.com/onsi/ginkgo/v2` | `{go-tool:ginkgo} -r --keep-going --junit-report={report}` | `junit` | no (see below) |
| `gotestsum` | Go with gotestsum as a module tool (`tool` in `go.mod`), or named in a `Makefile`, `Taskfile.yml` or `justfile` | `{go-tool:gotestsum} --junitfile {report} -- ./...` | `junit` | as `go-test` |
| `go-test` | Go | `go test -json ./...` | `go-json` on the output | `-run '^(<names>)$'` (a subtest by its test) |
| `cargo-nextest` | Rust with `.config/nextest.toml` | `cargo nextest run {cargo-workspace} --no-fail-fast` with the JUnit profile of a bundled tool config | `junit`, `target/nextest/testkit/junit.xml` | `-- --exact <name> <name>` |
| `cargo-test-json` | Rust on a nightly toolchain (`rust-toolchain` / `rust-toolchain.toml` names `nightly`) | `cargo test {cargo-workspace} --no-fail-fast -- -Z unstable-options --format json` | `libtest-json` on the output | `--exact <name> <name>` |
| `cargo-test` | Rust | `cargo test {cargo-workspace} --no-fail-fast` | `libtest` text on the output | `-- --exact <name> <name>` |
| `bazel` | C / C++ with `MODULE.bazel`, `WORKSPACE.bazel` or `WORKSPACE` | `bazel test //... --keep_going` | `junit`, `bazel-testlogs/**/test.xml` | no |
| `meson` | C / C++ with a `meson.build` that declares the `project(...)` | `meson setup --reconfigure build && meson test -C build` | `junit`, `build/meson-logs/testlog.junit.xml` | no |
| `ceedling` | C / C++ whose `project.yml` enables Ceedling's JUnit report (`junit_tests_report`, `report_tests_log_factory`) | `ceedling test:all` | `junit`, `build/artifacts/test/{report,junit_tests_report}.xml` | no |
| `ctest-gtest` | C / C++ with CTest (`enable_testing()` / `include(CTest)` in `CMakeLists.txt`) and GoogleTest in a `CMakeLists.txt` | build with CMake, then `ctest --test-dir build` with `GTEST_OUTPUT=xml:{report-dir}/` | `junit`, a report per GoogleTest program | no |
| `ctest` | C / C++ with CTest | `cmake -S . -B build && cmake --build build && ctest --test-dir build --output-junit {report}` | `junit` | `-R '^(<names>)$'` |
| `gtest` | a make project (`Makefile`) whose sources include `gtest/gtest.h` | `make`, then `{binary} --gtest_output=xml:{report}` for each test program | `junit` | `--gtest_filter=<Suite.Test>:...` |
| `catch2` | a make project including Catch2 (`catch2/...`, `catch.hpp`) | `make`, then `{binary} --reporter junit --out {report}` | `junit` | the test cases, comma-separated |
| `doctest` | a make project including `doctest.h` | `make`, then `{binary} --reporters=junit --out={report}` | `junit` | `--test-case=<a>,<b>` |
| `boost-test` | a make project including `boost/test/...` | `make`, then `{binary} --log_format=JUNIT --log_level=all --log_sink={report} --report_level=no` | `junit` | no (see below) |
| `cppunit` | a make project including `cppunit/...` | `make`, then `{binary}` | `cppunit`, from `$TESTKIT_REPORT` or the output | no |
| `cmocka` | a make project including `cmocka.h` | `make`, then `{binary}` with `CMOCKA_MESSAGE_OUTPUT=xml`, `CMOCKA_XML_FILE={report-dir}/{binary-name}-%g.xml` | `junit` | no |
| `check` | a make project including `check.h` | `make`, then `{binary}` with `CK_XML_LOG_FILE_NAME={report}` | `check` | no |
| `unity` | a make project including `unity.h` | `make`, then `{binary}` | `unity` on the output | no |
| `libtap` | a make project including `tap.h` | `make`, then `{binary}` | `tap` on the output | no |
| `npm-test` | TypeScript or JavaScript with a `test` script of another runner | `npm install` when `node_modules` is missing, then `npm test` | `exit-code`: one result named `npm test` | no |
| `make-test` | C / C++ whose `Makefile` has a `test` target | `make test` | `exit-code`: one result named `make test` | no |

`npm-test` and `make-test` are the fallbacks: a project whose tests none of
the runners above read still has its test command run and recorded, as one
result. A TypeScript or JavaScript project without a `test` script and a C or
C++ project without CTest, a `test` target or one of these frameworks has no
built-in template: such a project needs a `test:` step, a `testkit:` section
or a template of its own, and testkit says so.

Notes on the JavaScript / TypeScript runners (checked with vitest 5.1, mocha
12.0, ava 8.4, jasmine 7.0 with jasmine-reporters 2.5, jest 30.5, node 22):

- **jest** reads its configuration itself, so TypeScript through ts-jest or
  babel needs nothing more. When the `test` script runs jest, `npm test`
  runs it, with the project's own flags and configuration.
- **vitest** names a test `math > adds`; testkit records that name, and the
  filter selects by the title after the last ` > `.
- **jasmine** needs `jasmine-reporters` in `devDependencies`: the template
  hands jasmine's `--reporter` a one-line bundled module
  (`{script:jasmine-junit}`) that gives it jasmine-reporters' JUnit reporter, which writes `junitresults.xml` (no helper file needed). It
  selects no single tests: jasmine-reporters writes the specs `--filter`
  excludes as passing testcases, so a filtered run would record tests that did
  not run as passed.
- **node-tsx / node-ts-node** run every `*.test.ts` / `*.spec.ts` outside
  `node_modules`. ts-node 10 needs TypeScript 5 (not the native TypeScript 7).
  For tests compiled to JavaScript first, a project names a template of its
  own, e.g. `command: npx tsc && node --test --test-reporter=junit
  --test-reporter-destination={report} 'dist/**/*.test.js'`.

Notes on the Go and Rust runners (checked with Go 1.26, gotestsum 1.13,
ginkgo 2.34, cargo 1.96 and cargo-nextest 0.9):

- **Module tools.** `{go-tool:<name>}` runs `go tool <name>` when the
  project's `go.mod` declares the tool (Go 1.24+: `tool <path>`, or the path
  in a `tool ( ... )` block), else `<name>` from the PATH. A gotestsum or
  ginkgo that is only required is not run with `go tool`.
- **gotestsum** writes a JUnit report: one entry per test and subtest,
  grouped by package. A package that does not build is a failing `TestMain`
  in its package (`go test -json` reports it as a file that failed to load).
- **ginkgo** runs every suite under the project (`-r`) into one JUnit
  report; a spec is named as ginkgo names it, `[It] Book with pages counts
  them`, grouped by its suite. Pending and skipped specs are skipped. It
  selects no single specs: ginkgo writes the specs `--focus` leaves out as
  skipped, so a filtered run would record specs that did not run.
- **Build tags and the race detector** go into the command of the template
  a project names; its report and filter stay:

  ```yaml
  testkit:
    runner: go-test
    command: go test -json -race -tags integration ./...
  ```

- **A Cargo workspace.** `{cargo-workspace}` is `--workspace` when the
  project's `Cargo.toml` declares a workspace (`[workspace]` or a
  `[workspace.<key>]` table), so every member runs, also when the root is a
  package of its own; a single crate or a member runs only itself. When
  binaries of several crates have the same name in cargo's output
  (`unittests src/lib.rs`), each group gets the binary's name after it:
  `unittests src/lib.rs (alpha)`.
- **cargo-nextest** writes its JUnit report with the `testkit` profile of
  the tool config testkit bundles (`{script:nextest-testkit}`, written to
  `testlog/`); the profile is based on the project's `default` profile, so
  the project's own settings hold. Its JUnit report leaves ignored tests out
  and nextest runs no doc tests. The report is under the project's
  `target/`: a project that sets another target directory names
  `report-path:`. nextest's `--message-format libtest-json` (with
  `NEXTEST_EXPERIMENTAL_LIBTEST_JSON=1`) is read by `report: libtest-json`
  too, each test grouped by its binary (`alpha::api`).
- **libtest's JSON** (`cargo-test-json`) needs a nightly toolchain:
  `-Z unstable-options` is refused on stable. Its filter goes after the
  command's own `--`.

Notes on the C and C++ runners (checked with CMake 4.2, Meson 1.12, Bazel
8.4, Ceedling 0.31, GoogleTest 1.17, Catch2 3.8, doctest 2.4, Boost.Test
1.92, CppUnit 1.15, CMocka 1.1, Check 0.15, Unity 2.6 and libtap):

- **A project, not a script.** testkit visits a C or C++ project marked by a
  `Makefile`, `CMakeLists.txt`, a `meson.build` with `project(...)`, a Bazel
  workspace file or a Ceedling `project.yml` (with its `:project:` section)
  beside its sources.
- **Build systems that run the tests.** Bazel, Meson, Ceedling and CTest
  build what they test and write a JUnit report. Bazel's and Meson's are per
  test case for GoogleTest programs (Meson's `protocol: 'gtest'`) and TAP
  ones (`protocol: 'tap'`, named `1 - adds`), else per test. CTest's is per
  CTest test: per test case when the project registers its cases
  (`gtest_discover_tests`, `catch_discover_tests`, `doctest_discover_tests`),
  else per program. With GoogleTest in the project, `ctest-gtest` has every
  GoogleTest program write its own report into `{report-dir}`, so a program
  CTest runs as one test is recorded per test case.
- **Test programs of a make project.** The framework templates run `make`
  (`build:`), then every test program: an executable whose name holds
  `test` (`binaries: ['**/*[Tt]est*']`), no script, outside `testlog/`. A
  project whose tests are built or named otherwise names the template and
  sets `binaries:` and `build:` (also for a CMake build without CTest):

  ```yaml
  testkit:
    runner: gtest
    build: cmake -S . -B build && cmake --build build --target unit_tests
    binaries: build/unit_tests
  ```

- **One report per program.** Each program writes its own report
  (`testlog/reports/<path>.<ext>`); a report on the output is read per
  program, its tests grouped by the program when the framework does not
  group them (libtap).
- **Through the environment.** CMocka, Check and GoogleTest under CTest take
  their report file from environment variables (`env:` and `cmake -E env`),
  which work on Windows too.
- **CppUnit** has no runner of its own: the project's test program writes
  `XmlOutputter`'s report, to the file `$TESTKIT_REPORT` names or to its
  output.
- **Selecting tests.** `--failed` / `--mismatched` hand CTest its test names
  (`-R`), GoogleTest `Suite.Test` names, Catch2 its test cases (a failed
  section runs its case) and doctest its test cases. Boost.Test reports the
  cases `--run_test` leaves out as skipped, so a filtered run would record
  tests that did not run: it selects none, nor do the others.

Notes on the JVM runners (checked with Maven 3.8 (surefire and failsafe 3.5),
Gradle 9.9, sbt 2.1, JUnit 5.11, kotest 5.9, ScalaTest 3.2, TestNG 7.10 and
the JUnit Platform Console Standalone 1.11, on Java 17):

- **Multi-module projects.** The report path is a glob over the whole tree,
  so every module of a Maven reactor, every subproject of a Gradle build and
  every sbt subproject is read. A failing test does not stop the build:
  Maven runs with `-Dmaven.test.failure.ignore=true`, and Gradle's init
  script sets `ignoreFailures` on every test task.
- **Every Gradle test task.** `{script:gradle-testkit}` is an init script
  testkit bundles (written to `testlog/testkit_gradle-testkit.gradle`): it
  adds a `testkitTests` task that depends on every `Test` task of every
  project (`test`, `integrationTest`, ...), and reads the names to run from
  `-Ptestkit.tests`. A name with a space (a kotest test, a JUnit
  `@DisplayName`) cannot be handed to Gradle's filter, so it selects its
  whole class. `{gradle}` is the nearest Gradle wrapper at or above the
  project (`./gradlew`, `../gradlew`, `gradlew.bat` on Windows), else
  `gradle`.
- **Integration tests on Maven.** A project that uses the failsafe plugin
  (in its `pom.xml` or a module's one level down) runs `mvn verify`, which
  runs surefire's unit tests and failsafe's integration tests; others run
  `mvn test`.
- **Kotlin** runs through Gradle like Java (JUnit 5, kotest): kotest's test
  names are recorded as they are written.
- **Scala** runs through sbt, which writes JUnit XML under
  `target/**/test-reports/`. sbt 2's `test` only runs the tests whose inputs
  changed, so an sbt 2 build runs `testFull`. sbt selects no single tests.
- **TestNG.** Under Maven or Gradle TestNG tests are in the JUnit XML the
  build writes. A project that runs TestNG itself is read from TestNG's own
  `testng-results.xml` (`report: testng`): one entry per test method,
  configuration methods (`@BeforeMethod`, ...) left out, the runs of a data
  provider numbered `name[0]`, `name[1]`.
- **A project without a build tool** (javac only) runs `junit-console` or
  `testng` when the jar is in its `lib/`: testkit compiles every `.java`
  file outside `testlog/`, `target/` and `build/` with `lib/*` on the class
  path into `testlog/classes` and runs the tests from there. testkit visits
  only projects with a Java nature, which a `pom.xml` or a Gradle build file
  gives; a project that tests through its own script (the SOM Java runtime)
  keeps its `test:` step. Neither selects single tests: the console cannot
  combine a method selection with its class-path scan, and TestNG runs its
  suite file.

Notes on the Python runners (checked with Python 3.9 and 3.11, pytest 8.4, nose2
0.16, tox 4.30, nox 2026.4, uv 0.13, Poetry):

- **The project's own environment.** `{python}` in a command is the
  project's Python: `uv run python` with a `uv.lock`, `poetry run python`
  with a `poetry.lock`, `pipenv run python` with a `Pipfile.lock`, the
  interpreter of a virtual environment in `.venv`, `venv` or `env`, else
  `python3`. A `--dry-run` shows the command with it filled in.
- **Without pytest.** A Python project pytest does not mark runs `unittest`:
  testkit's own runner (standard library only, Python 3.7+), handed to the
  command as `{script:unittest}`, discovers the `test*.py` modules and writes
  one line per test case. An error fails a test, an expected failure passes,
  an unexpected success fails, and a test module that does not import is
  recorded as `<module> (failed to load)`.
- **Doctests** run with `runner: pytest-doctest` (pytest's
  `--doctest-modules`) or `runner: unittest-doctest`, which adds the doctests
  of every module of the project (folders with `__init__.py`, outside hidden
  folders and virtual environments; test modules are left to discovery).
- **A test module that does not import** stops a pytest session; the pytest,
  tox and nox templates pass `--continue-on-collection-errors`, so it is
  recorded as a failure and the other tests run.
- **tox and nox** hand what follows `--` to the session's pytest only when
  `tox.ini` passes `{posargs}` / the `noxfile.py` passes `session.posargs`;
  the templates apply only then.

A `--dry-run` names the runner each project gets, with the template and where
it is defined:

```text
>>> py
  -> :baseline [DRY RUN] Would run uv run pytest -q --junitxml={report} [runner pytest-uv, buildkit_master.yaml] ...
```

```yaml
# buildkit.yaml — CTest in another build folder
testkit:
  runner: ctest
  command: ctest --test-dir out --output-junit {report}
```

`{report}` is replaced by the (quoted) path of the report file testkit hands
the command, `testlog/last_testrun_report.<xml|json|jsonl>`; the same path is
in the environment as `TESTKIT_REPORT`. A report file left by an earlier run is
deleted first, so a run that writes none records nothing. `--test-args` are
appended to the command.

### Runner templates

A template describes a runner by configuration: its command, its report, how
it selects tests by name and when it applies. Besides the built-ins above, the
workspace has its own under `testkit: runners:` in `buildkit_master.yaml`, and
a project under `testkit: runners:` in its `buildkit.yaml`:

```yaml
# buildkit_master.yaml
testkit:
  runners:
    pytest-uv:                         # a new template
      command: uv run pytest -q --junitxml={report}
      report: junit
      filter: {args: [-k, "{names}"], join: " or ", regex: false, cut: "["}
      applies: {nature: python, files: [uv.lock]}
    ctest-presets:
      command: cmake --workflow --preset ci && ctest --preset ci --output-junit {report}
      report: junit
      applies: {nature: [c, cpp], files: [CMakePresets.json]}
    go-test:                           # changes the built-in
      command: go test -json -race ./...
```

| Key | Meaning |
| --- | --- |
| `command` | The shell command, run in the project; `{report}` is the report file's path, `{python}` the project's Python (its environment, see above), `{gradle}` the nearest Gradle wrapper, else `gradle`, `{go-tool:<name>}` the module's Go tool (`go tool <name>`) when `go.mod` declares it, else `<name>`, `{cargo-workspace}` `--workspace` for a Cargo workspace, else nothing, `{report-dir}` an empty folder for report files (`testlog/reports/`), `{binary}` / `{binary-name}` the test program's path and name (with `binaries:`), `{script:<name>}` the path of a script testkit bundles (`unittest`, `jasmine-junit`, `gradle-testkit`, `nextest-testkit`), written to `testlog/` first. |
| `report` | `testkit`, `junit`, `go-json`, `libtest`, `libtest-json` (libtest's JSON events on the output), `jest-json`, `mocha-json`, `testng` (TestNG's `testng-results.xml`), `cppunit` (CppUnit's `XmlOutputter` report, from the file or the output), `check` (Check's XML log), `unity` (Unity's output), `exit-code` (no report: the command's exit code is one result, named after the command) or `tap` (default `testkit`). A `tap` report is read from the report file when the command wrote one (`{report}` or `report-path:`), else from its output. |
| `report-path` | Where the report lands, relative to the project (a glob for several files), when not at `{report}`. |
| `binaries` | Test programs, a glob or a list of them: the command runs once for each executable file they match (no script, outside `testlog/`), with `{binary}` its path, `{binary-name}` its name and `{report}` a report file of its own in `testlog/reports/`; without `report-path:` every file there is read. |
| `build` | A command run once before the tests, which builds them; a failing build stops the run with its output. |
| `env` | Environment variables for the command (a map); `{report}`, `{report-dir}`, `{binary}` and `{binary-name}` are replaced in the values. |
| `filter` | How it selects tests by name, for `--failed` / `--mismatched`: `args` appended to the command, where `{names}` in an argument is every selected name joined with `join` (default `\|`) and an argument that is exactly `{name}` becomes one argument per name; `regex` (default true) escapes each name as a regular expression; `cut` cuts each name at the first occurrence of a text (`/`, `[`); `tail` keeps what follows the last occurrence of a text (` > `); `each` is a list of arguments repeated once per name, `{name}` replaced (`[--match, "{name}"]`), after `args` (either may be left out); `qualify` hands each name with its group before it, joined by a text (`.`: `tests.test_calc.TestCalc.test_adds`), for a runner that selects by qualified name. Without `filter` every test runs. |
| `applies` | When it is detected: every condition given holds. `nature` (one or a list of `typescript`, `javascript`, `python`, `java`, `scala`, `go`, `rust`, `cpp`, `c`), `files` (one of these files or globs exists), `contains` (each file exists and matches its regular expression; a glob as the file: one of its matches), `dependency` (`package.json` names one of them), `scripts` (each named `package.json` script exists and matches its regular expression, `{test: jest}`), `any` (a list of such condition sets, one of which holds besides the others). Without `applies` a template only runs when a project names it. |

**Which template.** A project names one with `runner:`; the section's
`command:`, `report:`, `report-path:`, `filter:`, `binaries:`, `build:` and
`env:` then change it for that project:

```yaml
# buildkit.yaml
testkit:
  runner: pytest
  command: uv run pytest -q --junitxml={report}   # filter and report stay pytest's
```

Without `runner:` (and without `command:`), testkit tries the templates in
this order and takes the first whose `applies:` holds: the project's own
`runners:`, the workspace's, then the built-ins in the order of the table
above. A template named like one further down replaces it in its place and
takes every key it leaves out from it, so the workspace's `go-test` above
keeps the built-in's report and filter. A template that is not well-formed (an
unknown report or nature, a filter without `{names}` / `{name}`, an
`applies:` without a condition) stops the project's run with the reason.

### The line protocol

A project that tests through its own script (the SOM runtimes'
`run_tests.sh`) writes one line per test to the file `$TESTKIT_REPORT` names:

```json
{"test": "tests/parser_test.py", "result": "ok"}
{"test": "examples/a_typed_access.py", "result": "fail", "group": "samples"}
```

| Field | Meaning |
| --- | --- |
| `test` | The test's name: its key in the tracking file. An `ID: description` name is read like a Dart test name. |
| `result` | `ok` (or `pass`), `skip`, anything else is a failure. |
| `suite`, `group` | Optional: the file and the group (`Groups` column; the suite when no group is given). |

A line that is not such an object is ignored, so the script may write nothing
else there. In bash:

```bash
tk_result() { # <test name> <exit code>
  if [ -n "${TESTKIT_REPORT:-}" ]; then
    local result=ok
    [ "$2" -eq 0 ] || result=fail
    printf '{"test":"%s","result":"%s"}\n' "$1" "$result" >>"$TESTKIT_REPORT"
  fi
}
python3 tests/parser_test.py; tk_result tests/parser_test.py $?
```

### TAP

`report: tap` reads TAP (the Test Anything Protocol, versions 12 to 14), which
`node --test --test-reporter=tap`, bats (`--tap`, `--formatter tap13`), ava
`--tap`, prove, tape and C TAP harnesses (libtap) write:

```yaml
# buildkit_master.yaml
testkit:
  runners:
    bats:
      command: bats --tap test/
      report: tap
      filter: {args: [--filter, "^({names})$"]}
      applies: {files: [test/*.bats]}
```

- Each test point (`ok` / `not ok` and its description) is one result; a point
  without a description is named by its number (`test 3`). `\#` in a
  description is a `#`.
- `# SKIP` (any case) skips the test, also on a `not ok` line (bats' TAP 13).
  `# TODO`: a failing test is an expected failure and recorded as skipped, a
  passing one as passed.
- Subtests (indented, often after `# Subtest: <name>`) are grouped by the test
  point that closes them, `math > nested` for a nested suite; that point is a
  group, not a test, and is recorded only when it failed although none of its
  subtests did (a failing hook).
- YAML diagnostic blocks (`---` ... `...`) and other comments are skipped.
- `Bail out!` and a plan (`1..N`) that does not match the number of test
  points at its level make the run incomplete, as a test file that does not
  load does.

### What is recorded

- **Names.** A test is keyed by its name as the runner reports it (`TestParse/empty`,
  `parser::tests::empty`, `test_empty`). A name reported in two groups
  (the same test name in two packages, classes or files) is written
  `<group> > <name>` for each, so the two stay apart. A test reported twice in
  one group (a retry) is recorded once, with its last result.
- **Groups.** The package (Go), the test binary (Rust: `unittests src/lib.rs`,
  `tests/api.rs`, `doc-tests <crate>`), the class (`classname` in JUnit
  reports; the `<testsuite>` names for `node --test`, whose classname is the
  constant `test`), the describe blocks (jest).
- **Load failures.** A Go package whose build failed and a jest test file that
  failed before any test ran are load failures, as a Dart test file that does
  not load: the run is incomplete, `:baseline` writes nothing and `:test`
  records what ran and fails.
- **Exit code.** A run whose command exits with an error although no reported
  test failed (a script whose build step failed before its tests reported) is
  incomplete in the same way.
- **No test.** A run that reports no test records nothing; the message quotes
  the last lines of the runner's output.
- **Selection.** `--failed` and `--mismatched` select single tests by name
  with `dart test` and with every template that declares a `filter:`; the
  name handed over is the test's name without the `<group> >` prefix (and its trailing space) a name
  reported twice is written with. A runner without a filter runs every test
  (and says so), and all its results are recorded.
