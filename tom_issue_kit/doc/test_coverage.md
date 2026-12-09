# Tom Issue Kit — Test Coverage

This document maps every issuekit feature area to its test file, test count, and
regression handle (test-ID prefix), and enumerates every individual test as an
`ID / Feature / Status / How to Test` row per area, so critical flows have clear
coverage and stable regression checks. It mirrors the coverage documents for
[buildkit](../../../basics/tom_build_kit/doc/test_coverage.md) and
[tom_build_base](../../../basics/tom_build_base/doc/test_coverage.md).

> **Note on `IK-` prefixes:** the integration and scanner suites embed fixture
> test files whose bodies contain their own `test('<ID>: …')` declarations
> (e.g. `TA-alfkAq-PAR-1`, `VA-FTR-1`, `ALP-aliolU-PAR-7`). Those are scanner
> input data, **not** registered issuekit tests, so the per-test-ID tables below
> list only the real `IK-*` tests (354 total, matching `dart test`). The
> language fixtures (`IK-LANG-*`) embed their own `QK-alfkAH-<P>-LNK-1`-style
> tests as scanner input in the same way. Each such test file carries the
> comment `// issuekit: fixture-ids`, so issuekit's scanners skip it.

## Status Legend

- ✅ Test implemented and passing
- ⬜ Test not yet implemented

## How to run

```bash
cd tom_ai/devops/tom_issue_kit
dart test          # full suite (authoritative)
testkit :test      # tracked run against the latest baseline
```

The authoritative total below (**354 passing**) is the count reported by
`dart test`. Per-file counts are the tests executed from each suite; test IDs
follow the `IK-<AREA>-<n>` convention (e.g. `IK-QI-1`), which is the stable
handle for regression tracking.

---

## Overview

| # | Feature Area | Tests | Status | Test File | ID Prefix |
| --- | --- | --- | --- | --- | --- |
| 1 | [Configuration](#1-configuration) | 24 | 24✅ | `config/issuekit_config_test.dart` | `IK-CFG` |
| 2 | [Executor integration](#2-executor-integration) | 18 | 18✅ | `integration/executor_integration_test.dart` | `IK-INT` |
| 3 | [Issue service](#3-issue-service) | 44 | 44✅ | `services/issue_service_test.dart` | `IK-ANZ`/`IK-ASN`/… |
| 4 | [Test scanner service](#4-test-scanner-service) | 28 | 28✅ | `services/test_scanner_test.dart` | `IK-SCN` |
| 5 | [Output formatter](#5-output-formatter) | 23 | 23✅ | `util/output_formatter_test.dart` | `IK-FMT` |
| 6 | [v2 command executors](#6-v2-command-executors) | 37 | 37✅ | `v2/executor_test.dart` | `IK-EXE-*` |
| 7 | [v2 CLI tool wiring](#7-v2-cli-tool-wiring) | 12 | 12✅ | `v2/issuekit_tool_test.dart` | `IK-CLI` |
| 8 | [v2 traversal executors](#8-v2-traversal-executors) | 28 | 28✅ | `v2/traversal_executor_test.dart` | `IK-EXE-*` |
| 9 | [:run-tests CLI](#9-run-tests-cli) | 6 | 6✅ | `v2/run_tests_cli_test.dart` | `IK-RTCLI` |
| 10 | [Frozen lock guard](#10-frozen-lock-guard) | 4 | 4✅ | `frozen_lock_guard_test.dart` | `FL` |
| 11 | [Option position](#11-option-position) | 5 | 5✅ | `v2/option_position_test.dart` | `F-SCF13` |
| 12 | [Result printing](#12-result-printing) | 5 | 5✅ | `v2/result_printing_test.dart` | `IK-OUT` |
| 13 | [Language fixtures](#13-language-fixtures) | 48 | 48✅ | `integration/language_fixtures_test.dart` | `IK-LANG` |
| 14 | [:sync, :aggregate, :snapshot](#14-sync-aggregate-snapshot) | 14 | 14✅ | `v2/sync_aggregate_test.dart` | `IK-SYN`, `IK-AGG`, `IK-SNP` |
| 15 | [Options and --project](#15-options-and---project) | 7 | 7✅ | `v2/options_test.dart` | `IK-OPTS` |
| 16 | [Issues kept in the quests](#16-issues-kept-in-the-quests) | 17 | 17✅ | `quests/quest_issue_service_test.dart` | `IK-QI` |
| 17 | [Commands on issue items](#17-commands-on-issue-items) | 14 | 14✅ | `v2/quest_issue_commands_test.dart` | `IK-QCMD` |
| 18 | [Intake and the mirror](#18-intake-and-the-mirror) | 12 | 12✅ | `v2/report_intake_test.dart` | `IK-RPT` |
| 19 | [The migration of the old issues](#19-the-migration-of-the-old-issues) | 8 | 8✅ | `v2/migration_test.dart` | `IK-MIG` |
| — | **Total** | **354** | **354✅** | — | — |

---

## 1. Configuration

**Test file:** `test/config/issuekit_config_test.dart` — **ID prefix `IK-CFG`**

Covers `IssuekitConfig` loading/merging: repository resolution, GitHub token
sourcing, defaults, and validation of required fields.

**How to test:** `dart test test/config/issuekit_config_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-CFG-1 | Parse valid config | ✅ | `dart test --name 'IK-CFG-1'` |
| IK-CFG-2 | Parse config with defaults | ✅ | `dart test --name 'IK-CFG-2'` |
| IK-CFG-3 | Return null for missing required fields | ✅ | `dart test --name 'IK-CFG-3'` |
| IK-CFG-4 | Extract owner and repo name from repo string | ✅ | `dart test --name 'IK-CFG-4'` |
| IK-CFG-5 | Owner and repo accessors on config | ✅ | `dart test --name 'IK-CFG-5'` |
| IK-CFG-6 | Parse valid project config | ✅ | `dart test --name 'IK-CFG-6'` |
| IK-CFG-7 | Return null for missing project_id | ✅ | `dart test --name 'IK-CFG-7'` |
| IK-CFG-8 | Validate project ID format: the shared rule of tom_build_base, 2 to 8 upper-case letters and digits | ✅ | `dart test --name 'IK-CFG-8'` |
| IK-CFG-9 | Resolve token from direct value | ✅ | `dart test --name 'IK-CFG-9'` |
| IK-CFG-10 | Resolve token from environment variable | ✅ | `dart test --name 'IK-CFG-10'` |
| IK-CFG-11 | Resolve token from file | ✅ | `dart test --name 'IK-CFG-11'` |
| IK-CFG-12 | Return null when no token available | ✅ | `dart test --name 'IK-CFG-12'` |
| IK-CFG-13 | Parse from map with defaults | ✅ | `dart test --name 'IK-CFG-13'` |
| IK-CFG-14 | Parse from map with custom values | ✅ | `dart test --name 'IK-CFG-14'` |
| IK-CFG-15 | isValid returns true when issueTracking is set | ✅ | `dart test --name 'IK-CFG-15'` |
| IK-CFG-16 | isValid returns false when issueTracking is null | ✅ | `dart test --name 'IK-CFG-16'` |
| IK-CFG-17 | Load from the `issuekit:` section of buildkit_master.yaml | ✅ | `dart test --name 'IK-CFG-17'` |
| IK-CFG-18 | Load project config from the project's buildkit.yaml | ✅ | `dart test --name 'IK-CFG-18'` |
| IK-CFG-19 | Return null when project yaml missing | ✅ | `dart test --name 'IK-CFG-19'` |
| IK-CFG-20 | tom_workspace.yaml is not read | ✅ | `dart test --name 'IK-CFG-20'` |
| IK-CFG-21 | Workspace root: TOM_WORKSPACE_ROOT, nearest buildkit_master.yaml, start directory | ✅ | `dart test --name 'IK-CFG-21'` |
| IK-CFG-22 | tom_project.yaml is not read | ✅ | `dart test --name 'IK-CFG-22'` |
| IK-CFG-23 | tests_clone is read and resolved against the workspace root | ✅ | `dart test --name 'IK-CFG-23'` |
| IK-CFG-24 | token_file expands a leading ~ to the home folder | ✅ | `dart test --name 'IK-CFG-24'` |

## 2. Executor integration

**Test file:** `test/integration/executor_integration_test.dart` — **ID prefix `IK-INT`**

End-to-end integration across executors: workspace scan (`IK-INT-WS`,
`IK-INT-SCN`), parameter resolution (`IK-INT-PRM`) and validation
(`IK-INT-VAL`) using stubbed services. `:aggregate` is tested in
[section 14](#14-sync-aggregate-snapshot).

**How to test:** `dart test test/integration/executor_integration_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-INT-SCN-1 | scans real test files for issue-linked tests | ✅ | `dart test --name 'IK-INT-SCN-1'` |
| IK-INT-SCN-2 | filters by issue id | ✅ | `dart test --name 'IK-INT-SCN-2'` |
| IK-INT-SCN-3 | handles tests across multiple files | ✅ | `dart test --name 'IK-INT-SCN-3'` |
| IK-INT-SCN-4 | returns empty for project with no issue-linked tests | ✅ | `dart test --name 'IK-INT-SCN-4'` |
| IK-INT-VAL-1 | validates project with no issues | ✅ | `dart test --name 'IK-INT-VAL-1'` |
| IK-INT-VAL-2 | detects duplicate test IDs | ✅ | `dart test --name 'IK-INT-VAL-2'` |
| IK-INT-VAL-3 | detects regular/promoted conflicts | ✅ | `dart test --name 'IK-INT-VAL-3'` |
| IK-INT-VAL-4 | --fix removes regular ID when promoted exists | ✅ | `dart test --name 'IK-INT-VAL-4'` |
| IK-INT-VAL-5 | --fix --dry-run does not modify files | ✅ | `dart test --name 'IK-INT-VAL-5'` |
| IK-INT-VAL-6 | with a project_id only the project's own regular ids conflict with a promoted test | ✅ | `dart test --name 'IK-INT-VAL-6'` |
| IK-INT-PRM-1 | promotes regular test ID to issue-linked | ✅ | `dart test --name 'IK-INT-PRM-1'` |
| IK-INT-PRM-2 | --dry-run shows preview without modifying | ✅ | `dart test --name 'IK-INT-PRM-2'` |
| IK-INT-PRM-3 | reports not found when test ID absent | ✅ | `dart test --name 'IK-INT-PRM-3'` |
| IK-INT-WS-1 | scans multiple projects in workspace | ✅ | `dart test --name 'IK-INT-WS-1'` |
| IK-INT-WS-2 | validates each project independently | ✅ | `dart test --name 'IK-INT-WS-2'` |
| IK-INT-WS-3 | handles nested project directories | ✅ | `dart test --name 'IK-INT-WS-3'` |
| IK-INT-E2E-1 | scan → validate → promote workflow | ✅ | `dart test --name 'IK-INT-E2E-1'` |
| IK-INT-E2E-2 | detect conflict → fix workflow | ✅ | `dart test --name 'IK-INT-E2E-2'` |

## 3. Issue service

**Test file:** `test/services/issue_service_test.dart` — **ID prefixes `IK-INIT`,
`IK-ANZ`, `IK-ASN`, `IK-CLS`, `IK-EDT`, `IK-EXP`, `IK-IMP`, `IK-LINK`**

Covers the full issue lifecycle service: init, analyze, assign, close, edit,
export, import, and test-link operations against the GitHub issue tracker.

**How to test:** `dart test test/services/issue_service_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-NEW-1 | creates issue with title only | ✅ | `dart test --name 'IK-NEW-1'` |
| IK-NEW-2 | creates issue with severity | ✅ | `dart test --name 'IK-NEW-2'` |
| IK-NEW-3 | creates issue with context and expected | ✅ | `dart test --name 'IK-NEW-3'` |
| IK-NEW-4 | creates issue with tags | ✅ | `dart test --name 'IK-NEW-4'` |
| IK-NEW-5 | creates issue with reporter | ✅ | `dart test --name 'IK-NEW-5'` |
| IK-NEW-6 | creates issue with --project skips to ASSIGNED | ✅ | `dart test --name 'IK-NEW-6'` |
| IK-SHW-1 | gets issue by number | ✅ | `dart test --name 'IK-SHW-1'` |
| IK-LST-1 | lists all open issues | ✅ | `dart test --name 'IK-LST-1'` |
| IK-LST-2 | lists issues by state | ✅ | `dart test --name 'IK-LST-2'` |
| IK-LST-3 | lists issues by severity | ✅ | `dart test --name 'IK-LST-3'` |
| IK-LST-4 | lists issues including closed | ✅ | `dart test --name 'IK-LST-4'` |
| IK-SRC-1 | searches issues by query | ✅ | `dart test --name 'IK-SRC-1'` |
| IK-SRC-2 | searches in tests repo | ✅ | `dart test --name 'IK-SRC-2'` |
| IK-CLS-1 | closes resolved issue | ✅ | `dart test --name 'IK-CLS-1'` |
| IK-CLS-2 | throws when issue is not resolved | ✅ | `dart test --name 'IK-CLS-2'` |
| IK-ROP-1 | reopens closed issue | ✅ | `dart test --name 'IK-ROP-1'` |
| IK-ROP-2 | reopens with note adds comment | ✅ | `dart test --name 'IK-ROP-2'` |
| IK-EDT-1 | updates issue title | ✅ | `dart test --name 'IK-EDT-1'` |
| IK-EDT-2 | updates issue severity | ✅ | `dart test --name 'IK-EDT-2'` |
| IK-ANZ-1 | analyze without project transitions to ANALYZED | ✅ | `dart test --name 'IK-ANZ-1'` |
| IK-ANZ-2 | analyze with project transitions to ASSIGNED and creates test entry | ✅ | `dart test --name 'IK-ANZ-2'` |
| IK-ANZ-3 | analysis comment contains root cause and note | ✅ | `dart test --name 'IK-ANZ-3'` |
| IK-ASN-1 | assigns issue to project and creates test entry | ✅ | `dart test --name 'IK-ASN-1'` |
| IK-ASN-2 | assign with module and assignee | ✅ | `dart test --name 'IK-ASN-2'` |
| IK-ASN-3 | test entry includes module label when specified | ✅ | `dart test --name 'IK-ASN-3'` |
| IK-RSV-1 | resolves verifying issue to RESOLVED | ✅ | `dart test --name 'IK-RSV-1'` |
| IK-RSV-2 | throws if issue is not in VERIFYING state | ✅ | `dart test --name 'IK-RSV-2'` |
| IK-RSV-3 | resolution comment contains fix and note | ✅ | `dart test --name 'IK-RSV-3'` |
| IK-SUM-1 | aggregates issues by state, severity, project | ✅ | `dart test --name 'IK-SUM-1'` |
| IK-SUM-2 | returns empty summary for no issues | ✅ | `dart test --name 'IK-SUM-2'` |
| IK-INIT-1 | creates labels in both repos | ✅ | `dart test --name 'IK-INIT-1'` |
| IK-INIT-2 | creates labels only in issues repo | ✅ | `dart test --name 'IK-INIT-2'` |
| IK-INIT-3 | skips existing labels without force | ✅ | `dart test --name 'IK-INIT-3'` |
| IK-LINK-1 | posts link comment with test ID | ✅ | `dart test --name 'IK-LINK-1'` |
| IK-EXP-1 | exports issues from issues repo | ✅ | `dart test --name 'IK-EXP-1'` |
| IK-EXP-2 | exports from tests repo with filters | ✅ | `dart test --name 'IK-EXP-2'` |
| IK-SNAP-1 | creates full snapshot of both repos | ✅ | `dart test --name 'IK-SNAP-1'` |
| IK-SNAP-2 | issues-only snapshot skips tests | ✅ | `dart test --name 'IK-SNAP-2'` |
| IK-RUNTESTS-1 | dispatches the workflow when Actions is on | ✅ | `dart test --name 'IK-RUNTESTS-1'` |
| IK-RUNTESTS-2 | Actions off: refused, nothing dispatched | ✅ | `dart test --name 'IK-RUNTESTS-2'` |
| IK-RUNTESTS-3 | wait finds the dispatched run and polls it to completion | ✅ | `dart test --name 'IK-RUNTESTS-3'` |
| IK-IMP-1 | creates issues from entries | ✅ | `dart test --name 'IK-IMP-1'` |
| IK-IMP-2 | dry-run returns empty without creating | ✅ | `dart test --name 'IK-IMP-2'` |
| IK-UPD-STATE-1 | updateIssue(state:) replaces the state label and keeps severity, project and free tags | ✅ | `dart test --name 'IK-UPD-STATE-1'` |

## 4. Test scanner service

**Test file:** `test/services/test_scanner_test.dart` — **ID prefixes `IK-SCN`,
`IK-SCN-GRM`, `IK-SCN-BL`, `IK-SCN-ISS`, `IK-SCN-PB`, `IK-SCN-ST`**

Scans the test sources of every language for IDs and issue linkage
(`IK-SCN`), reads the test-id grammar (`-GRM`), filters by issue (`-ISS`), reads the latest baseline (`-BL`),
parses it (`-PB`) and finds a test's status in it by ID or runner name
(`-ST`).

**How to test:** `dart test test/services/test_scanner_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-SCN-1 | finds issue-linked test IDs in test files | ✅ | `dart test --name 'IK-SCN-1'` |
| IK-SCN-2 | finds regular (non-issue-linked) test IDs | ✅ | `dart test --name 'IK-SCN-2'` |
| IK-SCN-3 | returns empty when no test directory exists | ✅ | `dart test --name 'IK-SCN-3'` |
| IK-SCN-4 | scans recursively through test subdirectories | ✅ | `dart test --name 'IK-SCN-4'` |
| IK-SCN-5 | ignores non-test dart files | ✅ | `dart test --name 'IK-SCN-5'` |
| IK-SCN-6 | detects group-level test IDs | ✅ | `dart test --name 'IK-SCN-6'` |
| IK-SCN-7 | walks the test sources of every language, not into dependencies, build output, hidden folders or nested projects | ✅ | `dart test --name 'IK-SCN-7'` |
| IK-SCN-8 | build-output names are skipped directly under the project only; deeper they are ordinary test folders | ✅ | `dart test --name 'IK-SCN-8'` |
| IK-SCN-9 | a stub, the issue id alone, is read as the issue's test still to be written | ✅ | `dart test --name 'IK-SCN-9'` |
| IK-SCN-GRM-1 | an issue-linked id is its issue id and module part (a clash letter, a stub) | ✅ | `dart test --name 'IK-SCN-GRM-1'` |
| IK-SCN-GRM-2 | a regular id and the old issue form `<PROJECT_ID>-<number>-<part>` are regular | ✅ | `dart test --name 'IK-SCN-GRM-2'` |
| IK-SCN-GRM-3 | every letter of the date code is read (`äñößü`, `ÄÖÜ`, `Œœ`) | ✅ | `dart test --name 'IK-SCN-GRM-3'` |
| IK-SCN-GRM-4 | the scanner reads the special letters in a name and a marker | ✅ | `dart test --name 'IK-SCN-GRM-4'` |
| IK-SCN-GRM-5 | a date code out of its alphabets is no issue id; module parts | ✅ | `dart test --name 'IK-SCN-GRM-5'` |
| IK-SCN-GRM-6 | a file marked `issuekit: fixture-ids` is not scanned | ✅ | `dart test --name 'IK-SCN-GRM-6'` |
| IK-SCN-ISS-1 | returns only tests matching the issue id | ✅ | `dart test --name 'IK-SCN-ISS-1'` |
| IK-SCN-ISS-2 | returns empty when no tests match issue | ✅ | `dart test --name 'IK-SCN-ISS-2'` |
| IK-SCN-BL-1 | reads the most recent baseline file | ✅ | `dart test --name 'IK-SCN-BL-1'` |
| IK-SCN-BL-2 | returns null when no baselines exist | ✅ | `dart test --name 'IK-SCN-BL-2'` |
| IK-SCN-BL-3 | returns null when doc directory does not exist | ✅ | `dart test --name 'IK-SCN-BL-3'` |
| IK-SCN-BL-4 | reads testlog/ (where testkit writes baselines) before doc/ | ✅ | `dart test --name 'IK-SCN-BL-4'` |
| IK-SCN-PB-1 | parses baseline CSV into ID-status map | ✅ | `dart test --name 'IK-SCN-PB-1'` |
| IK-SCN-PB-2 | handles quoted fields with commas | ✅ | `dart test --name 'IK-SCN-PB-2'` |
| IK-SCN-PB-3 | returns empty for minimal input | ✅ | `dart test --name 'IK-SCN-PB-3'` |
| IK-SCN-PB-4 | keys rows without an ID by groups and description, reads doubled quotes, stops at the end of the table | ✅ | `dart test --name 'IK-SCN-PB-4'` |
| IK-SCN-ST-1 | the row with the ID wins; without an identifier no row by name is taken | ✅ | `dart test --name 'IK-SCN-ST-1'` |
| IK-SCN-ST-2 | the runners' spellings of a name (Go subtests, Rust paths, pytest parameters, JUnit `()`, Google Test suites) | ✅ | `dart test --name 'IK-SCN-ST-2'` |
| IK-SCN-ST-3 | several rows give the first that is not OK | ✅ | `dart test --name 'IK-SCN-ST-3'` |

## 5. Output formatter

**Test file:** `test/util/output_formatter_test.dart` — **ID prefix `IK-FMT`**

`OutputFormat`/`OutputSpec` parsing (incl. the `text`→`plain` and
`markdown`→`md` aliases and the first-colon `<format>:<file>` split) and
per-format rendering. See the cross-tool
[CLI Output Formats contract](../../../basics/tom_build_base/doc/cli_output_formats.md).

**How to test:** `dart test test/util/output_formatter_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-FMT-1 | Parse format without filename | ✅ | `dart test --name 'IK-FMT-1'` |
| IK-FMT-2 | Parse format with filename | ✅ | `dart test --name 'IK-FMT-2'` |
| IK-FMT-3 | Parse all format types | ✅ | `dart test --name 'IK-FMT-3'` |
| IK-FMT-4 | Return null for invalid format | ✅ | `dart test --name 'IK-FMT-4'` |
| IK-FMT-5 | Handle filename with colon | ✅ | `dart test --name 'IK-FMT-5'` |
| IK-FMT-6 | Format plain text table | ✅ | `dart test --name 'IK-FMT-6'` |
| IK-FMT-7 | Format table without headers | ✅ | `dart test --name 'IK-FMT-7'` |
| IK-FMT-8 | Handle empty table | ✅ | `dart test --name 'IK-FMT-8'` |
| IK-FMT-9 | Format CSV with headers | ✅ | `dart test --name 'IK-FMT-9'` |
| IK-FMT-10 | Escape CSV values with commas | ✅ | `dart test --name 'IK-FMT-10'` |
| IK-FMT-11 | Escape CSV values with quotes | ✅ | `dart test --name 'IK-FMT-11'` |
| IK-FMT-12 | Escape CSV values with newlines | ✅ | `dart test --name 'IK-FMT-12'` |
| IK-FMT-13 | Format JSON with pretty print | ✅ | `dart test --name 'IK-FMT-13'` |
| IK-FMT-14 | Format JSON compact | ✅ | `dart test --name 'IK-FMT-14'` |
| IK-FMT-15 | Format JSON list | ✅ | `dart test --name 'IK-FMT-15'` |
| IK-FMT-16 | Format Markdown table | ✅ | `dart test --name 'IK-FMT-16'` |
| IK-FMT-17 | Format Markdown with alignment | ✅ | `dart test --name 'IK-FMT-17'` |
| IK-FMT-18 | Escape pipe in Markdown cells | ✅ | `dart test --name 'IK-FMT-18'` |
| IK-FMT-19 | Parse severity strings | ✅ | `dart test --name 'IK-FMT-19'` |
| IK-FMT-20 | Severity display names | ✅ | `dart test --name 'IK-FMT-20'` |
| IK-FMT-21 | Parse issue state strings | ✅ | `dart test --name 'IK-FMT-21'` |
| IK-FMT-22 | Issue state label names | ✅ | `dart test --name 'IK-FMT-22'` |
| IK-FMT-23 | Issue state display names | ✅ | `dart test --name 'IK-FMT-23'` |

## 6. v2 command executors

**Test file:** `test/v2/executor_test.dart` — **ID prefix `IK-EXE-*`**

The executors of the commands on the GitHub repositories (export `IK-EXE-EXP`,
import `IK-EXE-IMP`, init `IK-EXE-INIT`, snapshot `IK-EXE-SNP`, run-tests
`IK-EXE-RT`) plus the `createIssuekitExecutors` factory (`IK-EXE-FAC`).
Verifies command→executor wiring, argument handling, and `ItemResult`
outcomes. The commands on issue items are tested in
[section 17](#17-commands-on-issue-items).

**How to test:** `dart test test/v2/executor_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-EXE-EXP-1 | exports the issues (JSON to stdout) | ✅ | `dart test --name 'IK-EXE-EXP-1'` |
| IK-EXE-EXP-2 | passes filters to service | ✅ | `dart test --name 'IK-EXE-EXP-2'` |
| IK-EXE-EXP-3 | fails on service exception | ✅ | `dart test --name 'IK-EXE-EXP-3'` |
| IK-EXE-IMP-1 | fails when file not found | ✅ | `dart test --name 'IK-EXE-IMP-1'` |
| IK-EXE-IMP-2 | fails without file path | ✅ | `dart test --name 'IK-EXE-IMP-2'` |
| IK-EXE-IMP-3 | reports dry-run in message | ✅ | `dart test --name 'IK-EXE-IMP-3'` |
| IK-EXE-INIT-1 | initializes labels on success | ✅ | `dart test --name 'IK-EXE-INIT-1'` |
| IK-EXE-INIT-2 | passes repo and force options | ✅ | `dart test --name 'IK-EXE-INIT-2'` |
| IK-EXE-INIT-3 | fails on service exception | ✅ | `dart test --name 'IK-EXE-INIT-3'` |
| IK-EXE-SNP-1 | creates snapshot on success | ✅ | `dart test --name 'IK-EXE-SNP-1'` |
| IK-EXE-SNP-2 | passes filter options | ✅ | `dart test --name 'IK-EXE-SNP-2'` |
| IK-EXE-SNP-3 | fails on service exception | ✅ | `dart test --name 'IK-EXE-SNP-3'` |
| IK-EXE-RT-1 | runs testkit :test over the workspace by default | ✅ | `dart test --name 'IK-EXE-RT-1'` |
| IK-EXE-RT-2 | a failing local run fails; a missing testkit is named | ✅ | `dart test --name 'IK-EXE-RT-2'` |
| IK-EXE-RT-3 | --wait/--workflow/--ref need --github | ✅ | `dart test --name 'IK-EXE-RT-3'` |
| IK-EXE-RT-4 | --github dispatches the workflow | ✅ | `dart test --name 'IK-EXE-RT-4'` |
| IK-EXE-RT-5 | --github refused when Actions is off | ✅ | `dart test --name 'IK-EXE-RT-5'` |
| IK-EXE-RT-6 | --github --wait reports the conclusion | ✅ | `dart test --name 'IK-EXE-RT-6'` |
| IK-EXE-RT-7 | dry run names what it would do | ✅ | `dart test --name 'IK-EXE-RT-7'` |
| IK-EXE-EXP-4 | --state filter passed to service | ✅ | `dart test --name 'IK-EXE-EXP-4'` |
| IK-EXE-EXP-5 | --tags with comma-separated parsing | ✅ | `dart test --name 'IK-EXE-EXP-5'` |
| IK-EXE-EXP-6 | empty export result | ✅ | `dart test --name 'IK-EXE-EXP-6'` |
| IK-EXE-EXP-7 | default options verified | ✅ | `dart test --name 'IK-EXE-EXP-7'` |
| IK-EXE-EXP-8 | --output required; unknown format refused; nothing fetched | ✅ | `dart test --name 'IK-EXE-EXP-8'` |
| IK-EXE-EXP-9 | `json:<file>` writes the file and says so | ✅ | `dart test --name 'IK-EXE-EXP-9'` |
| IK-EXE-EXP-10 | csv and md to stdout with a header row | ✅ | `dart test --name 'IK-EXE-EXP-10'` |
| IK-EXE-EXP-11 | dry run names what it would write | ✅ | `dart test --name 'IK-EXE-EXP-11'` |
| IK-EXE-IMP-4 | successful import from JSON file | ✅ | `dart test --name 'IK-EXE-IMP-4'` |
| IK-EXE-IMP-6 | --repo option passed to service | ✅ | `dart test --name 'IK-EXE-IMP-6'` |
| IK-EXE-IMP-7 | IssueServiceException during import | ✅ | `dart test --name 'IK-EXE-IMP-7'` |
| IK-EXE-IMP-9 | empty JSON file imports zero entries | ✅ | `dart test --name 'IK-EXE-IMP-9'` |
| IK-EXE-INIT-4 | default options verified | ✅ | `dart test --name 'IK-EXE-INIT-4'` |
| IK-EXE-SNP-4 | tests-only filter | ✅ | `dart test --name 'IK-EXE-SNP-4'` |
| IK-EXE-SNP-5 | default options verified | ✅ | `dart test --name 'IK-EXE-SNP-5'` |
| IK-EXE-FAC-1 | creates all executors matching commands | ✅ | `dart test --name 'IK-EXE-FAC-1'` |
| IK-EXE-FAC-2 | wired executors have correct types | ✅ | `dart test --name 'IK-EXE-FAC-2'` |
| IK-EXE-FAC-3 | traversal executors have correct types | ✅ | `dart test --name 'IK-EXE-FAC-3'` |

## 7. v2 CLI tool wiring

**Test file:** `test/v2/issuekit_tool_test.dart` — **ID prefixes `IK-CLI`,
`IK-CLI-NEG`**

Verifies the v2 `ToolDefinition`/`ToolRunner` wiring (commands, options,
help/version) built on `tom_build_base`, including negative/argument-error
cases (`IK-CLI-NEG`).

**How to test:** `dart test test/v2/issuekit_tool_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-CLI-1 | Tool has correct name and version | ✅ | `dart test --name 'IK-CLI-1'` |
| IK-CLI-2 | Tool has all required commands | ✅ | `dart test --name 'IK-CLI-2'` |
| IK-CLI-3 | All commands have descriptions | ✅ | `dart test --name 'IK-CLI-3'` |
| IK-CLI-4 | Project traversal commands are marked correctly | ✅ | `dart test --name 'IK-CLI-4'` |
| IK-CLI-5 | Navigation features are configured correctly | ✅ | `dart test --name 'IK-CLI-5'` |
| IK-CLI-6 | :new command has required options | ✅ | `dart test --name 'IK-CLI-6'` |
| IK-CLI-7 | :list command has required options | ✅ | `dart test --name 'IK-CLI-7'` |
| IK-CLI-8 | :scan command has required options | ✅ | `dart test --name 'IK-CLI-8'` |
| IK-CLI-9 | :sync command has required options | ✅ | `dart test --name 'IK-CLI-9'` |
| IK-CLI-10 | All commands have executors | ✅ | `dart test --name 'IK-CLI-10'` |
| IK-CLI-11 | Executor count matches command count | ✅ | `dart test --name 'IK-CLI-11'` |
| IK-CLI-NEG01 | Tool definition does not register macro/define | ✅ | `dart test --name 'IK-CLI-NEG01'` |

## 8. v2 traversal executors

**Test file:** `test/v2/traversal_executor_test.dart` — **ID prefix `IK-EXE-*`**

Traversal-mode executors that operate across scanned projects: promotion
(`IK-EXE-PRM`), scan (`IK-EXE-SCN`) and validation (`IK-EXE-VAL`). `:sync` and `:aggregate` are tested in
[section 14](#14-sync-aggregate-snapshot).

**How to test:** `dart test test/v2/traversal_executor_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-EXE-SCN-1 | finds issue-linked tests in project | ✅ | `dart test --name 'IK-EXE-SCN-1'` |
| IK-EXE-SCN-2 | filters by issue id | ✅ | `dart test --name 'IK-EXE-SCN-2'` |
| IK-EXE-SCN-3 | returns empty when no issue-linked tests | ✅ | `dart test --name 'IK-EXE-SCN-3'` |
| IK-EXE-SCN-4 | marks a stub, the issue id alone | ✅ | `dart test --name 'IK-EXE-SCN-4'` |
| IK-EXE-PRM-1 | promotes test ID with dry-run | ✅ | `dart test --name 'IK-EXE-PRM-1'` |
| IK-EXE-PRM-2 | applies the rename and records the id in the issue's entry for the project | ✅ | `dart test --name 'IK-EXE-PRM-2'` |
| IK-EXE-PRM-3 | reports not found in project | ✅ | `dart test --name 'IK-EXE-PRM-3'` |
| IK-EXE-PRM-4 | fails when missing test-id | ✅ | `dart test --name 'IK-EXE-PRM-4'` |
| IK-EXE-PRM-5 | fails when missing --issue | ✅ | `dart test --name 'IK-EXE-PRM-5'` |
| IK-EXE-PRM-6 | refuses a test that is already an issue's | ✅ | `dart test --name 'IK-EXE-PRM-6'` |
| IK-EXE-PRM-7 | handles multiple occurrences in file | ✅ | `dart test --name 'IK-EXE-PRM-7'` |
| IK-EXE-PRM-8 | refuses a module part the issue has in another project; `--as` takes another | ✅ | `dart test --name 'IK-EXE-PRM-8'` |
| IK-EXE-PRM-9 | refuses an issue id that does not resolve and a part out of the grammar | ✅ | `dart test --name 'IK-EXE-PRM-9'` |
| IK-EXE-VAL-1 | validates clean project | ✅ | `dart test --name 'IK-EXE-VAL-1'` |
| IK-EXE-VAL-2 | detects duplicate project-specific IDs | ✅ | `dart test --name 'IK-EXE-VAL-2'` |
| IK-EXE-VAL-3 | detects regular+promoted conflict | ✅ | `dart test --name 'IK-EXE-VAL-3'` |
| IK-EXE-VAL-4 | returns empty for no tests | ✅ | `dart test --name 'IK-EXE-VAL-4'` |
| IK-EXE-VAL-6 | reports both errors and warnings together | ✅ | `dart test --name 'IK-EXE-VAL-6'` |
| IK-EXE-VAL-8 | reports multiple duplicate groups separately | ✅ | `dart test --name 'IK-EXE-VAL-8'` |
| IK-EXE-VAL-9 | multiple conflicts reported separately | ✅ | `dart test --name 'IK-EXE-VAL-9'` |
| IK-EXE-VAL-11 | --fix with dry-run reports would-remove | ✅ | `dart test --name 'IK-EXE-VAL-11'` |
| IK-EXE-VAL-12 | --fix applies to source file | ✅ | `dart test --name 'IK-EXE-VAL-12'` |
| IK-EXE-VAL-13 | --fix without conflicts has no fixes | ✅ | `dart test --name 'IK-EXE-VAL-13'` |
| IK-EXE-SCN-5 | a positional that is no issue id filters to nothing of it | ✅ | `dart test --name 'IK-EXE-SCN-5'` |
| IK-EXE-SCN-6 | output contains relative file paths | ✅ | `dart test --name 'IK-EXE-SCN-6'` |
| IK-EXE-SCN-7 | output contains line numbers | ✅ | `dart test --name 'IK-EXE-SCN-7'` |
| IK-EXE-FAC-TRV-1 | factory accepts custom TestScanner | ✅ | `dart test --name 'IK-EXE-FAC-TRV-1'` |
| IK-EXE-FAC-TRV-2 | factory creates default TestScanner | ✅ | `dart test --name 'IK-EXE-FAC-TRV-2'` |

## 9. :run-tests CLI

**Test file:** `test/v2/run_tests_cli_test.dart` (runs `bin/issuekit.dart` in a temporary workspace without a GitHub token)

| ID | Description | Status | Run |
| --- | --- | --- | --- |
| IK-RTCLI-1 | a local `:run-tests` needs no token and no `issuekit:` section | ✅ | `dart test --name 'IK-RTCLI-1'` |
| IK-RTCLI-2 | `:run-tests --github` still needs the token | ✅ | `dart test --name 'IK-RTCLI-2'` |
| IK-RTCLI-3 | `:scan` and `:promote` need no token and no `issuekit:` section | ✅ | `dart test --name 'IK-RTCLI-3'` |
| IK-RTCLI-4 | a command that reaches a tracker (`:export`, `:sync`) still needs the token, also beside a workspace-only one | ✅ | `dart test --name 'IK-RTCLI-4'` |
| IK-RTCLI-5 | `:scan --state` reads the tracker, so it needs the token | ✅ | `dart test --name 'IK-RTCLI-5'` |
| IK-RTCLI-6 | the commands on issue items need no token and no `issuekit:` section (`:new`, `:list` on a fixture `_ai`) | ✅ | `dart test --name 'IK-RTCLI-6'` |

---

## 10. Frozen lock guard

**Test file:** `test/frozen_lock_guard_test.dart` (moved here from tom_build when
that package was retired). It judges this machine's live locks of every package
in the repository except one marked archived (a `tom_skip.yaml`): no undeclared
path resolution, no lock behind a version already in the pub cache, every
exception and held-back range still needed.

| ID | Test | Status | Command |
| --- | --- | --- | --- |
| FL-1 | no undeclared path resolution | ✅ | `dart test --name 'FL-1'` |
| FL-2 | no lock is behind a version already in the pub cache | ✅ | `dart test --name 'FL-2'` |
| FL-3 | every exception is still load-bearing | ✅ | `dart test --name 'FL-3'` |
| FL-4 | every held-back range still holds a lock back | ✅ | `dart test --name 'FL-4'` |

## 11. Option position

**Test file:** `test/v2/option_position_test.dart` (`F-SCF13-*`): an issuekit option means the same before and after its command name; no executor reads `extraOptions` directly; `--project` (`-p`) reaches the commands that visit no projects (`F-SCF13-5`).

## 12. Result printing

**Test file:** `test/v2/result_printing_test.dart` (`IK-OUT-1..5`): the commands that visit no projects print the messages of their results; an empty `:list` says so; a failure without items prints `Error:` and its message.

## 13. Language fixtures

**Test file:** `test/integration/language_fixtures_test.dart` — **ID prefix `IK-LANG`**

A fixture project per language testkit runs (Dart, Flutter, Go, Rust, Python,
Java, Kotlin, Scala, JavaScript, TypeScript, C, C++), each with its project
files, a test source that writes the IDs the way its frameworks do (in a
free-text name, or a `test-id:` marker comment) and a testkit baseline in
`testlog/` that lists the tests as its runner reports them; the issues are items
of the quest `qk` (one closed and archived). Each command runs
through issuekit's real traversal, so the project's nature must be one the
command visits.

**How to test:** `dart test test/integration/language_fixtures_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-LANG-DART-1 | Dart: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-DART-1'` |
| IK-LANG-DART-2 | Dart: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-DART-2'` |
| IK-LANG-DART-3 | Dart: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-DART-3'` |
| IK-LANG-DART-4 | Dart: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-DART-4'` |
| IK-LANG-FLUTTER-1 | Flutter: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-FLUTTER-1'` |
| IK-LANG-FLUTTER-2 | Flutter: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-FLUTTER-2'` |
| IK-LANG-FLUTTER-3 | Flutter: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-FLUTTER-3'` |
| IK-LANG-FLUTTER-4 | Flutter: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-FLUTTER-4'` |
| IK-LANG-GO-1 | Go: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-GO-1'` |
| IK-LANG-GO-2 | Go: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-GO-2'` |
| IK-LANG-GO-3 | Go: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-GO-3'` |
| IK-LANG-GO-4 | Go: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-GO-4'` |
| IK-LANG-RUST-1 | Rust: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-RUST-1'` |
| IK-LANG-RUST-2 | Rust: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-RUST-2'` |
| IK-LANG-RUST-3 | Rust: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-RUST-3'` |
| IK-LANG-RUST-4 | Rust: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-RUST-4'` |
| IK-LANG-PYTHON-1 | Python: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-PYTHON-1'` |
| IK-LANG-PYTHON-2 | Python: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-PYTHON-2'` |
| IK-LANG-PYTHON-3 | Python: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-PYTHON-3'` |
| IK-LANG-PYTHON-4 | Python: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-PYTHON-4'` |
| IK-LANG-JAVA-1 | Java: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-JAVA-1'` |
| IK-LANG-JAVA-2 | Java: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-JAVA-2'` |
| IK-LANG-JAVA-3 | Java: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-JAVA-3'` |
| IK-LANG-JAVA-4 | Java: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-JAVA-4'` |
| IK-LANG-KOTLIN-1 | Kotlin: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-KOTLIN-1'` |
| IK-LANG-KOTLIN-2 | Kotlin: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-KOTLIN-2'` |
| IK-LANG-KOTLIN-3 | Kotlin: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-KOTLIN-3'` |
| IK-LANG-KOTLIN-4 | Kotlin: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-KOTLIN-4'` |
| IK-LANG-SCALA-1 | Scala: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-SCALA-1'` |
| IK-LANG-SCALA-2 | Scala: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-SCALA-2'` |
| IK-LANG-SCALA-3 | Scala: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-SCALA-3'` |
| IK-LANG-SCALA-4 | Scala: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-SCALA-4'` |
| IK-LANG-JAVASCRIPT-1 | JavaScript: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-JAVASCRIPT-1'` |
| IK-LANG-JAVASCRIPT-2 | JavaScript: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-JAVASCRIPT-2'` |
| IK-LANG-JAVASCRIPT-3 | JavaScript: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-JAVASCRIPT-3'` |
| IK-LANG-JAVASCRIPT-4 | JavaScript: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-JAVASCRIPT-4'` |
| IK-LANG-TYPESCRIPT-1 | TypeScript: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-TYPESCRIPT-1'` |
| IK-LANG-TYPESCRIPT-2 | TypeScript: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-TYPESCRIPT-2'` |
| IK-LANG-TYPESCRIPT-3 | TypeScript: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-TYPESCRIPT-3'` |
| IK-LANG-TYPESCRIPT-4 | TypeScript: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-TYPESCRIPT-4'` |
| IK-LANG-C-1 | C: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-C-1'` |
| IK-LANG-C-2 | C: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-C-2'` |
| IK-LANG-C-3 | C: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-C-3'` |
| IK-LANG-C-4 | C: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-C-4'` |
| IK-LANG-CPP-1 | C++: `:scan` finds the issue-linked tests: a module part, a stub, an archived issue's test; the old form is regular | ✅ | `dart test --name 'IK-LANG-CPP-1'` |
| IK-LANG-CPP-2 | C++: `:sync` matches the baseline rows of its runner (testlog/) | ✅ | `dart test --name 'IK-LANG-CPP-2'` |
| IK-LANG-CPP-3 | C++: `:promote` rewrites the ID in the source, not the longer ID it is a prefix of | ✅ | `dart test --name 'IK-LANG-CPP-3'` |
| IK-LANG-CPP-4 | C++: `:validate` resolves every issue-linked id, the archived issue's too | ✅ | `dart test --name 'IK-LANG-CPP-4'` |

## 14. :sync, :aggregate, :snapshot

**Test file:** `test/v2/sync_aggregate_test.dart` — **ID prefixes `IK-SYN`, `IK-AGG`, `IK-SNP`**

The real scanner on a temporary workspace (a Dart and a Go project, testkit
baselines in `testlog/`, the issue items of the quest `alpha`), each command run
through issuekit's ToolRunner traversal; `:snapshot` on IssueService over
tom_github_api's `FakeGitHubServer`.

**How to test:** `dart test test/v2/sync_aggregate_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-SYN-1 | the Sync Report suggests only the moves the tests call for | ✅ | `dart test --name 'IK-SYN-1'` |
| IK-SYN-2 | an issue in testing whose reproduction test still fails is left alone, also with --auto | ✅ | `dart test --name 'IK-SYN-2'` |
| IK-SYN-3 | --auto makes the moves by the tool: a regression is reopened, the others take their new status | ✅ | `dart test --name 'IK-SYN-3'` |
| IK-SYN-4 | --auto under -n applies nothing | ✅ | `dart test --name 'IK-SYN-4'` |
| IK-SYN-5 | an archived closed issue whose test fails is a regression, reopened into its live file; an id that names no issue is named | ✅ | `dart test --name 'IK-SYN-5'` |
| IK-SYN-6 | a verifying issue whose test fails again goes back to testing | ✅ | `dart test --name 'IK-SYN-6'` |
| IK-AGG-1 | one row per linked test, one column per run across the projects, the changes between the last two results | ✅ | `dart test --name 'IK-AGG-1'` |
| IK-AGG-2 | with a tests clone it writes the consolidated baseline and the regression report | ✅ | `dart test --name 'IK-AGG-2'` |
| IK-AGG-3 | -n writes nothing and says what it would write | ✅ | `dart test --name 'IK-AGG-3'` |
| IK-AGG-4 | --output writes the table in a format, to a file when named | ✅ | `dart test --name 'IK-AGG-4'` |
| IK-AGG-5 | an unknown --output is refused | ✅ | `dart test --name 'IK-AGG-5'` |
| IK-SNP-1 | writes the issues and the test entries into the tests clone, in the documented form | ✅ | `dart test --name 'IK-SNP-1'` |
| IK-SNP-2 | --output names the folder; --issues-only writes the issues only; without a folder or under -n nothing is written | ✅ | `dart test --name 'IK-SNP-2'` |
| IK-SNP-3 | :import recreates the issues of a snapshot file | ✅ | `dart test --name 'IK-SNP-3'` |

## 15. Options and --project

**Test file:** `test/v2/options_test.dart` — **ID prefix `IK-OPTS`**

Each option through issuekit's real parser and ToolRunner, IssueService on
tom_github_api's `FakeGitHubServer`, the `--project` resolver on a temporary
workspace.

**How to test:** `dart test test/v2/options_test.dart`.

| ID | Feature | Status | How to Test |
| --- | --- | --- | --- |
| IK-OPTS-1 | `:list --output` writes the issues in a format, to a file when named; `--repo tests` lists the test entries | ✅ | `dart test --name 'IK-OPTS-1'` |
| IK-OPTS-2 | `:search --output` writes the matches in a format | ✅ | `dart test --name 'IK-OPTS-2'` |
| IK-OPTS-3 | `:summary --output` gives the counts as JSON or rows, and the dashboard as plain | ✅ | `dart test --name 'IK-OPTS-3'` |
| IK-OPTS-4 | `:scan --output` writes every project's tests as one table after the traversal | ✅ | `dart test --name 'IK-OPTS-4'` |
| IK-OPTS-5 | `:scan --state` keeps the tests of the issues at that flow status, read from the issue items | ✅ | `dart test --name 'IK-OPTS-5'` |
| IK-OPTS-6 | `:edit --module` and `--project` move the test entry; an issue without one changes nothing | ✅ | `dart test --name 'IK-OPTS-6'` |
| IK-OPTS-7 | `--project` takes a project's id, name or folder name and stores its `project_id`; anything else is refused | ✅ | `dart test --name 'IK-OPTS-7'` |

---

## 16. Issues kept in the quests

**Test file:** `test/quests/quest_issue_service_test.dart` (`QuestIssueService`, the id alphabets, the issue flow, on a fixture `_ai` with the quests `alpha` (product `parser`) and `beta` and the retired quest `gone`)

| ID | Description | Status | Run |
| --- | --- | --- | --- |
| IK-QI-1 | each position of the date code and its alphabet (code-point order, days 27–31, minute and second 0–59, the round trip, a year out of range) | ✅ | `dart test --name 'IK-QI-1'` |
| IK-QI-2 | allocation appends a clash letter, also on a clash that differs only in case; an id's parts | ✅ | `dart test --name 'IK-QI-2'` |
| IK-QI-3 | `create` writes the issue item in the product's file or the quest's own, its flow at `new`; an unknown product and a retired quest are refused | ✅ | `dart test --name 'IK-QI-3'` |
| IK-QI-4 | every transition of the flow, to `closed` and the core status `completed` | ✅ | `dart test --name 'IK-QI-4'` |
| IK-QI-5 | a transition the flow does not have, or by the wrong actor, is refused and changes nothing | ✅ | `dart test --name 'IK-QI-5'` |
| IK-QI-6 | `duplicate` names its original, `wontfix` cancels, a note goes into notes, a reopen clears `duplicate_of` | ✅ | `dart test --name 'IK-QI-6'` |
| IK-QI-7 | `archive` moves ended issues to the `-archived` file and the id still resolves there; an open issue is refused | ✅ | `dart test --name 'IK-QI-7'` |
| IK-QI-8 | reopening an archived issue moves it back to the live file | ✅ | `dart test --name 'IK-QI-8'` |
| IK-QI-9 | an id resolves by its key: a retired quest's id resolves to its quest, an unknown key does not | ✅ | `dart test --name 'IK-QI-9'` |
| IK-QI-10 | `moveIssue` moves an issue between a product's file and the quest's own, keeping its id | ✅ | `dart test --name 'IK-QI-10'` |
| IK-QI-11 | `renameIssue` keeps the old id in notes, follows `duplicate_of`, refuses a taken or foreign id | ✅ | `dart test --name 'IK-QI-11'` |
| IK-QI-12 | `assign` adds a test entry per project and moves `new` to `assigned`; `link` records candidate and change items | ✅ | `dart test --name 'IK-QI-12'` |
| IK-QI-13 | `edit` sets the fields given; an empty title is refused | ✅ | `dart test --name 'IK-QI-13'` |
| IK-QI-14 | `validate`: a clean workspace has no findings | ✅ | `dart test --name 'IK-QI-14'` |
| IK-QI-15 | `validate`: ids clashing ignoring case, an issue in a todo file, a foreign key, a missing flow | ✅ | `dart test --name 'IK-QI-15'` |
| IK-QI-16 | `validate`: a key held twice or equal to a project id; a quest without a key | ✅ | `dart test --name 'IK-QI-16'` |
| IK-QI-17 | the bundled issue flow is the workspace's `_ai/processes/issue/issue.flow.yaml`, both read as a valid facet; a non-reopen exit from an end status is refused | ✅ | `dart test --name 'IK-QI-17'` |

## 17. Commands on issue items

**Test file:** `test/v2/quest_issue_commands_test.dart` (every command through issuekit's parser and `ToolRunner` on the fixture of `test/helpers/quest_fixture.dart`)

| ID | Description | Status | Run |
| --- | --- | --- | --- |
| IK-QCMD-1 | `:new` needs a quest, writes the product's file, refuses an unknown product; `-n` writes nothing | ✅ | `dart test --name 'IK-QCMD-1'` |
| IK-QCMD-2 | the transition commands move the flow; a refused move fails with its reason; `--by` is checked | ✅ | `dart test --name 'IK-QCMD-2'` |
| IK-QCMD-3 | `:duplicate` names its original, `:wontfix` ends the issue, `:status` moves by name | ✅ | `dart test --name 'IK-QCMD-3'` |
| IK-QCMD-4 | `:archive` moves ended issues; `:list --archived`; `:reopen` brings an archived one back | ✅ | `dart test --name 'IK-QCMD-4'` |
| IK-QCMD-5 | `:show` prints the item; a retired quest's id is named, an unknown key refused | ✅ | `dart test --name 'IK-QCMD-5'` |
| IK-QCMD-6 | `:move-issue` between a product's file and the quest's own | ✅ | `dart test --name 'IK-QCMD-6'` |
| IK-QCMD-7 | `:rename-issue` renames and refuses a taken id | ✅ | `dart test --name 'IK-QCMD-7'` |
| IK-QCMD-8 | `:link` records the candidate and change items | ✅ | `dart test --name 'IK-QCMD-8'` |
| IK-QCMD-9 | `:list` filters by status, severity, product and tags, and hides ended issues unless `--all` | ✅ | `dart test --name 'IK-QCMD-9'` |
| IK-QCMD-10 | `:validate` reports the issue findings after the traversal, with the project ids of the projects it visited | ✅ | `dart test --name 'IK-QCMD-10'` |
| IK-QCMD-11 | `:testing` needs a full test of the issue, `:verify` every one passing; the moves are the tool's | ✅ | `dart test --name 'IK-QCMD-11'` |
| IK-QCMD-12 | `:assign --spec-sections` records the specification sections, `:show` prints them | ✅ | `dart test --name 'IK-QCMD-12'` |
| IK-QCMD-13 | `:scan --update` writes the entries' ids and scanned, adds an entry; `--missing-tests` lists the entries without a full test | ✅ | `dart test --name 'IK-QCMD-13'` |
| IK-QCMD-14 | `:rename-issue` rewrites the tests' ids in code and in the entries | ✅ | `dart test --name 'IK-QCMD-14'` |

## 18. Intake and the mirror

**Test file:** `test/v2/report_intake_test.dart` (`:incoming`, `:accept`, `:reject`, `:mirror` and the mirror on every move, through issuekit's parser and `ToolRunner` on tom_github_api's `FakeGitHubServer`; repos.yaml with a repository of two products, one of one product, one shared by two quests and one no quest takes in)

| ID | Description | Status | Run |
| --- | --- | --- | --- |
| IK-RPT-1 | incoming repositories: the products' repositories plus `issue_intake.add`, minus `exclude`; the GitHub slug of either URL form | ✅ | `dart test --name 'IK-RPT-1'` |
| IK-RPT-2 | `:incoming` lists the open reports not yet taken in, with their quest | ✅ | `dart test --name 'IK-RPT-2'` |
| IK-RPT-3 | `:accept` creates the issue item in the product's file and marks the report (label, body line, comment, `tom-status:new`); a second `:accept` changes nothing | ✅ | `dart test --name 'IK-RPT-3'` |
| IK-RPT-4 | a repository holding projects of two products needs `--product` | ✅ | `dart test --name 'IK-RPT-4'` |
| IK-RPT-5 | `:reject` comments the reason, labels and closes the report; a rejected report is neither listed nor accepted | ✅ | `dart test --name 'IK-RPT-5'` |
| IK-RPT-6 | a status round trip: every move sets `tom-status` (the old one removed, other labels kept); closing closes the report with the resolution | ✅ | `dart test --name 'IK-RPT-6'` |
| IK-RPT-7 | a reopen reopens the report with a comment; an archived issue's report stays closed | ✅ | `dart test --name 'IK-RPT-7'` |
| IK-RPT-8 | an internal issue has no report and reaches no GitHub | ✅ | `dart test --name 'IK-RPT-8'` |
| IK-RPT-9 | `:mirror` brings a report changed by hand level; a second run writes nothing | ✅ | `dart test --name 'IK-RPT-9'` |
| IK-RPT-10 | without a token a move leaves the report and says so; `:mirror` catches up; the report commands need the token | ✅ | `dart test --name 'IK-RPT-10'` |
| IK-RPT-11 | `:rename-issue` moves the report's label and body line | ✅ | `dart test --name 'IK-RPT-11'` |
| IK-RPT-12 | a repository two quests take in: `:validate` finding and `:accept` without `--quest` refused; unowned repositories with open reports listed | ✅ | `dart test --name 'IK-RPT-12'` |

## 19. The migration of the old issues

**Test file:** `test/v2/migration_test.dart` (`:migrate-issues`, the automatic first run, the `migrated:` marker and `:show` by the old name, through issuekit's parser and `ToolRunner` on tom_github_api's `FakeGitHubServer`: the old repositories `o/issues` and `o/tests`, a quest whose product holds a Dart and a Go project, two quests working on one repository)

| ID | Description | Status | Run |
| --- | --- | --- | --- |
| IK-MIG-1 | `--dry-run` says what a run would do and writes nothing | ✅ | `dart test --name 'IK-MIG-1'` |
| IK-MIG-2 | a run migrates an open and a closed issue, rewrites their test ids in Dart and Go (a shared part), leaves the unassigned and the ambiguous issue, marks GitHub, writes the report and `migrated:` | ✅ | `dart test --name 'IK-MIG-2'` |
| IK-MIG-3 | `--issue --quest` places an ambiguous issue; a later run leaves the migrated issues alone; a second report of the day is appended | ✅ | `dart test --name 'IK-MIG-3'` |
| IK-MIG-4 | the first issue command migrates once; the marker keeps a later command from running it again | ✅ | `dart test --name 'IK-MIG-4'` |
| IK-MIG-5 | without GitHub access the migration is pending: an issue command says so and goes on, `:migrate-issues` is refused | ✅ | `dart test --name 'IK-MIG-5'` |
| IK-MIG-6 | `:show` finds a migrated issue by its old test entry id and by `<repo>#<number>` | ✅ | `dart test --name 'IK-MIG-6'` |
| IK-MIG-7 | a workspace without `issue_tracking:` has nothing to migrate | ✅ | `dart test --name 'IK-MIG-7'` |
| IK-MIG-8 | `writeMigratedMarker` keeps the comments and replaces an earlier marker | ✅ | `dart test --name 'IK-MIG-8'` |
