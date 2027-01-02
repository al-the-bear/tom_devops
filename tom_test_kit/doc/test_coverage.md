# Tom Test Kit — Test Coverage

This document maps every testkit feature area to its test file, test count, and
regression handle (test-ID prefix), and enumerates every individual test as an
`ID / Feature / Status / How to Test` row per area, so critical flows have clear
coverage and stable regression checks. It mirrors the coverage documents for
[buildkit](../../../basics/tom_build_kit/doc/test_coverage.md) and
[tom_build_base](../../../basics/tom_build_base/doc/test_coverage.md).

## Status Legend

- ✅ Test implemented and passing
- ⬜ Test not yet implemented

## How to run

```bash
cd tom_ai/devops/tom_test_kit
dart test          # full suite (authoritative)
testkit :test      # tracked run against the latest baseline
```

The authoritative total (**359 passing**, 2026-12-17) is the count reported by
`dart test`; the table counts the areas listed (344). Per-file counts are the tests executed from each suite; test IDs
follow the `TK-<AREA>-<n>` convention (e.g. `TK-MDT-1`), which is the stable
handle for regression tracking.

---

## Overview

| # | Feature Area | Tests | Status | Test File | ID Prefix |
| --- | --- | --- | --- | --- | --- |
| 1 | [Test entry model](#1-test-entry-model) | 10 | 10✅ | `model/test_entry_test.dart` | `TK-ENT` |
| 2 | [Test run model](#2-test-run-model) | 14 | 14✅ | `model/test_run_test.dart` | `TK-RUN` |
| 3 | [Tracking file model](#3-tracking-file-model) | 9 | 9✅ | `model/tracking_file_test.dart` | `TK-TRK` |
| 4 | [Dart test-output parser](#4-dart-test-output-parser) | 28 | 28✅ | `parser/dart_test_parser_test.dart` | `TK-DTP` |
| 5 | [Test-description parser](#5-test-description-parser) | 11 | 11✅ | `parser/test_description_parser_test.dart` | `TK-TDP` |
| 6 | [`:basediff` command](#6-basediff-command) | 7 | 7✅ | `tracking/basediff_command_test.dart` | `TK-BDIF` |
| 7 | [`:crossref` command](#7-crossref-command) | 5 | 5✅ | `tracking/crossref_command_test.dart` | `TK-XREF` |
| 8 | [`:diff` command](#8-diff-command) | 6 | 6✅ | `tracking/diff_command_test.dart` | `TK-DIF` |
| 9 | [Diff helper](#9-diff-helper) | 10 | 10✅ | `tracking/diff_helper_test.dart` | `TK-DIFH` |
| 10 | [`:flaky` command](#10-flaky-command) | 6 | 6✅ | `tracking/flaky_command_test.dart` | `TK-FLKY` |
| 11 | [`:history` command](#11-history-command) | 7 | 7✅ | `tracking/history_command_test.dart` | `TK-HIST` |
| 12 | [`:lastdiff` command](#12-lastdiff-command) | 5 | 5✅ | `tracking/lastdiff_command_test.dart` | `TK-LDIF` |
| 13 | [`:reset` command](#13-reset-command) | 6 | 6✅ | `tracking/reset_command_test.dart` | `TK-RST` |
| 14 | [`:runs` command](#14-runs-command) | 5 | 5✅ | `tracking/runs_command_test.dart` | `TK-RUNS` |
| 15 | [`:status` command](#15-status-command) | 5 | 5✅ | `tracking/status_command_test.dart` | `TK-STAT` |
| 16 | [`:test` and `:baseline` commands](#16-test-and-baseline-commands) | 21 | 21✅ | `tracking/test_command_test.dart` | `TK-TST` |
| 17 | [`:trim` command](#17-trim-command) | 8 | 8✅ | `tracking/trim_command_test.dart` | `TK-TRIM` |
| 18 | [File helpers](#18-file-helpers) | 5 | 5✅ | `util/file_helpers_test.dart` | `TK-FIL` |
| 19 | [Format helpers](#19-format-helpers) | 7 | 7✅ | `util/format_helpers_test.dart` | `TK-FMT` |
| 20 | [Markdown table parser](#20-markdown-table-parser) | 21 | 21✅ | `util/markdown_table_test.dart` | `TK-MDT` |
| 21 | [Output formatter](#21-output-formatter) | 15 | 15✅ | `util/output_formatter_test.dart` | `TK-OFMT` |
| 22 | [v2 CLI tool wiring](#22-v2-cli-tool-wiring) | 3 | 3✅ | `v2/testkit_tool_test.dart` | `TK-CLI` |
| 23 | [Test runner](#23-test-runner) | 7 | 7✅ | `util/test_runner_test.dart` | `TK-TRN` |
| 24 | [Exit code](#16-test-and-baseline-commands) | 2 | 2✅ | `v2/exit_code_test.dart` | `TK-EXIT` |
| 25 | [`:fuzz` command](#25-fuzz-command) | 8 | 8✅ | `v2/fuzz_command_test.dart` | `TK-FUZ` |
| 26 | [`:mutations` command](#26-mutations-command) | 10 | 10✅ | `tracking/mutations_command_test.dart` | `TK-MUT` |
| 27 | [Line coverage](#27-line-coverage) | 6 | 6✅ | `tracking/coverage_test.dart` | `TK-COV` |
| 28 | [Workspace report](#28-workspace-report) | 6 | 6✅ | `tracking/report_test.dart` | `TK-REP` |
| 29 | [Project test runner](#29-project-test-runner) | 15 | 15✅ | `runner/project_test_runner_test.dart` | `TK-PTR` |
| 30 | [Report readers](#30-report-readers) | 14 | 14✅ | `runner/report_parsers_test.dart` | `TK-RPT` |
| 31 | [Result collector](#31-result-collector) | 4 | 4✅ | `runner/result_collector_test.dart` | `TK-RCL` |
| 32 | [Runner templates](#32-runner-templates) | 15 | 15✅ | `runner/runner_templates_test.dart` | `TK-RT` |
| 33 | [`:test --baseline` from the command line](#33-test---baseline-from-the-command-line) | 5 | 5✅ | `v2/test_baseline_flag_test.dart` | `TK-BLF` |
| 34 | [Python runners](#34-python-runners) | 9 | 9✅ | `runner/python_runners_test.dart` | `TK-PY` |
| 35 | [JVM runners](#35-jvm-runners) | 6 | 6✅ | `runner/jvm_runners_test.dart` | `TK-JVM` |
| 36 | [Go and Rust runners](#36-go-and-rust-runners) | 6 | 6✅ | `runner/go_rust_runners_test.dart` | `TK-GR` |
| 37 | [C and C++ runners](#37-c-and-c-runners) | 7 | 7✅ | `runner/c_cpp_runners_test.dart` | `TK-CC` |
| 38 | [Coverage gate](#38-coverage-gate) | 13 | 13✅ | `coverage_gate/coverage_gate_test.dart` | `TK-CGT` |
| 39 | [Custom testers](#39-custom-testers) | 4 | 4✅ | `runner/custom_tester_test.dart` | `TK-CT` |
| 40 | [Run records](#40-run-records) | 2 | 2✅ | `tracking/run_recording_test.dart` | `TK-RRC` |
| 41 | [Test profiles](#41-test-profiles) | 9 | 9✅ | `profiles/test_profiles_test.dart` | `TK-TPF` |
| 42 | [Programs run one by one](#42-programs-run-one-by-one) | 5 | 5✅ | `runner/each_file_runner_test.dart` | `TK-EF` |
| — | **Total** | **367** | **367✅** | | |

---

## 1. Test entry model

**Test file:** `test/model/test_entry_test.dart` — **ID prefix `TK-ENT`**

Covers the `TestEntry` value object: construction, result parsing
(`OK`/`X`/`-`/`--`), serialization round-trips, and equality.

**How to test:** `dart test test/model/test_entry_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-ENT-1 | should include ID and description when ID is present | ✅ | `dart test --name 'TK-ENT-1'` |
| TK-ENT-2 | should omit ID prefix when ID is null | ✅ | `dart test --name 'TK-ENT-2'` |
| TK-ENT-3 | should include creation date when present | ✅ | `dart test --name 'TK-ENT-3'` |
| TK-ENT-4 | should omit date when creationDate is null | ✅ | `dart test --name 'TK-ENT-4'` |
| TK-ENT-5 | should return creationDate when present | ✅ | `dart test --name 'TK-ENT-5'` |
| TK-ENT-6 | should return far-future date when creationDate is null | ✅ | `dart test --name 'TK-ENT-6'` |
| TK-ENT-7 | should default to OK | ✅ | `dart test --name 'TK-ENT-7'` |
| TK-ENT-8 | should store group path when provided | ✅ | `dart test --name 'TK-ENT-8'` |
| TK-ENT-9 | should include date and FAIL marker | ✅ | `dart test --name 'TK-ENT-9'` |
| TK-ENT-10 | should omit FAIL marker when expectation is OK | ✅ | `dart test --name 'TK-ENT-10'` |

## 2. Test run model

**Test file:** `test/model/test_run_test.dart` — **ID prefix `TK-RUN`**

Covers the `TestRun` aggregate: per-run pass/fail/skip tallies, timestamp
handling, and baseline-column association.

**How to test:** `dart test test/model/test_run_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RUN-1 | should have correct labels | ✅ | `dart test --name 'TK-RUN-1'` |
| TK-RUN-2 | should include Baseline prefix when isBaseline is true | ✅ | `dart test --name 'TK-RUN-2'` |
| TK-RUN-3 | should omit prefix when isBaseline is false | ✅ | `dart test --name 'TK-RUN-3'` |
| TK-RUN-4 | should store and retrieve a result | ✅ | `dart test --name 'TK-RUN-4'` |
| TK-RUN-5 | should return absent for unknown test | ✅ | `dart test --name 'TK-RUN-5'` |
| TK-RUN-6 | should accept pre-populated results map | ✅ | `dart test --name 'TK-RUN-6'` |
| TK-RUN-7 | regression (X/OK) should be highest priority | ✅ | `dart test --name 'TK-RUN-7'` |
| TK-RUN-8 | expected failure (X/X) should be priority 1 | ✅ | `dart test --name 'TK-RUN-8'` |
| TK-RUN-9 | progress (OK/X) should be priority 2 | ✅ | `dart test --name 'TK-RUN-9'` |
| TK-RUN-10 | healthy (OK/OK) should be priority 3 | ✅ | `dart test --name 'TK-RUN-10'` |
| TK-RUN-11 | skip should be priority 4 | ✅ | `dart test --name 'TK-RUN-11'` |
| TK-RUN-12 | absent should be priority 5 | ✅ | `dart test --name 'TK-RUN-12'` |
| TK-RUN-13 | should format as result/expectation | ✅ | `dart test --name 'TK-RUN-13'` |
| TK-RUN-14 | should compute sort priority from entry and result | ✅ | `dart test --name 'TK-RUN-14'` |

## 3. Tracking file model

**Test file:** `test/model/tracking_file_test.dart` — **ID prefix `TK-TRK`**

Covers the baseline CSV tracking-file model: adding result columns, header
formatting, and row ordering.

**How to test:** `dart test test/model/tracking_file_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TRK-1 | should create tracking file with entries and one run | ✅ | `dart test --name 'TK-TRK-1'` |
| TK-TRK-2 | should append a run and merge new entries | ✅ | `dart test --name 'TK-TRK-2'` |
| TK-TRK-3 | should mark missing tests as absent in new run | ✅ | `dart test --name 'TK-TRK-3'` |
| TK-TRK-4 | should sort regressions before healthy tests | ✅ | `dart test --name 'TK-TRK-4'` |
| TK-TRK-5 | should sort by creation date within same priority group | ✅ | `dart test --name 'TK-TRK-5'` |
| TK-TRK-6 | should write and reload a baseline tracking file | ✅ | `dart test --name 'TK-TRK-6'` |
| TK-TRK-7 | should preserve results across round-trip | ✅ | `dart test --name 'TK-TRK-7'` |
| TK-TRK-8 | should preserve multiple runs across round-trip | ✅ | `dart test --name 'TK-TRK-8'` |
| TK-TRK-9 | should return null for non-existent file | ✅ | `dart test --name 'TK-TRK-9'` |

## 4. Dart test-output parser

**Test file:** `test/parser/dart_test_parser_test.dart` — **ID prefix `TK-DTP`**

Parses `dart test` JSON output into `TestRun`/`TestEntry` models, including
passed/failed/skipped classification and description extraction — and tells
apart the ways a run can come back empty: a test file that failed to load (a
`LoadFailure`), a run that collected no test (`runProblem`), and a runner that
exited before reporting results (`describeRunnerExit`).

**How to test:** `dart test test/parser/dart_test_parser_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-DTP-1 | should parse a passing test from JSON events | ✅ | `dart test --name 'TK-DTP-1'` |
| TK-DTP-2 | should parse a failing test | ✅ | `dart test --name 'TK-DTP-2'` |
| TK-DTP-3 | should parse a skipped test | ✅ | `dart test --name 'TK-DTP-3'` |
| TK-DTP-4 | should skip "loading" tests | ✅ | `dart test --name 'TK-DTP-4'` |
| TK-DTP-5 | should skip hidden tests | ✅ | `dart test --name 'TK-DTP-5'` |
| TK-DTP-6 | should handle multiple tests mixed pass/fail | ✅ | `dart test --name 'TK-DTP-6'` |
| TK-DTP-7 | should skip non-JSON lines gracefully | ✅ | `dart test --name 'TK-DTP-7'` |
| TK-DTP-8 | should handle empty input | ✅ | `dart test --name 'TK-DTP-8'` |
| TK-DTP-9 | should extract single group and strip from name | ✅ | `dart test --name 'TK-DTP-9'` |
| TK-DTP-10 | should extract nested groups with > separator | ✅ | `dart test --name 'TK-DTP-10'` |
| TK-DTP-11 | should handle test with only root group (no groups) | ✅ | `dart test --name 'TK-DTP-11'` |
| TK-DTP-12 | runInShellForHost matches the host platform | ✅ | `dart test --name 'TK-DTP-12'` |
| TK-DTP-13 | buildLaunchError is clear and actionable | ✅ | `dart test --name 'TK-DTP-13'` |
| TK-DTP-14 | buildLaunchError mentions dart.bat on Windows | ✅ | `dart test --name 'TK-DTP-14'` |
| TK-DTP-15 | buildLaunchError names the flutter launcher | ✅ | `dart test --name 'TK-DTP-15'` |
| TK-DTP-16 | a test file that fails to load is a load failure, not a test and not nothing | ✅ | `dart test --name 'TK-DTP-16'` |
| TK-DTP-17 | a file that loaded records no load failure | ✅ | `dart test --name 'TK-DTP-17'` |
| TK-DTP-18 | a run whose tests all failed still has no problem — failing tests are results | ✅ | `dart test --name 'TK-DTP-18'` |
| TK-DTP-19 | zero tests because every file failed to load says so and names the file | ✅ | `dart test --name 'TK-DTP-19'` |
| TK-DTP-20 | zero tests with nothing failing to load is still a problem, not an empty success | ✅ | `dart test --name 'TK-DTP-20'` |
| TK-DTP-21 | one file failing to load while another runs names the missing file | ✅ | `dart test --name 'TK-DTP-21'` |
| TK-DTP-22 | exit code 79 is reported as "no tests matched", with the runner's own line | ✅ | `dart test --name 'TK-DTP-22'` |
| TK-DTP-23 | any other early exit carries its code and the text the runner printed on stdout and stderr | ✅ | `dart test --name 'TK-DTP-23'` |
| TK-DTP-24 | a line the runner printed on both stdout and stderr is reported once | ✅ | `dart test --name 'TK-DTP-24'` |
| TK-DTP-25 | two tests with the same name in different groups stay two tests, each keyed with its group | ✅ | `dart test --name 'TK-DTP-25'` |
| TK-DTP-26 | an event after output printed without a newline (`\r`, ESC [K, a partial `{"`) is still read | ✅ | `dart test --name 'TK-DTP-26'` |
| TK-DTP-27 | two tests with the same name in different files, without groups, stay two tests keyed with their files | ✅ | `dart test --name 'TK-DTP-27'` |
| TK-DTP-28 | recorded `dart test --reporter json` output with a print without a newline and same-named tests: every test has its result | ✅ | `dart test --name 'TK-DTP-28'` |

## 5. Test-description parser

**Test file:** `test/parser/test_description_parser_test.dart` — **ID prefix `TK-TDP`**

Parses the `ID: description [date] (result)` naming convention into structured
ID / description / date / result fields.

**How to test:** `dart test test/parser/test_description_parser_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TDP-1 | should extract ID before first colon | ✅ | `dart test --name 'TK-TDP-1'` |
| TK-TDP-2 | should extract creation date [YYYY-MM-DD HH:MM] | ✅ | `dart test --name 'TK-TDP-2'` |
| TK-TDP-3 | should extract FAIL expectation | ✅ | `dart test --name 'TK-TDP-3'` |
| TK-TDP-4 | should extract PASS expectation as OK | ✅ | `dart test --name 'TK-TDP-4'` |
| TK-TDP-5 | should default expectation to OK when absent | ✅ | `dart test --name 'TK-TDP-5'` |
| TK-TDP-6 | should parse full description with all components | ✅ | `dart test --name 'TK-TDP-6'` |
| TK-TDP-7 | should preserve fullDescription as-is | ✅ | `dart test --name 'TK-TDP-7'` |
| TK-TDP-8 | should handle description without any metadata | ✅ | `dart test --name 'TK-TDP-8'` |
| TK-TDP-9 | should store suite when provided | ✅ | `dart test --name 'TK-TDP-9'` |
| TK-TDP-10 | should handle ID-only description (no extra text) | ✅ | `dart test --name 'TK-TDP-10'` |
| TK-TDP-11 | reads issue-linked ids with every letter of the date code (äñößü, ÄÖÜ, Œœ) | ✅ | `dart test --name 'TK-TDP-11'` |

## 6. `:basediff` command

**Test file:** `test/tracking/basediff_command_test.dart` — **ID prefix `TK-BDIF`**

Diffs the current run against the chosen baseline; verifies regression / fix
detection and exit semantics.

**How to test:** `dart test test/tracking/basediff_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-BDIF-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-BDIF-1'` |
| TK-BDIF-2 | returns true for single-run file (no diff) | ✅ | `dart test --name 'TK-BDIF-2'` |
| TK-BDIF-3 | returns true for multi-run file with diffs | ✅ | `dart test --name 'TK-BDIF-3'` |
| TK-BDIF-4 | writes CSV diff output to file | ✅ | `dart test --name 'TK-BDIF-4'` |
| TK-BDIF-5 | writes Markdown diff output to file | ✅ | `dart test --name 'TK-BDIF-5'` |
| TK-BDIF-6 | report path without full flag writes markdown report | ✅ | `dart test --name 'TK-BDIF-6'` |
| TK-BDIF-7 | writes JSON diff output to file | ✅ | `dart test --name 'TK-BDIF-7'` |

## 7. `:crossref` command

**Test file:** `test/tracking/crossref_command_test.dart` — **ID prefix `TK-XREF`**

Cross-references test IDs against issue links.

**How to test:** `dart test test/tracking/crossref_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-XREF-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-XREF-1'` |
| TK-XREF-2 | returns true for tracking file without suite info | ✅ | `dart test --name 'TK-XREF-2'` |
| TK-XREF-3 | writes CSV cross-reference to file | ✅ | `dart test --name 'TK-XREF-3'` |
| TK-XREF-4 | returns true with verbose flag | ✅ | `dart test --name 'TK-XREF-4'` |
| TK-XREF-5 | writes JSON cross-reference to file | ✅ | `dart test --name 'TK-XREF-5'` |

## 8. `:diff` command

**Test file:** `test/tracking/diff_command_test.dart` — **ID prefix `TK-DIF`**

Compares two named runs and renders the change set.

**How to test:** `dart test test/tracking/diff_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-DIF-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-DIF-1'` |
| TK-DIF-2 | returns true when comparing two valid timestamps | ✅ | `dart test --name 'TK-DIF-2'` |
| TK-DIF-3 | returns false for invalid timestamp | ✅ | `dart test --name 'TK-DIF-3'` |
| TK-DIF-4 | succeeds with single timestamp (vs latest) | ✅ | `dart test --name 'TK-DIF-4'` |
| TK-DIF-5 | writes CSV diff output to file | ✅ | `dart test --name 'TK-DIF-5'` |
| TK-DIF-6 | accepts space-format timestamps | ✅ | `dart test --name 'TK-DIF-6'` |

## 9. Diff helper

**Test file:** `test/tracking/diff_helper_test.dart` — **ID prefix `TK-DIFH`**

Shared diff computation used by the diff-family commands (regression / fix /
new / removed classification).

**How to test:** `dart test test/tracking/diff_helper_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-DIFH-1 | returns empty list when runs are identical | ✅ | `dart test --name 'TK-DIFH-1'` |
| TK-DIFH-2 | detects regression (OK → FAIL) | ✅ | `dart test --name 'TK-DIFH-2'` |
| TK-DIFH-3 | detects fix (FAIL → OK) | ✅ | `dart test --name 'TK-DIFH-3'` |
| TK-DIFH-4 | sorts regressions before fixes | ✅ | `dart test --name 'TK-DIFH-4'` |
| TK-DIFH-5 | finds run by MM-DD_HHMM format | ✅ | `dart test --name 'TK-DIFH-5'` |
| TK-DIFH-6 | finds run by MM-DD HH:MM format | ✅ | `dart test --name 'TK-DIFH-6'` |
| TK-DIFH-7 | returns null for non-matching timestamp | ✅ | `dart test --name 'TK-DIFH-7'` |
| TK-DIFH-8 | writes diff rows to CSV file | ✅ | `dart test --name 'TK-DIFH-8'` |
| TK-DIFH-9 | writes empty diff with no rows | ✅ | `dart test --name 'TK-DIFH-9'` |
| TK-DIFH-10 | changeLabel reflects regression/fix/other | ✅ | `dart test --name 'TK-DIFH-10'` |

## 10. `:flaky` command

**Test file:** `test/tracking/flaky_command_test.dart` — **ID prefix `TK-FLKY`**

Detects tests that alternate pass/fail across runs.

**How to test:** `dart test test/tracking/flaky_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-FLKY-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-FLKY-1'` |
| TK-FLKY-2 | returns true with message when only 1 run | ✅ | `dart test --name 'TK-FLKY-2'` |
| TK-FLKY-3 | detects flaky tests in multi-run tracking | ✅ | `dart test --name 'TK-FLKY-3'` |
| TK-FLKY-4 | returns true with no flaky tests for stable data | ✅ | `dart test --name 'TK-FLKY-4'` |
| TK-FLKY-5 | writes CSV output to file | ✅ | `dart test --name 'TK-FLKY-5'` |
| TK-FLKY-6 | writes JSON output to file | ✅ | `dart test --name 'TK-FLKY-6'` |

## 11. `:history` command

**Test file:** `test/tracking/history_command_test.dart` — **ID prefix `TK-HIST`**

Renders a per-test pass/fail history across baseline columns.

**How to test:** `dart test test/tracking/history_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-HIST-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-HIST-1'` |
| TK-HIST-2 | returns true for exact ID match | ✅ | `dart test --name 'TK-HIST-2'` |
| TK-HIST-3 | returns true for substring match on description | ✅ | `dart test --name 'TK-HIST-3'` |
| TK-HIST-4 | returns false for no matching tests | ✅ | `dart test --name 'TK-HIST-4'` |
| TK-HIST-5 | returns true for case-insensitive ID match | ✅ | `dart test --name 'TK-HIST-5'` |
| TK-HIST-6 | returns true for group name match | ✅ | `dart test --name 'TK-HIST-6'` |
| TK-HIST-7 | writes CSV output to file | ✅ | `dart test --name 'TK-HIST-7'` |

## 12. `:lastdiff` command

**Test file:** `test/tracking/lastdiff_command_test.dart` — **ID prefix `TK-LDIF`**

Diffs the most recent run against the previous one.

**How to test:** `dart test test/tracking/lastdiff_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-LDIF-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-LDIF-1'` |
| TK-LDIF-2 | returns true for single-run file (no diff) | ✅ | `dart test --name 'TK-LDIF-2'` |
| TK-LDIF-3 | returns true for multi-run and detects diffs | ✅ | `dart test --name 'TK-LDIF-3'` |
| TK-LDIF-4 | writes CSV output to file | ✅ | `dart test --name 'TK-LDIF-4'` |
| TK-LDIF-5 | report option generates markdown report | ✅ | `dart test --name 'TK-LDIF-5'` |

## 13. `:reset` command

**Test file:** `test/tracking/reset_command_test.dart` — **ID prefix `TK-RST`**

Resets baseline tracking state.

**How to test:** `dart test test/tracking/reset_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RST-1 | returns true when no doc directory exists | ✅ | `dart test --name 'TK-RST-1'` |
| TK-RST-2 | returns true when testlog directory is empty | ✅ | `dart test --name 'TK-RST-2'` |
| TK-RST-3 | deletes baseline CSV files | ✅ | `dart test --name 'TK-RST-3'` |
| TK-RST-4 | deletes last_testrun.json | ✅ | `dart test --name 'TK-RST-4'` |
| TK-RST-5 | deletes both baseline CSV and last_testrun.json | ✅ | `dart test --name 'TK-RST-5'` |
| TK-RST-6 | preserves non-tracking files in testlog/ | ✅ | `dart test --name 'TK-RST-6'` |

## 14. `:runs` command

**Test file:** `test/tracking/runs_command_test.dart` — **ID prefix `TK-RUNS`**

Lists recorded runs / baseline columns.

**How to test:** `dart test test/tracking/runs_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RUNS-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-RUNS-1'` |
| TK-RUNS-2 | returns true for single-run tracking file | ✅ | `dart test --name 'TK-RUNS-2'` |
| TK-RUNS-3 | returns true for multi-run tracking file | ✅ | `dart test --name 'TK-RUNS-3'` |
| TK-RUNS-4 | writes CSV output to file | ✅ | `dart test --name 'TK-RUNS-4'` |
| TK-RUNS-5 | writes JSON output to file | ✅ | `dart test --name 'TK-RUNS-5'` |

## 15. `:status` command

**Test file:** `test/tracking/status_command_test.dart` — **ID prefix `TK-STAT`**

Summarizes the current pass/fail/skip status of the latest run.

**How to test:** `dart test test/tracking/status_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-STAT-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-STAT-1'` |
| TK-STAT-2 | returns true for single-run tracking file | ✅ | `dart test --name 'TK-STAT-2'` |
| TK-STAT-3 | returns true for multi-run tracking file | ✅ | `dart test --name 'TK-STAT-3'` |
| TK-STAT-4 | returns true with verbose flag | ✅ | `dart test --name 'TK-STAT-4'` |
| TK-STAT-5 | returns true for tracking with no runs | ✅ | `dart test --name 'TK-STAT-5'` |

## 16. `:test` and `:baseline` commands

**Test file:** `test/tracking/test_command_test.dart` — **ID prefix `TK-TST`**

End-to-end `:test` and `:baseline` flows against real temporary projects: run
`dart test`, parse output, write a baseline or append a result column — and
refuse to record a run in which no test ran or a test file failed to load, or
whose locked packages the pub cache cannot supply; a failing test is recorded
and fails the command.

**How to test:** `dart test test/tracking/test_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TST-1 | returns false when no tracking file exists | ✅ | `dart test --name 'TK-TST-1'` |
| TK-TST-2 | returns true with --baseline when no tracking file exists | ✅ | `dart test --name 'TK-TST-2'` |
| TK-TST-3 | updates tracking file with new run results | ✅ | `dart test --name 'TK-TST-3'` |
| TK-TST-4 | --no-update runs tests without updating baseline | ✅ | `dart test --name 'TK-TST-4'` |
| TK-TST-5 | --no-update prints summary with counts | ✅ | `dart test --name 'TK-TST-5'` |
| TK-TST-6 | --no-update shows unexpected when FAIL expectation passes | ✅ | `dart test --name 'TK-TST-6'` |
| TK-TST-7 | --no-update shows expected when FAIL expectation fails | ✅ | `dart test --name 'TK-TST-7'` |
| TK-TST-8 | --failed filters to only failed tests from last run | ✅ | `dart test --name 'TK-TST-8'` |
| TK-TST-9 | respects --test-args for filtering | ✅ | `dart test --name 'TK-TST-9'` |
| TK-TST-10 | adds comment to run when specified | ✅ | `dart test --name 'TK-TST-10'` |
| TK-TST-11 | :baseline fails and writes nothing when every test file fails to load | ✅ | `dart test --name 'TK-TST-11'` |
| TK-TST-12 | :baseline fails and writes nothing when one of two test files fails to load | ✅ | `dart test --name 'TK-TST-12'` |
| TK-TST-13 | :baseline fails and writes nothing when the package cannot resolve its dependencies | ✅ | `dart test --name 'TK-TST-13'` |
| TK-TST-14 | :baseline fails and writes nothing when --test-args select no test | ✅ | `dart test --name 'TK-TST-14'` |
| TK-TST-15 | :test fails and adds no column when every test file fails to load | ✅ | `dart test --name 'TK-TST-15'` |
| TK-TST-16 | :test records the tests that ran but fails when a file failed to load | ✅ | `dart test --name 'TK-TST-16'` |
| TK-TST-17 | :baseline fails naming the packages when the pub cache cannot supply what the project locked | ✅ | `dart test --name 'TK-TST-17'` |
| TK-TST-18 | a project whose locked packages are all present runs normally | ✅ | `dart test --name 'TK-TST-18'` |
| TK-TST-19 | :test records a run with a failing test and fails | ✅ | `dart test --name 'TK-TST-19'` |
| TK-TST-20 | :baseline writes a baseline with a failing test and fails | ✅ | `dart test --name 'TK-TST-20'` |
| TK-TST-21 | :test succeeds when every test passed | ✅ | `dart test --name 'TK-TST-21'` |

**Exit code** — `test/v2/exit_code_test.dart`, ID prefix `TK-EXIT`: the real
executable, run in a temporary project.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-EXIT-1 | a failing test makes :baseline and :test exit 1 | ✅ | `dart test --name 'TK-EXIT-1'` |
| TK-EXIT-2 | an all-green run of :baseline and :test exits 0 | ✅ | `dart test --name 'TK-EXIT-2'` |

## 17. `:trim` command

**Test file:** `test/tracking/trim_command_test.dart` — **ID prefix `TK-TRIM`**

Trims old baseline columns / runs to a configured retention window.

**How to test:** `dart test test/tracking/trim_command_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TRIM-1 | returns false when no baseline file exists | ✅ | `dart test --name 'TK-TRIM-1'` |
| TK-TRIM-2 | returns false for keepCount < 1 | ✅ | `dart test --name 'TK-TRIM-2'` |
| TK-TRIM-3 | does nothing when runs <= keepCount | ✅ | `dart test --name 'TK-TRIM-3'` |
| TK-TRIM-4 | trims to keepCount, preserving baseline | ✅ | `dart test --name 'TK-TRIM-4'` |
| TK-TRIM-5 | trims with keepCount=1 preserves baseline and last run | ✅ | `dart test --name 'TK-TRIM-5'` |
| TK-TRIM-6 | preserves run count after trim | ✅ | `dart test --name 'TK-TRIM-6'` |
| TK-TRIM-7 | with verbose flag shows file information | ✅ | `dart test --name 'TK-TRIM-7'` |
| TK-TRIM-8 | file is updated on disk after trim | ✅ | `dart test --name 'TK-TRIM-8'` |

## 18. File helpers

**Test file:** `test/util/file_helpers_test.dart` — **ID prefix `TK-FIL`**

Baseline-file discovery (latest-by-name), path resolution, and I/O helpers.

**How to test:** `dart test test/util/file_helpers_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-FIL-1 | should create path with MMDD_HHMM timestamp | ✅ | `dart test --name 'TK-FIL-1'` |
| TK-FIL-2 | should zero-pad month and day | ✅ | `dart test --name 'TK-FIL-2'` |
| TK-FIL-3 | should return null when testlog/ does not exist | ✅ | `dart test --name 'TK-FIL-3'` |
| TK-FIL-4 | should return null when no baseline files exist | ✅ | `dart test --name 'TK-FIL-4'` |
| TK-FIL-5 | should return the latest baseline file by name sort | ✅ | `dart test --name 'TK-FIL-5'` |

## 19. Format helpers

**Test file:** `test/util/format_helpers_test.dart` — **ID prefix `TK-FMT`**

Result-cell formatting (`OK/OK`, `X/OK`, `--/OK`) and console rendering.

**How to test:** `dart test test/util/format_helpers_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-FMT-1 | should zero-pad single digit | ✅ | `dart test --name 'TK-FMT-1'` |
| TK-FMT-2 | should not pad two-digit number | ✅ | `dart test --name 'TK-FMT-2'` |
| TK-FMT-3 | should zero-pad zero | ✅ | `dart test --name 'TK-FMT-3'` |
| TK-FMT-4 | should handle three-digit number without truncating | ✅ | `dart test --name 'TK-FMT-4'` |
| TK-FMT-5 | should escape pipe characters | ✅ | `dart test --name 'TK-FMT-5'` |
| TK-FMT-6 | should return unchanged text without pipes | ✅ | `dart test --name 'TK-FMT-6'` |
| TK-FMT-7 | should format as MMDD_HHMM | ✅ | `dart test --name 'TK-FMT-7'` |

## 20. Markdown table parser

**Test file:** `test/util/markdown_table_test.dart` — **ID prefix `TK-MDT`**

Splits/renders markdown table rows (escaped-pipe handling), parses baseline
headers, and classifies result cells.

**How to test:** `dart test test/util/markdown_table_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-MDT-1 | should split a simple row into cells | ✅ | `dart test --name 'TK-MDT-1'` |
| TK-MDT-2 | should handle escaped pipes within cells | ✅ | `dart test --name 'TK-MDT-2'` |
| TK-MDT-3 | should return empty list for non-table line | ✅ | `dart test --name 'TK-MDT-3'` |
| TK-MDT-4 | should return empty list for empty string | ✅ | `dart test --name 'TK-MDT-4'` |
| TK-MDT-5 | should handle single-cell row | ✅ | `dart test --name 'TK-MDT-5'` |
| TK-MDT-6 | should parse Baseline header | ✅ | `dart test --name 'TK-MDT-6'` |
| TK-MDT-7 | should parse non-baseline header | ✅ | `dart test --name 'TK-MDT-7'` |
| TK-MDT-8 | should return null for invalid header | ✅ | `dart test --name 'TK-MDT-8'` |
| TK-MDT-9 | should return null for empty string | ✅ | `dart test --name 'TK-MDT-9'` |
| TK-MDT-10 | should parse OK/OK as ok | ✅ | `dart test --name 'TK-MDT-10'` |
| TK-MDT-11 | should parse X/OK as fail | ✅ | `dart test --name 'TK-MDT-11'` |
| TK-MDT-12 | should parse -/OK as skip | ✅ | `dart test --name 'TK-MDT-12'` |
| TK-MDT-13 | should parse --/OK as absent | ✅ | `dart test --name 'TK-MDT-13'` |
| TK-MDT-14 | should return absent for unknown cell | ✅ | `dart test --name 'TK-MDT-14'` |
| TK-MDT-15 | should parse full label with ID, date, and expectation | ✅ | `dart test --name 'TK-MDT-15'` |
| TK-MDT-16 | should parse label without ID | ✅ | `dart test --name 'TK-MDT-16'` |
| TK-MDT-17 | should parse label with ID but no date or expectation | ✅ | `dart test --name 'TK-MDT-17'` |
| TK-MDT-18 | should default expectation to OK when PASS is specified | ✅ | `dart test --name 'TK-MDT-18'` |
| TK-MDT-19 | should parse ID, groups, and description columns | ✅ | `dart test --name 'TK-MDT-19'` |
| TK-MDT-20 | should handle empty ID and groups | ✅ | `dart test --name 'TK-MDT-20'` |
| TK-MDT-21 | should extract date and FAIL from description | ✅ | `dart test --name 'TK-MDT-21'` |

## 21. Output formatter

**Test file:** `test/util/output_formatter_test.dart` — **ID prefix `TK-OFMT`**

`OutputFormat`/`OutputSpec` parsing (incl. the `text`→`plain` and
`markdown`→`md` aliases and the first-colon `<format>:<file>` split) and
per-format table rendering. See the cross-tool
[CLI Output Formats contract](../../../basics/tom_build_base/doc/cli_output_formats.md).

**How to test:** `dart test test/util/output_formatter_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-OFMT-1 | tryParse returns correct formats | ✅ | `dart test --name 'TK-OFMT-1'` |
| TK-OFMT-2 | tryParse is case-insensitive | ✅ | `dart test --name 'TK-OFMT-2'` |
| TK-OFMT-3 | tryParse returns null for invalid format | ✅ | `dart test --name 'TK-OFMT-3'` |
| TK-OFMT-15 | tryParse accepts the cross-tool "text" alias for plain | ✅ | `dart test --name 'TK-OFMT-15'` |
| TK-OFMT-4 | tryParse with format only | ✅ | `dart test --name 'TK-OFMT-4'` |
| TK-OFMT-5 | tryParse with format and file path | ✅ | `dart test --name 'TK-OFMT-5'` |
| TK-OFMT-6 | tryParse returns null for invalid format | ✅ | `dart test --name 'TK-OFMT-6'` |
| TK-OFMT-7 | tryParse with colon but empty file path | ✅ | `dart test --name 'TK-OFMT-7'` |
| TK-OFMT-8 | defaultSpec is plain to stdout | ✅ | `dart test --name 'TK-OFMT-8'` |
| TK-OFMT-9 | tryParse with markdown alias | ✅ | `dart test --name 'TK-OFMT-9'` |
| TK-OFMT-10 | writes CSV to file | ✅ | `dart test --name 'TK-OFMT-10'` |
| TK-OFMT-11 | writes JSON to file | ✅ | `dart test --name 'TK-OFMT-11'` |
| TK-OFMT-12 | writes Markdown to file | ✅ | `dart test --name 'TK-OFMT-12'` |
| TK-OFMT-13 | writes plain text to file | ✅ | `dart test --name 'TK-OFMT-13'` |
| TK-OFMT-14 | creates parent directories for output file | ✅ | `dart test --name 'TK-OFMT-14'` |

## 22. v2 CLI tool wiring

**Test file:** `test/v2/testkit_tool_test.dart` — **ID prefix `TK-CLI`**

Verifies the v2 `ToolDefinition`/`ToolRunner` wiring (commands, options,
help/version) built on `tom_build_base`.

**How to test:** `dart test test/v2/testkit_tool_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-CLI-1 | Tool has correct name and mode | ✅ | `dart test --name 'TK-CLI-1'` |
| TK-CLI-2 | Tool has expected commands | ✅ | `dart test --name 'TK-CLI-2'` |
| TK-CLI-NEG01 | Tool definition does not register macro/define | ✅ | `dart test --name 'TK-CLI-NEG01'` |

## 23. Test runner

**Test file:** `test/util/test_runner_test.dart` — **ID prefix `TK-TRN`**

`TestRunner` decides how a project is run: `flutter test` for a Flutter package
(tom_build_base's `isFlutterPackage`: a `dependencies: flutter: sdk: flutter`
entry), `dart test` otherwise, through the shell on Windows where both
launchers are `.bat` files. `:baseline`, `:test` and both TUI commands launch
through it. The detection rule itself is tested in tom_build_base (BLDBAS-FLP).

**How to test:** `dart test test/util/test_runner_test.dart` (TK-TRN-6/7 need
`flutter` on PATH and are skipped without it).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TRN-1 | a Flutter package runs `flutter test` | ✅ | `dart test --name 'TK-TRN-1'` |
| TK-TRN-2 | a Dart package runs `dart test` | ✅ | `dart test --name 'TK-TRN-2'` |
| TK-TRN-3 | on Windows both launchers go through the shell | ✅ | `dart test --name 'TK-TRN-3'` |
| TK-TRN-4 | elsewhere neither does | ✅ | `dart test --name 'TK-TRN-4'` |
| TK-TRN-5 | without an override, the host decides | ✅ | `dart test --name 'TK-TRN-5'` |
| TK-TRN-6 | a real Flutter package's widget test lands in the baseline | ✅ | `dart test --name 'TK-TRN-6'` |
| TK-TRN-7 | the TUI baseline command runs `flutter test` for it too | ✅ | `dart test --name 'TK-TRN-7'` |

## 25. `:fuzz` command

**Test file:** `test/v2/fuzz_command_test.dart` — **ID prefix `TK-FUZ`**

The real executable on a temporary package that takes tom_fuzz from pub.dev, with a campaign file holding one target
with a planted bug and one clean target.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-FUZ-1 | a failing target fails the run and its input is saved | ✅ | `dart test --name 'TK-FUZ-1'` |
| TK-FUZ-2 | a clean run exits 0 and writes the combined report | ✅ | `dart test --name 'TK-FUZ-2'` |
| TK-FUZ-3 | a project without a campaign is skipped by name | ✅ | `dart test --name 'TK-FUZ-3'` |
| TK-FUZ-4 | the limits become fuzzMain arguments | ✅ | `dart test --name 'TK-FUZ-4'` |
| TK-FUZ-5 | the line coverage of the libraries a target names is measured and shown | ✅ | `dart test --name 'TK-FUZ-5'` |
| TK-FUZ-6 | `--no-coverage` runs without the VM service | ✅ | `dart test --name 'TK-FUZ-6'` |
| TK-FUZ-7 | line coverage counts the lines of the named libraries | ✅ | `dart test --name 'TK-FUZ-7'` |
| TK-FUZ-8 | a `--target` no campaign has fails the run | ✅ | `dart test --name 'TK-FUZ-8'` |

## 26. `:mutations` command

**Test file:** `test/tracking/mutations_command_test.dart` — **ID prefix `TK-MUT`**

A fixture package whose tests pin some behaviours and not others, swept for real (`dart test` per mutation).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-MUT-1 | killed, surviving and invalid mutants; file restored; report written | ✅ | `dart test --name 'TK-MUT-1'` |
| TK-MUT-2 | a drifted `find` stops the sweep before anything runs | ✅ | `dart test --name 'TK-MUT-2'` |
| TK-MUT-3 | a red baseline aborts | ✅ | `dart test --name 'TK-MUT-3'` |
| TK-MUT-4 | an entry whose precondition is missing is skipped, not surviving | ✅ | `dart test --name 'TK-MUT-4'` |
| TK-MUT-5 | a `requires:` nobody declared is an error | ✅ | `dart test --name 'TK-MUT-5'` |
| TK-MUT-6 | `--min-killed` passes the gate at the threshold | ✅ | `dart test --name 'TK-MUT-6'` |
| TK-MUT-7 | a run past the time bound is killed (hung), its process tree too, and the file restored | ✅ | `dart test --name 'TK-MUT-7'` |
| TK-MUT-8 | `--list` names the entries and runs nothing | ✅ | `dart test --name 'TK-MUT-8'` |
| TK-MUT-9 | the testkit process exits with surviving + invalid | ✅ | `dart test --name 'TK-MUT-9'` |
| TK-MUT-10 | the catalogue's line grammar (colon and space in values, escapes, comments, space-separated lists) | ✅ | `dart test --name 'TK-MUT-10'` |

## 27. Line coverage

**Test file:** `test/tracking/coverage_test.dart` — **ID prefix `TK-COV`**

`--coverage` on `:baseline` / `:test`; TK-COV-5 and -6 run real `dart test` and `flutter test` on a package whose test calls one of two functions.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-COV-1 | an lcov report is summed from LH/LF, or from DA records | ✅ | `dart test --name 'TK-COV-1'` |
| TK-COV-2 | the column header keeps `cov:<covered>/<coverable>` before the comment; a tracking file round-trips it | ✅ | `dart test --name 'TK-COV-2'` |
| TK-COV-3 | `dart test --coverage-path`, `flutter test --coverage --coverage-path` | ✅ | `dart test --name 'TK-COV-3'` |
| TK-COV-4 | a package:test before 1.27.0 cannot write lcov, and says so | ✅ | `dart test --name 'TK-COV-4'` |
| TK-COV-5 | `dart test`: lcov written, partial coverage kept on the baseline and the run; none without `--coverage` | ✅ | `dart test --name 'TK-COV-5'` |
| TK-COV-6 | the same with `flutter test` | ✅ | `dart test --name 'TK-COV-6'` |

## 28. Workspace report

**Test file:** `test/tracking/report_test.dart` — **ID prefix `TK-REP`**

`:report`: one table of the latest results of every project the traversal visits; TK-REP-5 and -6 run the command through ToolRunner on a scratch workspace.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-REP-1 | a project without `testlog/` is not measured, never clean | ✅ | `dart test --name 'TK-REP-1'` |
| TK-REP-2 | the latest run's counts, regressions against the baseline, flaky tests, coverage | ✅ | `dart test --name 'TK-REP-2'` |
| TK-REP-3 | the plain table and its summary line, Markdown, JSON | ✅ | `dart test --name 'TK-REP-3'` |
| TK-REP-4 | `--output` takes `.md` / `.json` or `md:` / `json:`, never a file inside `doc/` | ✅ | `dart test --name 'TK-REP-4'` |
| TK-REP-5 | one table over every project, the untracked one not measured; nothing written into the projects | ✅ | `dart test --name 'TK-REP-5'` |
| TK-REP-6 | `--output` writes the file; a `doc/` target fails the run | ✅ | `dart test --name 'TK-REP-6'` |

---

## 29. Project test runner

**Test file:** `test/runner/project_test_runner_test.dart` — **ID prefix `TK-PTR`**

Which runner a project gets (`ProjectTestRunner.resolve`) and how a command runner reads its report.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-PTR-1 | the built-in templates per language: go, rust, python, Maven (with a `pom.xml`), Gradle, `node --test` | ✅ | `dart test --name 'TK-PTR-1'` |
| TK-PTR-2 | jest in `package.json` picks `jest --json`, for JavaScript and TypeScript | ✅ | `dart test --name 'TK-PTR-2'` |
| TK-PTR-3 | C, C++ and TypeScript without jest have no runner and say what to configure | ✅ | `dart test --name 'TK-PTR-3'` |
| TK-PTR-4 | a Dart project with a `test/` folder runs `dart test`, even with a `test:` step | ✅ | `dart test --name 'TK-PTR-4'` |
| TK-PTR-5 | the `test:` step (one command or a list) writes the line protocol | ✅ | `dart test --name 'TK-PTR-5'` |
| TK-PTR-6 | a `testkit:` section wins over everything, Dart included | ✅ | `dart test --name 'TK-PTR-6'` |
| TK-PTR-7 | a section without a command, or with an unknown report, is refused with the reason | ✅ | `dart test --name 'TK-PTR-7'` |
| TK-PTR-8..10 | a whole cycle through a test script: `:baseline`, `:test`, `--failed` without a filter | ✅ | `dart test --name 'TK-PTR-(8\|9\|10)'` |
| TK-PTR-11 | a script that writes no report records nothing and quotes its output | ✅ | `dart test --name 'TK-PTR-11'` |
| TK-PTR-12 | a JUnit report at `report-path` is read; an earlier report is deleted first | ✅ | `dart test --name 'TK-PTR-12'` |
| TK-PTR-13 | a relative project path and a script that changes directory meet at the report file | ✅ | `dart test --name 'TK-PTR-13'` |
| TK-PTR-14 | the section's defines are not testkit's | ✅ | `dart test --name 'TK-PTR-14'` |
| TK-PTR-15 | a Dart project without a `test/` folder has no runner of its own: its families and testers run alone | ✅ | `dart test --name 'TK-PTR-15'` |

---

## 30. Report readers

**Test file:** `test/runner/report_parsers_test.dart` — **ID prefix `TK-RPT`**

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RPT-1 | `go test -json`: every test and subtest, grouped by package; a failed build is a load failure | ✅ | `dart test --name 'TK-RPT-1'` |
| TK-RPT-2 | `cargo test` libtest text: unit, integration and doc tests by test binary | ✅ | `dart test --name 'TK-RPT-2'` |
| TK-RPT-3..5 | JUnit XML: pytest, surefire (one file per class), `node --test` (constant classname) | ✅ | `dart test --name 'TK-RPT-[345]'` |
| TK-RPT-6 | a report that is not XML is a `FormatException` | ✅ | `dart test --name 'TK-RPT-6'` |
| TK-RPT-7 | jest `--json`: grouped by describe blocks; a file that did not load | ✅ | `dart test --name 'TK-RPT-7'` |
| TK-RPT-8 | testkit's line protocol | ✅ | `dart test --name 'TK-RPT-8'` |
| TK-RPT-9 | `ReportFormat` names | ✅ | `dart test --name 'TK-RPT-9'` |
| TK-RPT-10 | TAP from `node --test` (real): subtests grouped by their suites, SKIP, TODO, YAML blocks | ✅ | `dart test --name 'TK-RPT-10'` |
| TK-RPT-11 | TAP from bats `--tap` and `--formatter tap13` (real) | ✅ | `dart test --name 'TK-RPT-11'` |
| TK-RPT-12 | TAP: `Bail out!` and a plan that does not match are load failures | ✅ | `dart test --name 'TK-RPT-12'` |
| TK-RPT-13 | TAP 14 subtests without a comment, a failing group, unnamed points, an escaped `#` | ✅ | `dart test --name 'TK-RPT-13'` |
| TK-RPT-14 | mocha `--reporter json` (real): grouped by describe blocks, pending skipped, a failing hook | ✅ | `dart test --name 'TK-RPT-14'` |

---

## 31. Result collector

**Test file:** `test/runner/result_collector_test.dart` — **ID prefix `TK-RCL`**

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RCL-1 | counts per result; the raw output and its name are kept | ✅ | `dart test --name 'TK-RCL-1'` |
| TK-RCL-2 | a name reported in two groups is qualified by its group | ✅ | `dart test --name 'TK-RCL-2'` |
| TK-RCL-3 | a test reported twice in one group (a retry) is one entry | ✅ | `dart test --name 'TK-RCL-3'` |
| TK-RCL-4 | an exit code other than 0 with no failing test is a run problem | ✅ | `dart test --name 'TK-RCL-4'` |

---

## 32. Runner templates

**Test file:** `test/runner/runner_templates_test.dart` — **ID prefix `TK-RT`**

Runner templates: the built-ins, the workspace's and a project's `testkit: runners:`, `runner:`, detection by `applies:`, and `filter:` for `--failed`. Every test runs on a scratch workspace with its own `buildkit_master.yaml`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RT-1 | every language default is a named built-in; which built-ins select by name; Gradle with a wrapper | ✅ | `dart test --name 'TK-RT-1'` |
| TK-RT-2 | the name filters of the built-ins (`{names}`, `{name}`, regex escaping, `cut`) | ✅ | `dart test --name 'TK-RT-2'` |
| TK-RT-3 | `runner:` picks a template; the section changes it; an unknown name is refused | ✅ | `dart test --name 'TK-RT-3'` |
| TK-RT-4 | the workspace adds a template (detected first) and changes a built-in in its place | ✅ | `dart test --name 'TK-RT-4'` |
| TK-RT-5 | a project's own templates come first and change the workspace's; `contains:` | ✅ | `dart test --name 'TK-RT-5'` |
| TK-RT-6 | `dependency:` in `package.json`; TypeScript without tests testkit can run | ✅ | `dart test --name 'TK-RT-6'` |
| TK-RT-7 | a template that is not well-formed is refused with the reason | ✅ | `dart test --name 'TK-RT-7'` |
| TK-RT-8 | `--failed` hands the template's filter the failed test's name, without the suite the tracking file put before it | ✅ | `dart test --name 'TK-RT-8'` |
| TK-RT-9 | nothing to re-run runs nothing; a template without a filter runs every test | ✅ | `dart test --name 'TK-RT-9'` |
| TK-RT-10 | a template naming `report: tap` records per-test results, from the output or the report file | ✅ | `dart test --name 'TK-RT-10'` |
| TK-RT-11 | each JavaScript / TypeScript runner is picked from `package.json` (scripts, dependencies, nature) | ✅ | `dart test --name 'TK-RT-11'` |
| TK-RT-12 | each of them records per-test results from its recorded report (`test/fixtures/reports/js/`) | ✅ | `dart test --name 'TK-RT-12'` |
| TK-RT-13 | their name filters (`tail`, `each`) | ✅ | `dart test --name 'TK-RT-13'` |
| TK-RT-14 | `npm-test`: a `test` script of another runner is run and recorded by its exit code; a jest script still picks `npm-test-jest` | ✅ | `dart test --name 'TK-RT-14'` |
| TK-RT-15 | `make-test`: a Makefile with a `test` target is run and recorded by its exit code; without one, no runner | ✅ | `dart test --name 'TK-RT-15'` |

---

## 33. `:test --baseline` from the command line

**Test file:** `test/v2/test_baseline_flag_test.dart` — **ID prefix `TK-BLF`**

A real command line parsed with the tool's own definition and handed to the executor.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-BLF-1 | `--baseline` before or after the command asks for a baseline | ✅ | `dart test --name 'TK-BLF-1'` |
| TK-BLF-2 | without the flag, no baseline is asked for | ✅ | `dart test --name 'TK-BLF-2'` |
| TK-BLF-3 | `:test --baseline` in a project without a tracking file creates one | ✅ | `dart test --name 'TK-BLF-3'` |
| TK-BLF-4 | `:test` alone still refuses, as its message says | ✅ | `dart test --name 'TK-BLF-4'` |

---

## 34. Python runners

**Test file:** `test/runner/python_runners_test.dart` — **ID prefix `TK-PY`**

The Python templates and `{python}`. TK-PY-3..6 run testkit's bundled unittest runner with the machine's Python (skipped without `python3`); TK-PY-7 reads real pytest, nose2, tox and nox reports (`test/fixtures/reports/python/`).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-PY-1 | `{python}`: uv, Poetry, pipenv, a venv in `.venv` / `venv` / `env`, else `python3` | ✅ | `dart test --name 'TK-PY-1'` |
| TK-PY-2 | pytest, nose2, tox and nox picked from the project's files; anything else runs `unittest` | ✅ | `dart test --name 'TK-PY-2'` |
| TK-PY-3 | a project without pytest records every test case (errors, skips, expected failures, a module that does not import) | ✅ | `dart test --name 'TK-PY-3'` |
| TK-PY-4 | `--failed` re-runs only the failed tests, by qualified name | ✅ | `dart test --name 'TK-PY-4'` |
| TK-PY-5 | `unittest-doctest`: the doctests of the project's modules | ✅ | `dart test --name 'TK-PY-5'` |
| TK-PY-6 | a project's virtual environment runs the tests | ✅ | `dart test --name 'TK-PY-6'` |
| TK-PY-7 | pytest, nose2, tox and nox record per-test results from their recorded reports | ✅ | `dart test --name 'TK-PY-7'` |
| TK-PY-8 | the Python name filters, `qualify` | ✅ | `dart test --name 'TK-PY-8'` |
| TK-PY-9 | an unknown `{script:...}` stops the run; the jasmine template writes its bundled module | ✅ | `dart test --name 'TK-PY-9'` |

---

## 35. JVM runners

**Test file:** `test/runner/jvm_runners_test.dart` — **ID prefix `TK-JVM`**

The Maven, Gradle, sbt, TestNG and JUnit console templates and `{gradle}`. TK-JVM-3 and TK-JVM-4 read real reports of multi-module builds (`test/fixtures/reports/jvm/`): Maven surefire and failsafe, Gradle `test` and `integrationTest` with JUnit 5 and kotest, sbt with ScalaTest (also in sbt 1's `target/test-reports/`), the JUnit console, TestNG's `testng-results.xml`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-JVM-1 | `maven-verify` (failsafe in the pom or a module's), `maven`, `gradle` (any Gradle build or settings file), `sbt2` / `sbt`, `junit-console` and `testng` (the jar in `lib/`) picked from the project's files | ✅ | `dart test --name 'TK-JVM-1'` |
| TK-JVM-2 | `{gradle}`: the nearest wrapper at or above the project, else `gradle` | ✅ | `dart test --name 'TK-JVM-2'` |
| TK-JVM-3 | Maven, Gradle, sbt and the JUnit console record per-test results from every module's reports | ✅ | `dart test --name 'TK-JVM-3'` |
| TK-JVM-4 | `testng` report: configuration methods left out, data-provider runs numbered, a non-TestNG file refused | ✅ | `dart test --name 'TK-JVM-4'` |
| TK-JVM-5 | the Maven (`-Dtest=Class#method`, `-Dit.test=`) and Gradle (`-Ptestkit.tests=`) name filters | ✅ | `dart test --name 'TK-JVM-5'` |
| TK-JVM-6 | the gradle template writes its bundled init script | ✅ | `dart test --name 'TK-JVM-6'` |

---

## 36. Go and Rust runners

**Test file:** `test/runner/go_rust_runners_test.dart` — **ID prefix `TK-GR`**

The ginkgo, gotestsum, cargo-nextest and cargo-test-json templates, `{go-tool:<name>}` and `{cargo-workspace}`. TK-GR-3 reads real reports (`test/fixtures/reports/gorust/`): gotestsum and ginkgo JUnit, `cargo test --workspace` text and libtest JSON, nextest JUnit and libtest-json.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-GR-1 | ginkgo (go.mod requires ginkgo v2), gotestsum (a module tool, or named in a Makefile / Taskfile / justfile), cargo-nextest (`.config/nextest.toml`), cargo-test-json (a nightly toolchain file) picked from the project's files | ✅ | `dart test --name 'TK-GR-1'` |
| TK-GR-2 | `{go-tool:<name>}`: `go tool <name>` for a declared tool, else `<name>`; `{cargo-workspace}`: `--workspace` for a workspace, else left out | ✅ | `dart test --name 'TK-GR-2'` |
| TK-GR-3 | per-test results from every recorded report; a Cargo workspace's binaries of the same name stay apart | ✅ | `dart test --name 'TK-GR-3'` |
| TK-GR-4 | a single crate keeps the groups cargo prints | ✅ | `dart test --name 'TK-GR-4'` |
| TK-GR-5 | the name filters (go test / gotestsum `-run`, cargo test / nextest `--exact`, the nightly template after its `--`); build tags and `-race` in a project's go-test command | ✅ | `dart test --name 'TK-GR-5'` |
| TK-GR-6 | the cargo-nextest template writes its bundled tool config | ✅ | `dart test --name 'TK-GR-6'` |

---

## 37. C and C++ runners

**Test file:** `test/runner/c_cpp_runners_test.dart` — **ID prefix `TK-CC`**

The Bazel, Meson, Ceedling, CTest and per-framework templates, `binaries:` / `build:` / `env:`, `{report-dir}`, and the CppUnit, Check and Unity readers. TK-CC-2 and TK-CC-3 read real reports (`test/fixtures/reports/cc/`).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-CC-1 | each C / C++ template picked from the project's files (a Bazel workspace, `meson.build` with `project(`, Ceedling's JUnit plugin, CTest, GoogleTest under CTest, a make project including a framework's header); a project's `binaries:` / `build:` / `env:` | ✅ | `dart test --name 'TK-CC-1'` |
| TK-CC-2 | Bazel, Meson, Ceedling, CTest and CTest with GoogleTest's reports record per-test results | ✅ | `dart test --name 'TK-CC-2'` |
| TK-CC-3 | GoogleTest, Catch2, doctest, Boost.Test, CppUnit (file and output), CMocka, Check, Unity and libtap test programs record per-test results | ✅ | `dart test --name 'TK-CC-3'` |
| TK-CC-4 | `binaries:` runs the command per test program (scripts, non-executables and `testlog/` left out) with `{binary}`, `{binary-name}`, its own `{report}` and `env:`; `build:` first, a failing build runs no test; no program is said | ✅ | `dart test --name 'TK-CC-4'` |
| TK-CC-5 | the CppUnit, Check and Unity readers | ✅ | `dart test --name 'TK-CC-5'` |
| TK-CC-6 | the name filters of CTest, GoogleTest, Catch2 and doctest; none for the others | ✅ | `dart test --name 'TK-CC-6'` |
| TK-CC-7 | `{report-dir}` is emptied before a run | ✅ | `dart test --name 'TK-CC-7'` |

## 38. Coverage gate

**Test file:** `test/coverage_gate/coverage_gate_test.dart` — **ID prefix `TK-CGT`**

`:coverage`: the settings, the per-file report, the threshold and the record; TK-CGT-12 and -13 run real `dart test` and `flutter test` on a package with an untested function and a generated file.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-CGT-1 | defaults: 80 % and the generated-file patterns | ✅ | `dart test --name 'TK-CGT-1'` |
| TK-CGT-2 | the package's threshold and patterns; the command line wins on the threshold and adds patterns; `defaultExcludes: false` | ✅ | `dart test --name 'TK-CGT-2'` |
| TK-CGT-3 | a setting of the wrong shape is refused, naming the key | ✅ | `dart test --name 'TK-CGT-3'` |
| TK-CGT-4 | per-file figures from LH/LF or DA records; absolute paths relative to the package; a file named twice summed | ✅ | `dart test --name 'TK-CGT-4'` |
| TK-CGT-5 | only `lib/` files with code count; generated files listed apart | ✅ | `dart test --name 'TK-CGT-5'` |
| TK-CGT-6 | below the threshold: fails and names the files below it, most uncovered lines first | ✅ | `dart test --name 'TK-CGT-6'` |
| TK-CGT-7 | the table (lowest first, the package line) and the record | ✅ | `dart test --name 'TK-CGT-7'` |
| TK-CGT-8 | a package with no line to cover passes | ✅ | `dart test --name 'TK-CGT-8'` |
| TK-CGT-9 | `--no-run` judges the last report with the package's settings and records figure and time | ✅ | `dart test --name 'TK-CGT-9'` |
| TK-CGT-10 | below the threshold fails; the command line's threshold wins | ✅ | `dart test --name 'TK-CGT-10'` |
| TK-CGT-11 | no report, and settings of the wrong shape, are failures | ✅ | `dart test --name 'TK-CGT-11'` |
| TK-CGT-12 | `dart test`: per file, the generated file left out, below 80 % failing and naming the file | ✅ | `dart test --name 'TK-CGT-12'` |
| TK-CGT-13 | the same with `flutter test` | ✅ | `dart test --name 'TK-CGT-13'` |

## 39. Custom testers

**Test file:** `test/runner/custom_tester_test.dart` — **ID prefix `TK-CT`**

`testkit: testers:`: external test programs run after the project's runner, their results in the same run; TK-CT-3 compiles a `tools:` program AOT through the build tools' cache.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-CT-1 | testers follow the project's runner; a project without one runs only its testers; a bad entry (neither or two of `tool:`, `command:`, `each:`) is refused with the reason | ✅ | `dart test --name 'TK-CT-1'` |
| TK-CT-2 | `:baseline` records the project's tests and a command tester's in one run; a name both report is qualified by the tester; each output kept on its own | ✅ | `dart test --name 'TK-CT-2'` |
| TK-CT-3 | a `tool:` tester is the project's own program, compiled AOT by the cache; its failing test fails `:test` | ✅ | `dart test --name 'TK-CT-3'` |
| TK-CT-4 | merging: counts summed, the first failing exit code, the base's raw output kept, diagnostics named by tester | ✅ | `dart test --name 'TK-CT-4'` |

## 40. Run records

**Test file:** `test/tracking/run_recording_test.dart` — **ID prefix `TK-RRC`**

`:test` and `:baseline` write their run in the build tools' one result format (`testlog/results/`).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-RRC-1 | `:baseline` contributes a record: tool, command, root and scope, one `test` item per test (pass, expected failure, skip) | ✅ | `dart test --name 'TK-RRC-1'` |
| TK-RRC-2 | `:baseline` then `:test` store both runs in `testlog/results/` | ✅ | `dart test --name 'TK-RRC-2'` |

## 41. Test profiles

**Test file:** `test/profiles/test_profiles_test.dart` — **ID prefix `TK-TPF`**

`testkit :test --profile <name>` on `test-profiles:` of `buildkit.yaml`. TK-TPF-9 needs Docker: on a host without it, it is skipped with the reason.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-TPF-1 | the profile's `env:` reaches the tests; `zones:` runs them per zone, each test recorded per zone; the column says the profile | ✅ | `dart test --name 'TK-TPF-1'` |
| TK-TPF-2 | `TZ` is set per zone | ✅ | `dart test --name 'TK-TPF-2'` |
| TK-TPF-3 | `path:` `exclude:` makes executables unreachable, `prepend:` puts folders first | ✅ | `dart test --name 'TK-TPF-3'` |
| TK-TPF-4 | a missing token and a false `when:` skip the profile by name, recorded as cannot-run; nothing runs | ✅ | `dart test --name 'TK-TPF-4'` |
| TK-TPF-5 | a host without Docker skips a profile with services, naming why | ✅ | `dart test --name 'TK-TPF-5'` |
| TK-TPF-6 | `all-skipped: fail` fails a run in which every test skipped | ✅ | `dart test --name 'TK-TPF-6'` |
| TK-TPF-7 | an unknown profile names the project's profiles; a broken section fails; the dry run names the profile | ✅ | `dart test --name 'TK-TPF-7'` |
| TK-TPF-8 | `http:` readiness is a 2xx answer | ✅ | `dart test --name 'TK-TPF-8'` |
| TK-TPF-9 | services from an image and a Compose file start, become ready (http, eval) and are removed; an earlier run's leftovers are removed (Docker) | ✅ | `dart test --name 'TK-TPF-9'` |
| TK-TPF-10 | `files:` gives `dart test` / `flutter test` the listed files (globs expanded, sorted), `concurrency:` its `--concurrency`; a glob matching no file fails the run | ✅ | `dart test --name 'TK-TPF-10'` |
| TK-TPF-11 | a process service runs in the background, waited for by http, port and its output; one with `background: false` runs to completion before the tests; both are gone after the run | ✅ | `dart test --name 'TK-TPF-11'` |
| TK-TPF-12 | a process that exits before it is ready, or a run to completion that exits non-zero, fails with its last output; the services after it do not start | ✅ | `dart test --name 'TK-TPF-12'` |
| TK-TPF-13 | `write:` files exist for the run and are removed after it; an existing file fails the run and is left as it was; processes alone need no Docker | ✅ | `dart test --name 'TK-TPF-13'` |
| TK-TPF-14 | `tests-in:` runs the tests of another folder, `files:` expanded there; a missing folder fails the run | ✅ | `dart test --name 'TK-TPF-14'` |
| TK-TPF-15 | `all-skipped: fail` fails each test file whose every test skipped while others ran; a whole run skipped is one failure | ✅ | `dart test --name 'TK-TPF-15'` |

## 42. Programs run one by one

**Test file:** `test/runner/each_file_runner_test.dart` — **ID prefix `TK-EF`**

`testkit: each:`: after `build:`, each entry runs its command once per file its globs match (or once), one test per run by its exit code.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-EF-1 | `each:` is the runner and its entries are read; a bad section (beside `command:` or `runner:`, empty, no command, no files and no name, an unknown key, a bad glob, a list as `build:`) is refused, naming what is wrong | ✅ | `dart test --name 'TK-EF-1'` |
| TK-EF-2 | the build runs first, then one test per file and one per entry without `files:`, named by `name:`, with `env:` and `{file-name}`; a failing file fails with its exit code, its output kept under its name | ✅ | `dart test --name 'TK-EF-2'` |
| TK-EF-3 | a failing build and a glob that matches no file run no test | ✅ | `dart test --name 'TK-EF-3'` |
| TK-EF-4 | `each:` wins over the `test:` step and a Dart project's `dart test` | ✅ | `dart test --name 'TK-EF-4'` |
| TK-EF-5 | a tester with `each:` (and its `build:` and `env:`) runs after the project's runner, its runs recorded in the same run; a bad tester entry is refused | ✅ | `dart test --name 'TK-EF-5'` |

## 43. Lock repair before a run

**Test file:** `test/runner/lock_repair_step_test.dart` — **ID prefix `TK-LRS`**

`:test` / `:baseline` repair the tested project's repository's stale library locks first (a recorded pub.dev index and a stub pub on a temporary repository).

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| TK-LRS-1 | a stale library lock of the repository moves with `pub upgrade --unlock-transitive` of its stale `tom_*` package; one summary line names the move | ✅ | `dart test --name 'TK-LRS-1'` |
| TK-LRS-2 | a tracked lock is reported with its repair command and never moved | ✅ | `dart test --name 'TK-LRS-2'` |
| TK-LRS-3 | once per repository and run; a nested clone's locks belong to it | ✅ | `dart test --name 'TK-LRS-3'` |
| TK-LRS-4 | offline the step is skipped and says so; outside a repository it does nothing | ✅ | `dart test --name 'TK-LRS-4'` |
| TK-LRS-5 | a dry run plans and moves nothing | ✅ | `dart test --name 'TK-LRS-5'` |
| TK-LRS-6 | `--no-lock-repair` is an option of `:test` and `:baseline` | ✅ | `dart test --name 'TK-LRS-6'` |
