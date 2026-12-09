# issuekit — Command Reference

Complete command reference for the `issuekit` CLI. Each command includes options, a use-case summary, detailed workflow explanation with diagrams, and usage examples for different scenarios.

For the underlying concepts, architecture, and design principles, see [Issue Tracking — Concept and Workflow](issue_tracking.md).

**Terminology:** This document uses `@issues` for the issue items kept in the quests, `@tests` for their test entries (`issue.tests`), and `@code` for tests in project source code. See [Terminology](issue_tracking.md#terminology) for full definitions.

---

## Table of Contents

1. [Introduction](#introduction)
   - [Architecture Overview](#architecture-overview)
   - [ID Scheme](#id-scheme)
   - [Issue Lifecycle](#issue-lifecycle)
   - [The Pipeline](#the-pipeline)
   - [Agent Cross-Project Issue Reporting](#agent-cross-project-issue-reporting)
   - [Convention-Based Test Linking](#convention-based-test-linking)
   - [Project Traversal Options](#project-traversal-options)
2. [Commands](#commands)
   - [`:accept`](#accept)
   - [`:aggregate`](#aggregate)
   - [`:analyze`](#analyze)
   - [`:archive`](#archive)
   - [`:assign`](#assign)
   - [`:block`](#block)
   - [`:close`](#close)
   - [`:duplicate`](#duplicate)
   - [`:edit`](#edit)
   - [`:export`](#export)
   - [`:import`](#import)
   - [`:incoming`](#incoming)
   - [`:init`](#init)
   - [`:link`](#link)
   - [`:list`](#list)
   - [`:migrate-issues`](#migrate-issues)
   - [`:mirror`](#mirror)
   - [`:move-issue`](#move-issue)
   - [`:new`](#new)
   - [`:promote`](#promote)
   - [`:reject`](#reject)
   - [`:rename-issue`](#rename-issue)
   - [`:reopen`](#reopen)
   - [`:resolve`](#resolve)
   - [`:run-tests`](#run-tests)
   - [`:scan`](#scan)
   - [`:search`](#search)
   - [`:show`](#show)
   - [`:snapshot`](#snapshot)
   - [`:status`](#status)
   - [`:summary`](#summary)
   - [`:sync`](#sync)
   - [`:testing`](#testing)
   - [`:validate`](#validate)
   - [`:verify`](#verify)
   - [`:wontfix`](#wontfix)
---

## Introduction

`issuekit` is the issue tracking CLI for the Tom Framework. It bridges the gap between discovering a problem and confirming it is fixed: every accepted issue is an **issue item** in the quest that owns it, moved through the issue flow, and linked to tests by convention-based test ids.

This reference documents every command in detail. The introduction recaps the essential architecture and conventions; for the full conceptual discussion see [Issue Tracking — Concept and Workflow](issue_tracking.md), and for the issue items themselves [Issues Kept in the Quests](issue_tracking.md#issues-kept-in-the-quests).

### Architecture Overview

```mermaid
graph TB
    subgraph "The workspace's _ai"
        Q["_ai/quests/&lt;quest&gt;/issues[.&lt;product&gt;].&lt;quest&gt;.todo.yaml<br/>Issue items (@issues) + test entries (@tests)"]
        F["_ai/processes/issue/issue.flow.yaml<br/>The issue flow"]
    end

    subgraph "GitHub"
        TI["tom_issues<br/>Reports from outside"]
        TT["tom_tests<br/>Baselines, reports, snapshots"]
    end

    subgraph "Project Repositories"
        P1["tom_module_d4rt<br/>Code + tests (@code)"]
        P2["tom_module_basics<br/>Code + tests (@code)"]
    end

    IK["issuekit CLI"]
    IK <-->|"issue items"| Q
    IK -->|"checks moves against"| F
    IK -->|"scan for tests @code"| P1
    IK -->|"scan for tests @code"| P2
    IK -->|"aggregate results + snapshots"| TT
    Reporter -->|"files a report"| TI
```

| Place | Purpose |
| --- | --- |
| **The quests' issue files** | Every accepted issue (@issues) with its test entries (@tests) |
| **Incoming repositories** (`tom_issues`, products' repositories) | Reports from outside, taken in by `:accept`, kept level by the mirror |
| **`tom_tests`** (private) | Consolidated baselines, regression reports, snapshots |
| **Project repos** (public or private) | The actual code and tests (@code) |

### Key Actors

| Actor | Role |
| --- | --- |
| **Reporter** | Files a report in `tom_issues`, or an issue in the quest directly (`:new`) |
| **Triage** | Analyzes the root cause and names the projects (`:analyze`, `:assign`) |
| **Developer / agent** | Creates the test (@code), fixes the bug, moves the issue on (`--by agent` for an agent) |
| **The user** | Confirms the fix (`:resolve`: the flow lets only the user resolve) |
| **issuekit** | Keeps the issue items, checks every move against the issue flow, scans tests, syncs state |
| **testkit** | Runs tests (@code), tracks baselines, detects pass/fail changes |
| **GitHub Actions** | Off on the fleet's repositories apart from a few exceptions; a test workflow on a repository that enables it is dispatched by `:run-tests --github` |

### ID Scheme

Every entity in the system is identified by a short, scannable ID:

**Project IDs** — 2 to 8 upper-case letters and digits, starting with a letter (the shared rule of `tom_build_base`), declared as `project_id` in the project's `buildkit.yaml`:

| Project | ID |
| --- | --- |
| `tom_d4rt` | `D4SRC` |
| `tom_d4rt_generator` | `D4GEN` |
| `tom_d4rt_dcli` | `D4SDCLI` |
| `tom_build_kit` | `BK` |
| `tom_test_kit` | `TK` |
| `tom_issue_kit` | `IK` |
| `tom_crypto` | `CRYPTO` |
| `tom_basics` | `BASICS` |

The examples in this document use short, made-up IDs for readability: `D4` for a parser project named `tom_d4rt`, `BK` for `tom_build_kit`, `CR` for a crypto project. The real ID of every project is the `project_id` of its `buildkit.yaml` (`buildkit :projects --all` lists them).

Wherever a command takes `--project` (`:analyze`, `:assign`, `:export`), the value may be the project's `project_id`, its name or its folder name: `--project tom_d4rt` and `--project D4` name the same project, and the command stores its `project_id` (the test entry `{project: D4}`). A value that names no project of the workspace, several, or one without a `project_id` in its `buildkit.yaml` is refused.

**Issue IDs** (@issues) — the quest's key and a six-character date code of the creation time in UTC, with a clash letter when needed: `TC-alfkqd`, `TC-alfkqda` ([The issue id](issue_tracking.md#the-issue-id)). Every command on an issue takes its id.

**Test IDs** (@tests and @code) — two forms:

```mermaid
graph LR
    subgraph "Regular Test ID"
        R["D4-PAR-15"]
        R1["Project: D4"] --> R
        R2["Project-specific: PAR-15"] --> R
    end

    subgraph "Issue-Linked Test ID"
        I["TC-alfkqd-PAR-7"]
        I2["Issue @issues: TC-alfkqd"] --> I
        I3["Module part: PAR-7"] --> I
    end

    subgraph "Stub (needs test)"
        S["TC-alfkqd"]
        S2["Issue @issues: TC-alfkqd"] --> S
    end
```

| Form | Format | Example | When |
| --- | --- | --- | --- |
| Regular | `<PROJECT_ID>-<project-specific>` | `D4-PAR-15` | Normal development |
| Issue-linked | `<issue id>-<module part>` | `TC-alfkqd-PAR-7` | A test of an issue @issues |
| Stub | `<issue id>` | `TC-alfkqd` | Issue assigned, no test @code yet |

A test id is issue-linked when its first segment is a quest key and its second a date code with an optional clash letter; the test's project is the project whose sources hold it. The form `<PROJECT_ID>-<number>-<part>` (`D4-42-PAR-7`) is a regular id. The scanners and testkit's test-id parser read the date code's letters `ß`, `ä`, `ñ`, `ö`, `ü`, `Ä`, `Ö`, `Ü`, `Œ`, `œ`.

**Promotion**: `D4-PAR-15` → `TC-alfkqd-PAR-15` (`:promote`; the module part is the project-specific part, or `--as`).

**Uniqueness**: A regular id's project-specific part is unique within the project, an issue-linked id's module part within the issue, across its projects. issuekit `:validate` checks both.

**Fixture files**: a test source holding the comment `issuekit: fixture-ids` keeps test ids as data (issuekit's own tests do); the scanners skip it.

### Issue Lifecycle

Issues (@issues) move through the issue flow `_ai/processes/issue/issue.flow.yaml`. Each command checks its move and the actor (`--by user|agent|tool`, default `user`) against the flow and refuses anything else with the reason:

```mermaid
stateDiagram-v2
    [*] --> NEW : new
    NEW --> ANALYZED : analyze
    NEW --> ASSIGNED : assign
    NEW --> DUPLICATE : duplicate
    NEW --> WONTFIX : wontfix
    ANALYZED --> ASSIGNED : assign
    ANALYZED --> DUPLICATE : duplicate
    ANALYZED --> WONTFIX : wontfix
    ASSIGNED --> TESTING : testing
    ASSIGNED --> BLOCKED : block
    TESTING --> BLOCKED : block
    BLOCKED --> ASSIGNED : status
    BLOCKED --> TESTING : testing
    TESTING --> VERIFYING : verify
    VERIFYING --> TESTING : testing
    VERIFYING --> RESOLVED : resolve (user)
    RESOLVED --> CLOSED : close
    RESOLVED --> NEW : reopen (tool)
    CLOSED --> NEW : reopen
    DUPLICATE --> NEW : reopen
    WONTFIX --> NEW : reopen
```

| Status | Command | What happens |
| --- | --- | --- |
| → NEW | `:new` | Issue item created in the quest (`--quest`, `--product`) |
| → ANALYZED | `:analyze` | Root cause recorded |
| → ASSIGNED | `:assign` (or `:analyze --project`) | Test entry @tests added for the project |
| → TESTING | `:testing` | A reproduction test exists |
| → VERIFYING | `:verify` | The linked tests pass |
| → RESOLVED | `:resolve` | Fix confirmed (the user only) |
| → CLOSED | `:close` | Done; the item's core status is `completed` |
| → BLOCKED, DUPLICATE, WONTFIX | `:block`, `:duplicate --of`, `:wontfix` | Waiting; ended as a duplicate or as not to be fixed (`cancelled`) |
| → NEW (reopen) | `:reopen` | From CLOSED, DUPLICATE or WONTFIX; an archived issue moves back to its live file |

Any move the flow allows can also be made by name: `:status <id> <status>`. `:archive` moves ended issues to the `-archived` file, where their ids still resolve.

### The Pipeline

The issue-to-resolution flow, showing which commands drive each step:

```mermaid
graph TB
    A["1. :new --quest tom_d4rt<br/>Issue item D4R-alixqd (@issues)"] --> B["2. :analyze D4R-alixqd<br/>Root cause identified"]
    B --> B2["3. :assign D4R-alixqd --project tom_d4rt<br/>Test entry @tests: project D4"]
    B2 --> C["4. Developer creates the reproduction test @code (FAIL)"]
    C --> C3["5. :testing D4R-alixqd"]
    C3 --> D["6. Developer fixes bug"]
    D --> E["7. testkit :test<br/>the test: OK/X"]
    E --> F["8. :verify D4R-alixqd → verifying"]
    F --> G["9. Reporter confirms (human verification)"]
    G --> H["10. :resolve D4R-alixqd + :close D4R-alixqd"]
    H --> H2["11. :archive --quest tom_d4rt"]
    H2 --> J{"Regression?"}
    J -->|"test fails later"| K[":sync reports it<br/>:reopen D4R-alixqd"]
    J -->|"test keeps passing"| L["Issue @issues stays closed"]
```

### Agent Cross-Project Issue Reporting

Agent sessions can file issues (@issues) in the quest that owns the project and pick them up later:

```mermaid
sequenceDiagram
    participant C1 as Agent Session 1<br/>(working on tom_d4rt)
    participant Q as Quest tom_crypto<br/>(issue items)
    participant C2 as Agent Session 2<br/>(triage)
    participant C3 as Agent Session 3<br/>(working on tom_crypto)

    Note over C1: Discovers bug in tom_crypto
    C1->>Q: :new "Cipher fails on empty input"<br/>--quest tom_crypto --by agent
    C2->>Q: :list --quest tom_crypto --state new
    C2->>Q: :analyze TCR-alixqd --project tom_crypto --by agent
    C3->>Q: :list --quest tom_crypto --state assigned
    C3->>C3: Creates the reproduction test @code
    C3->>Q: :testing TCR-alixqd --by agent
    C3->>Q: :verify TCR-alixqd --by agent
```

### Convention-Based Test Linking

The mechanism that connects issues (@issues) to tests (@code) without a database:

```mermaid
graph TB
    subgraph "Linking Mechanism"
        A["1. :assign D4R-alixqd --project tom_d4rt<br/>Adds the test entry @tests: project D4"]
        B["2. Developer writes test @code<br/>D4R-alixqd-PAR-7 in source"]
        C["3. :scan --update<br/>finds it, records it in the test entry"]
        D["4. testkit tracks it<br/>as normal test"]
        E["5. :sync reads baselines<br/>checks pass/fail"]
        F["6. :sync moves the issues:<br/>testing, verifying, regressions reopened"]
    end

    A --> B --> C --> D --> E --> F
```

| What | How |
| --- | --- |
| Find all tests for issue `TC-alfkqd` | Scan the projects' test sources for ids starting with `TC-alfkqd` in test names and `test-id:` marker comments (`:scan TC-alfkqd`) |
| Find which projects an issue concerns | Its test entries: `issuekit :show <id>` (their `ids` from the last `:scan --update`) |
| Check test status | Read the latest testkit baseline, `testlog/baseline_*.csv` (else `doc/`), by ID or by the name the runner reports |
| Detect missing tests | `:scan --missing-tests`: the entries whose project holds a stub (`TC-alfkqd`) or no test of the issue |
| Detect regressions | Compare baselines: `OK → X` = regression |

### Project Traversal Options

The eight commands that scan the workspace (`:scan`, `:testing`, `:verify`, `:show`, `:promote`, `:validate`, `:sync`, `:aggregate`) visit the projects testkit runs tests in — Dart and Flutter, Go, Rust, Python, Java and Kotlin (Maven or Gradle), Scala, JavaScript, TypeScript, C and C++ — and support these options:

| Option | Description |
| --- | --- |
| `-R, --root[=<path>]` | Workspace mode: detect or specify workspace root |
| `-s, --scan=<path>` | Scan a specific directory for projects |
| `-r, --recursive` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `-p, --project=<pattern>` | Filter by project name pattern |
| `-i, --include=<pattern>` | Include only matching projects |
| `-o, --exclude=<pattern>` | Exclude matching projects |
| `-l, --list` | List projects that would be processed |

API-based commands (`:new`, `:edit`, `:list`, `:search`, `:close`, `:reopen`, `:resolve`) operate via GitHub API and don't need traversal; `:show` without traversal shows the issue itself.

`:scan`, `:promote` and `:aggregate` touch only the workspace, as `:run-tests` without `--github` does: they run without a GitHub token and without the `issuekit: issue_tracking:` section. Every other command needs both.

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands)

---

## Commands

### :accept

#### :accept options

```text
issuekit :accept <owner>/<repo>#<number> [options]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | The quest that takes it in (default: the quest whose incoming repositories hold the repository) |
| `--product <product>` | The product (needed when the repository holds projects of several products of the quest; default: the one whose projects it holds, else the quest's own issues) |
| `--severity <level>` | `critical`, `high`, `normal` (default), `low` |
| `--by <actor>` | Who takes it in: `user` (default), `agent` or `tool` |

#### :accept summary

Takes the report in: creates the issue item (flow at `new`, `issue.report` with repository, number and URL, `reporter.login` the report's author, the report's text quoted with its link as the item's text), labels the report `tom-issue:<id>`, appends `Tom issue: <id> (quest <quest>)` to its body, comments _Accepted as `<id>`_ and sets `tom-status:new`. A report already labelled `tom-issue:<id>` answers that id and changes nothing; a rejected report is refused; a repository two quests take in needs `--quest`. Needs a GitHub token (`GITHUB_TOKEN`, or `issuekit: github_auth` in `buildkit_master.yaml`).

#### :accept examples

```bash
issuekit :accept al-the-bear/tom_uam#17
issuekit :accept al-the-bear/tom_uam#17 --product tom_uam --severity high
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :accept: [Summary](#accept-summary) | [Examples](#accept-examples) — [`:aggregate`](#aggregate)

---

### :aggregate

#### :aggregate options

```text
issuekit :aggregate
```

| Option | Description |
| --- | --- |
| `--output=<spec>` | How the consolidated table is printed: `plain` (default), `csv`, `json`, `md`, or `<format>:<file>` to write it to a file |
| `-n`, `--dry-run` | Write no file; say what would be written |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

Where the files go is the `issuekit:` setting `tests_clone` in `buildkit_master.yaml`: a local clone of the tests repository, absolute or relative to the workspace root.

```yaml
issuekit:
  tests_clone: ../tom_tests
```

#### :aggregate summary

Merges the testkit baselines of all projects into the consolidated baseline: one row per issue-linked test (Project, Test ID, Description, Issue) and one column per test run (`MMDD_HHMM`), each cell the run's result (`OK`, `X`, `-` skipped, empty where the project has no run then). It prints the table and the changes between each test's last two results — regressions (`OK → X`), fixes (`X → OK`), new failures (`-- → X`). With `tests_clone` set it writes the table to `<tests_clone>/baselines/consolidated_<MMDD_HHMM>.csv` and the changes to `<tests_clone>/reports/regression_report.md`; it commits nothing. This gives a single-file, cross-project view of every issue-linked test with result history. Run after a test run (`:run-tests`), by hand or in a test workflow.

#### :aggregate use case

In a multi-project workspace, each project has its own testkit baselines in `testlog/baseline_*.csv` (`doc/` in older testkit versions). These show test results over time — but only for that one project. When tracking issues that span multiple projects, or when looking at the overall health of the workspace, you need a unified view.

`:aggregate` solves this by traversing all projects, reading their most recent baselines, and merging them into a single CSV in the clone of the `tom_tests` repository:

```mermaid
graph LR
    subgraph "Project Baselines"
        B1["tom_d4rt<br/>testlog/baseline_0211.csv"]
        B2["tom_build_kit<br/>testlog/baseline_0211.csv"]
        B3["tom_crypto<br/>testlog/baseline_0211.csv"]
    end

    AGG[":aggregate"]

    B1 --> AGG
    B2 --> AGG
    B3 --> AGG

    AGG --> CONS["tom_tests/baselines/<br/>consolidated_0211_0815.csv"]
    AGG --> REP["tom_tests/reports/<br/>regression_report.md"]
```

Output (no `tests_clone` set):

```text
$ issuekit :aggregate
>>> tom_build_kit
  -> :aggregate 2 issue-linked test(s)
>>> tom_d4rt
  -> :aggregate 2 issue-linked test(s)
>>> tom_crypto_go
  -> :aggregate 1 issue-linked test(s)
Project  Test ID           Description                           Issue       0210_1430  0211_0800
-------  ----------------  ------------------------------------  ----------  ---------  ---------
BK       TC-alfkqd-BLD-12  Build with an empty pubspec list      TC-alfkqd   OK         OK
BK       TC-algaBC-BLD-3   Build in a path with spaces           TC-algaBC   OK         X
D4       TC-alfkqd-PAR-8   Array parser null element             TC-alfkqd   X          X
D4       TC-alfkqd-PAR-7   Array parser crashes on empty arrays  TC-alfkqd   X          OK
CR       CRY-almcde-ENC-4  TestCipherEmptyInput                  CRY-almcde  X          X

Regression: TC-algaBC-BLD-3 (TC-algaBC) OK → X
Fix: TC-alfkqd-PAR-7 (TC-alfkqd) X → OK
No tests clone configured (issuekit: tests_clone: in buildkit_master.yaml): nothing written to the tests repository.

Done. No errors.
```

`Project` is the `project_id` of the project whose sources hold the test, `Issue` the issue id. The description is the test's name after its ID; for a test with a `test-id:` marker it is the name of its declaration (`TestCipherEmptyInput`). Stubs (`TC-alfkqd`) are left out: they have no results. With `tests_clone` set, the last line names the two files written instead, and the consolidated baseline is the same table as CSV:

```csv
Project,Test ID,Description,Issue,0210_1430,0211_0800
BK,TC-alfkqd-BLD-12,Build with an empty pubspec list,TC-alfkqd,OK,OK
BK,TC-algaBC-BLD-3,Build in a path with spaces,TC-algaBC,OK,X
D4,TC-alfkqd-PAR-8,Array parser null element,TC-alfkqd,X,X
D4,TC-alfkqd-PAR-7,Array parser crashes on empty arrays,TC-alfkqd,X,OK
CR,CRY-almcde-ENC-4,TestCipherEmptyInput,CRY-almcde,X,X
```

`:sync` reads the projects' baselines itself, not this file. The example test workflow in [issue_tracking.md](issue_tracking.md#a-test-workflow) commits it after the run.

#### :aggregate examples

```bash
# Aggregate all projects in the workspace
issuekit :aggregate

# Aggregate only tom_d4rt and tom_crypto
issuekit :aggregate -i "tom_d4rt" -i "tom_crypto"

# Aggregate and write the table as JSON as well
issuekit :aggregate --output=json:tom_tests/reports/latest.json

# Say which files would be written, write nothing
issuekit :aggregate -n

# Dry-run: list which projects would be included
issuekit :aggregate -l
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :aggregate: [Summary](#aggregate-summary) | [Use Case](#aggregate-use-case) | [Examples](#aggregate-examples) — [`:accept`](#accept) | [`:analyze`](#analyze)

---

### :analyze

#### :analyze options

```text
issuekit :analyze <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--root-cause <text>` | The root cause (`issue.root_cause`) |
| `--project <name>` | The target project (its `project_id`, name or folder name): adds its test entry and moves on to `assigned` |
| `--module <name>` | The module within the project |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :analyze summary

Moves the issue to `analyzed` and records the root cause; with `--project` it then adds the project's test entry and moves the issue to `assigned`.

#### :analyze examples

```bash
issuekit :analyze TC-alfkqd --root-cause "Missing null check"
issuekit :analyze TC-alfkqd --project tom_d4rt --module parser --by agent
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :analyze: [Summary](#analyze-summary) | [Examples](#analyze-examples) — [`:aggregate`](#aggregate) | [`:archive`](#archive)

---

### :archive

#### :archive options

```text
issuekit :archive [<issue-id>...] [--quest <quest>]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest's issues (default: every quest) |

#### :archive summary

Moves the ended issues (`closed`, `duplicate`, `wontfix`) to the `-archived` sibling of their file, stamped `archived: <date>`; with ids, exactly those (an open one is refused). An archived id still resolves; `:reopen` brings an issue back. `-n` lists what would move.

#### :archive examples

```bash
issuekit :archive --quest tom_core
issuekit :archive TC-alfkqd -n
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :archive: [Summary](#archive-summary) | [Examples](#archive-examples) — [`:analyze`](#analyze) | [`:assign`](#assign)

---

### :assign

#### :assign options

```text
issuekit :assign <issue-id> --project <name> [options]
```

| Option | Description |
| --- | --- |
| `--project <name>` | The project (its `project_id`, name or folder name; required) |
| `--module <name>` | The module |
| `--spec-sections <s1,s2>` | The specification sections the project's tests of the issue are derived from (Phase 5's test map); added to the entry's `spec_sections` |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :assign summary

Adds the project's test entry to the issue item (`issue.tests`), or sets its module and adds specification sections when it is there; a `new` or `analyzed` issue moves to `assigned`. An issue may concern several projects: one entry each. The entry's `ids` and `scanned` are written by `:scan --update`, never here.

#### :assign examples

```bash
issuekit :assign TC-alfkqd --project tom_d4rt --module parser
issuekit :assign TC-alfkqd --project BK
issuekit :assign TC-alfkqd --project D4 --spec-sections CLAR-PARSE-3,CLAR-PARSE-4
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :assign: [Summary](#assign-summary) | [Examples](#assign-examples) — [`:archive`](#archive) | [`:block`](#block)

---

### :block

#### :block options

```text
issuekit :block <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :block summary

Moves the issue's flow to `blocked` (from `assigned` or `testing`). Waiting on something outside; `:testing` or `:status <id> assigned` continues. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :block examples

```bash
issuekit :block TC-alfkqd
issuekit :block TC-alfkqd --by agent --note "seen in CI"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :block: [Summary](#block-summary) | [Examples](#block-examples) — [`:assign`](#assign) | [`:close`](#close)

---

### :close

#### :close options

```text
issuekit :close <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :close summary

Moves the issue's flow to `closed` (from `resolved`). The issue item's core status becomes `completed`; `:archive` then moves it to the archive file. The tests stay in the code as regression guards. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :close examples

```bash
issuekit :close TC-alfkqd
issuekit :archive TC-alfkqd
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :close: [Summary](#close-summary) | [Examples](#close-examples) — [`:block`](#block) | [`:duplicate`](#duplicate)

---

### :duplicate

#### :duplicate options

```text
issuekit :duplicate <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--of <issue-id>` | The original issue (required) |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :duplicate summary

Moves the issue's flow to `duplicate` (from `new` or `analyzed`). `--of` names the issue it duplicates (required, recorded as `duplicate_of`); the core status becomes `cancelled`. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :duplicate examples

```bash
issuekit :duplicate TC-alfkqd --of TC-alfkqa
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :duplicate: [Summary](#duplicate-summary) | [Examples](#duplicate-examples) — [`:close`](#close) | [`:edit`](#edit)

---

### :edit

#### :edit options

```text
issuekit :edit <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--title <text>` | The title |
| `--severity <level>` | The severity |
| `--context <text>` | The context |
| `--expected <text>` | The expected behaviour |
| `--symptom <text>` | The issue's text |
| `--tags <t1,t2>` | Replace the tags |
| `--labels <l1,l2>` | Replace the labels |

#### :edit summary

Sets the fields given; an edit naming none is refused. The flow is not touched.

#### :edit examples

```bash
issuekit :edit TC-alfkqd --severity critical
issuekit :edit TC-alfkqd --labels regression
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :edit: [Summary](#edit-summary) | [Examples](#edit-examples) — [`:duplicate`](#duplicate) | [`:export`](#export)

---

### :export

#### :export options

```text
issuekit :export [filters] --output=<spec>
```

| Option | Description |
| --- | --- |
| `--output=<spec>` | Output format: `csv`, `json`, `md` or `plain`, written to stdout; `<format>:<file>` writes the file (required) |
| `--state=<state>` | Filter by state |
| `--severity=<level>` | Filter by severity |
| `--project=<name>` | Filter by project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id` |
| `--tags=<t1,t2>` | Filter by tags |
| `--all` | Include closed issues |
| `--repo=<issues\|tests>` | Which tracker to export from (default: `issues`) |

#### :export summary

Exports entries from `tom_issues` (@issues) or `tom_tests` (@tests) to a file for offline processing, reporting, or migration. Supports CSV, JSON, and Markdown formats. Same filtering options as `:list`. Each entry is one record with the fields `number`, `title`, `state`, `labels`, `assignee`, `created`, `updated` and `url` (labels a list in JSON, `;`-joined in CSV and Markdown). Without a file the export is the command's only output, so it can be piped; with a file the command says how many entries it wrote. With `-n` it fetches the entries and names what it would write, and writes nothing. A missing or unknown `--output` is refused before anything is fetched.

#### :export use case

There are scenarios where you need data outside of GitHub:

- **Reporting**: Generate a CSV of all open issues @issues for a stakeholder review
- **Migration**: Export all issues @issues before moving to a different system
- **Backup**: Export test entries @tests for snapshot/backup purposes
- **Offline analysis**: Pull down data for batch processing or metrics

```mermaid
graph LR
    GH1["tom_issues<br/>(@issues)"] -->|":export --output csv:issues.csv"| CSV1["issues.csv"]
    GH1 -->|":export --output json:issues.json"| JSON1["issues.json"]
    GH2["tom_tests<br/>(@tests)"] -->|":export --repo tests --output json:tests.json"| JSON2["tests.json"]
```

#### :export examples

```bash
# Export all open issues @issues as CSV
issuekit :export --output=csv:open_issues.csv

# Export critical issues @issues as Markdown
issuekit :export --severity critical --output=md:critical_issues.md

# Export all issues @issues (including closed) as JSON
issuekit :export --all --output=json:all_issues.json

# Export tom_d4rt issues @issues
issuekit :export --project tom_d4rt --output=csv:d4rt_issues.csv

# Export all test entries @tests from tom_tests
issuekit :export --repo tests --output=json:all_tests.json
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :export: [Summary](#export-summary) | [Use Case](#export-use-case) | [Examples](#export-examples) — [`:edit`](#edit) | [`:import`](#import)

---

### :import

#### :import options

```text
issuekit :import <file>
```

| Option | Description |
| --- | --- |
| `<file>` | The entries to import (required): a JSON array of objects with `title`, `body` and `labels`, a `:snapshot` file, or text with one title per line |
| `--dry-run` | Show what would be created without actually creating |
| `--repo=<issues\|tests>` | Which tracker to import into (default: `issues`) |

#### :import summary

Imports entries from a file into `tom_issues` (@issues) or `tom_tests` (@tests). Useful for migration from another system, recovery from backup, or bulk-creating entries from a structured file. Each record becomes a new GitHub Issue in the respective tracker.

#### :import use case

When migrating from another issue tracker, recovering from a snapshot, or when a batch of entries has been collected offline (e.g., from a test audit), `:import` creates them all at once.

```mermaid
graph LR
    F1["issues.json<br/>(structured file)"] -->|":import issues.json"| GH1["tom_issues<br/>(@issues)"]
    GH1 --> I1["Issue @issues #201"]
    GH1 --> I2["Issue @issues #202"]
    F2["tests.json<br/>(structured file)"] -->|":import tests.json --repo tests"| GH2["tom_tests<br/>(@tests)"]
    GH2 --> T1["Test @tests CR-103"]
    GH2 --> T2["Test @tests D4-42"]
```

The import file follows the same schema as `:export` output — so a roundtrip is possible: export from one system, edit, re-import.

#### :import examples

```bash
# Import issues @issues from a JSON file
issuekit :import collected_issues.json

# Dry-run to preview what would be created
issuekit :import audit_findings.csv --dry-run

# Import test entries @tests from a backup
issuekit :import tests_backup.json --repo tests
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :import: [Summary](#import-summary) | [Use Case](#import-use-case) | [Examples](#import-examples) — [`:export`](#export) | [`:incoming`](#incoming)

---

### :incoming

#### :incoming options

```text
issuekit :incoming [--quest <quest>] [--output <format>]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest's incoming repositories |
| `--output <format>` | `plain`, `csv`, `json`, `md`, or `<format>:<file>` |

#### :incoming summary

Lists the open reports of the quests' incoming repositories that carry neither a `tom-issue:` nor the `tom-rejected` label: report (`<owner>/<repo>#<n>`), the quest that takes it in, author, title. A quest's incoming repositories are the repositories holding its products' projects plus `issue_intake.add`, minus `issue_intake.exclude` ([Reports from outside](issue_tracking.md#reports-from-outside-the-intake-and-the-mirror)). A repository the token cannot read is skipped and named. Needs a GitHub token (`GITHUB_TOKEN`, or `issuekit: github_auth` in `buildkit_master.yaml`).

#### :incoming examples

```bash
issuekit :incoming
issuekit :incoming --quest tom_uam --output=csv
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :incoming: [Summary](#incoming-summary) | [Examples](#incoming-examples) — [`:import`](#import) | [`:init`](#init)

---

### :init

#### :init options

```text
issuekit :init [options]
```

| Option | Description |
| --- | --- |
| `--repo=<issues\|tests\|both>` | Which tracker(s) to initialize (default: `both`) |
| `--force` | Overwrite existing labels and templates |

#### :init summary

Initializes GitHub repositories for issue tracking integration. Sets up labels matching issuekit states and severities in tom_issues (@issues), creates project/module labels in tom_tests (@tests), and optionally adds issue templates and gating Actions.

#### :init use case

Before issuekit can manage entries in a repository, the repository needs the correct labels. `:init` creates them in one step for both trackers:

```mermaid
graph TB
    INIT[":init"]

    subgraph "tom_issues Labels (@issues)"
        L1["new (blue)"]
        L2["analyzed (purple)"]
        L3["assigned (yellow)"]
        L4["testing (orange)"]
        L5["verifying (cyan)"]
        L6["resolved (green)"]
        L7["blocked (red)"]
        L8["severity:critical (red)"]
        L9["severity:high (orange)"]
        L10["severity:normal (blue)"]
        L11["severity:low (gray)"]
        L12["reporter:copilot (purple)"]
    end

    subgraph "tom_tests Labels (@tests)"
        T1["project:D4 (varies)"]
        T2["project:BK (varies)"]
        T3["project:CR (varies)"]
        T4["module:parser (gray)"]
        T5["module:cipher (gray)"]
        T6["stub (yellow)"]
        T7["has-tests (green)"]
        T8["all-pass (green)"]
        T9["some-fail (red)"]
    end

    subgraph "Templates Created"
        TP1[".github/ISSUE_TEMPLATE/<br/>bug_report.md"]
        TP2[".github/ISSUE_TEMPLATE/<br/>config.yml"]
    end

    INIT --> L1 & L2 & L3 & L4 & L5 & L6 & L7 & L8 & L9 & L10 & L11 & L12
    INIT --> T1 & T2 & T3 & T4 & T5 & T6 & T7 & T8 & T9
    INIT --> TP1 & TP2
```

**tom_issues label mapping (@issues):**

| Label | Color | Purpose |
| --- | --- | --- |
| `new` | blue | Issue just filed |
| `analyzed` | purple | Root cause identified |
| `assigned` | yellow | Assigned to a project |
| `testing` | orange | Test @code exists |
| `verifying` | cyan | Tests pass, awaiting confirmation |
| `resolved` | green | Fix confirmed |
| `blocked` | red | Waiting on external factor |
| `duplicate` | gray | Duplicate of another issue |
| `wontfix` | gray | Out of scope |
| `severity:critical` | red | Critical severity |
| `severity:high` | orange | High severity |
| `severity:normal` | blue | Normal severity |
| `severity:low` | gray | Low severity |
| `reporter:copilot` | purple | Filed by Copilot |

**tom_tests label mapping (@tests):**

| Label | Color | Purpose |
| --- | --- | --- |
| `project:<ID>` | varies | Project ownership (e.g., `project:D4`) |
| `module:<ID>` | gray | Module within project (e.g., `module:parser`) |
| `stub` | yellow | Test entry exists but no test @code yet |
| `has-tests` | green | At least one test @code exists |
| `all-pass` | green | All linked tests pass |
| `some-fail` | red | At least one linked test fails |

#### :init examples

```bash
# Initialize both tom_issues and tom_tests with standard labels
issuekit :init

# Initialize only tom_issues
issuekit :init --repo issues

# Initialize only tom_tests
issuekit :init --repo tests

# Force-recreate labels (fix colors, add missing ones)
issuekit :init --force
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :init: [Summary](#init-summary) | [Use Case](#init-use-case) | [Examples](#init-examples) — [`:incoming`](#incoming) | [`:link`](#link)

---

### :link

#### :link options

```text
issuekit :link <issue-id> (--candidate <quest>/<todo> | --change-item <ref>)
```

| Option | Description |
| --- | --- |
| `--candidate <ref>` | The candidate todo filed for the issue, `<quest>/<todo id>` |
| `--change-item <ref>` | A change item that takes it, `<product>@<version>#<item id>` (added once) |

#### :link summary

Records the issue's candidate todo and the change items that take it.

#### :link examples

```bash
issuekit :link TC-alfkqd --candidate tom_core/04_cand_alix-empty-arrays
issuekit :link TC-alfkqd --change-item tom_uam@1.2.0#CHI-ITEM-4
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :link: [Summary](#link-summary) | [Examples](#link-examples) — [`:init`](#init) | [`:list`](#list)

---

### :list

#### :list options

```text
issuekit :list [options]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest (default: every quest) |
| `--product <product>` | Only this product's issues |
| `--state <status>` | Only issues at this flow status |
| `--severity <level>` | Only this severity |
| `--tags <t1,t2>` | Only issues with all these tags |
| `--all` | Include ended issues (`closed`, `duplicate`, `wontfix`) |
| `--archived` | Include the archive |
| `--sort <field>` | `id` (default), `severity`, `status`, `title` |
| `--output <format>` | `plain`, `csv`, `json`, `md`, or `<format>:<file>` |

#### :list summary

Lists the quests' issue items, one row each: id, status, severity, quest, product, title (with `--output`, also `archived`). Without `--state` or `--all` the ended issues are left out.

#### :list examples

```bash
issuekit :list --quest tom_core --state new
issuekit :list --all --archived --output=csv:issues.csv
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :list: [Summary](#list-summary) | [Examples](#list-examples) — [`:link`](#link) | [`:migrate-issues`](#migrate-issues)

---

### :migrate-issues

#### :migrate-issues options

```text
issuekit :migrate-issues [--dry-run] [--issue <number> --quest <quest>]
```

| Option | Description |
| --- | --- |
| `--dry-run`, `-n` | Print what a run would do, write nothing |
| `--issue <number>` | Only this issue of the old issue repository |
| `--quest <quest>` | With `--issue`: the quest it goes to (for an issue whose quest is not unique) |

#### :migrate-issues summary

Moves the issues of the old layout — the issues of `issue_tracking: issues_repo` that have a test entry in `tests_repo` — into the quests that own their projects, as issue items with `issue.migrated_from`; rewrites their tests' ids in code (`<PROJECT_ID>-<n>[-<part>]` → `<new id>[-<part>]`, a part two projects share `<new id>-<PROJECT_ID>-<part>` in all but the first); marks the old issues `tom-issue:<id>` with the body line and a comment and closes their test entries with a comment. An issue without a test entry stays an open report; an issue whose quest is not unique is listed and left. The report is printed and written to `_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md`; a full run (without `--issue`) writes `migrated: <date>` under `issue_tracking:` in `buildkit_master.yaml`. An issue already marked `tom-issue:` is not migrated again.

The first command that works on issues runs the same migration by itself while `issue_tracking:` has no `migrated:`, so `:migrate-issues` is for a preview (`-n`), a run on demand, and placing a left issue. It needs a GitHub token. The details: [The migration of the old issues](issue_tracking.md#the-migration-of-the-old-issues).

```text
$ issuekit :migrate-issues
Issues migration: 2 migrated, 2 left, 3 test id(s) rewritten
  #1 → ALP-agßmAB (quest alpha, testing)
  #2 → ALP-agßmAC (quest alpha, closed, archived)
  #3 left: no test entry: stays an open report in o/issues, an incoming repository no quest takes in until one adds it
  #4 left: quest not unique (beta, gamma): place it with `:migrate-issues --issue 4 --quest <quest>`
Report: /ws/_ai/workspaces/ws.issues_migration.20261209.md
```

#### :migrate-issues examples

```bash
issuekit :migrate-issues --dry-run
issuekit :migrate-issues
issuekit :migrate-issues --issue 4 --quest beta
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :migrate-issues: [Summary](#migrate-issues-summary) | [Examples](#migrate-issues-examples) — [`:list`](#list) | [`:mirror`](#mirror)

---

### :mirror

#### :mirror options

```text
issuekit :mirror [--quest <quest>]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest's issues |

#### :mirror summary

Brings the report of every issue item that has one (archived items included) level with the item: the label `tom-status:<status>` (the previous `tom-status:` label removed), the report closed when the flow is at `closed`, `duplicate` or `wontfix` or the item is archived, open otherwise, each change of state with a comment; `issue.mirror` records what was mirrored. Labels the mirror did not write stay. A run changes nothing that is already in step. Every flow move mirrors its issue by itself when a token is configured; `:mirror` catches up after moves made without one. Needs a GitHub token (`GITHUB_TOKEN`, or `issuekit: github_auth` in `buildkit_master.yaml`).

#### :mirror examples

```bash
issuekit :mirror
issuekit :mirror --quest tom_uam
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :mirror: [Summary](#mirror-summary) | [Examples](#mirror-examples) — [`:migrate-issues`](#migrate-issues) | [`:move-issue`](#move-issue)

---

### :move-issue

#### :move-issue options

```text
issuekit :move-issue <issue-id> (--product <product> | --own)
```

| Option | Description |
| --- | --- |
| `--product <product>` | The product of the same quest whose file it moves to |
| `--own` | Move it to the quest's own issues |

#### :move-issue summary

Moves an issue to another product's file of its quest (archived ones stay archived), setting its `product`; its id stays.

#### :move-issue examples

```bash
issuekit :move-issue TC-alfkqd --product tom_uam
issuekit :move-issue TC-alfkqd --own
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :move-issue: [Summary](#move-issue-summary) | [Examples](#move-issue-examples) — [`:mirror`](#mirror) | [`:new`](#new)

---

### :new

#### :new options

```text
issuekit :new "<title>" --quest <quest> [options]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | The quest the issue belongs to (required) |
| `--product <product>` | The quest's product; the issue goes into `issues.<product>.<quest>.todo.yaml` (default: the quest's own issues, `issues.<quest>.todo.yaml`) |
| `--severity <level>` | `critical`, `high`, `normal` (default), `low` |
| `--context <text>` | Where and how it was found |
| `--expected <text>` | The expected behaviour |
| `--symptom <text>` | The issue's text (its description) |
| `--tags <t1,t2>` | Tags |
| `--labels <l1,l2>` | Labels |
| `--reporter <name>` | Who reported it (default `$USER`) |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :new summary

Creates an issue item in the quest: an id allocated from the quest's key and the current UTC time (a clash letter when the id is taken, ignoring case), `item_types: [issue]`, the flow `issue` at `new`, the core status `in-progress`. Needs no GitHub token. `-n` shows what it would create.

#### :new examples

```bash
issuekit :new "Parser crashes on empty input" --quest tom_d4rt --severity high
# -> Created issue D4R-alixqd: Parser crashes on empty input
issuekit :new "Login fails" --quest tom_uam --product tom_uam --by agent --reporter copilot
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :new: [Summary](#new-summary) | [Examples](#new-examples) — [`:move-issue`](#move-issue) | [`:promote`](#promote)

---

### :promote

#### :promote options

```text
issuekit :promote <test-id> --issue <issue-id> [--as <part>]
```

| Option | Description |
| --- | --- |
| `<test-id>` | Current test @code ID (regular format, e.g., `D4-PAR-15`) (required) |
| `--issue <issue-id>` | The issue @issues the test becomes a test of (required); its id resolves, an archived issue's too |
| `--as <part>` | The module part of the new id; default the regular id's project-specific part |
| `--dry-run` | Show what would change without modifying files |

#### :promote summary

Promotes a regular test @code to a test of an issue: its ID becomes `<issue id>-<module part>`. The module part is unique within the issue: a part the issue already has — in this project's sources, or in another project's test entry — is refused, and `--as` names another. The source file is modified in place, and the new id is added to the issue's test entry for the project (the entry is created when missing; a project without a `project_id` is renamed only).

#### :promote use case

Sometimes a test that was written for a feature turns out to be relevant to a reported issue @issues. Instead of creating a duplicate test, the existing one can be promoted:

```mermaid
graph TB
    subgraph "Before :promote"
        T1["D4-PAR-15<br/>Regular test @code — no issue link<br/>test('D4-PAR-15: Parser handles nested...']"]
    end

    P[":promote D4-PAR-15 --issue TC-alfkqd"]

    subgraph "After :promote"
        T2["TC-alfkqd-PAR-15<br/>Test of issue TC-alfkqd @code<br/>test('TC-alfkqd-PAR-15: Parser handles nested...']"]
    end

    T1 --> P --> T2

    subgraph "What stays the same"
        S1["Module part: PAR-15"]
        S2["Test logic unchanged"]
        S3["testkit baseline tracks the rename"]
    end
```

The promotion:

1. **Scans** each project for the test ID, in every language issuekit reads (the test's name or its `test-id:` marker comment); a test that is already an issue's is refused
2. **Checks** the module part against the issue's tests: this project's sources and the other projects' test entries
3. **Renames** the ID in the source file: `D4-PAR-15` → `TC-alfkqd-PAR-15`, only on the lines that spell it (the name, or the marker and a declaration below it that names it too) and only as a whole ID: `D4-PAR-150` is left alone
4. **Records** the new id in the issue's test entry for the project

Output (`-n`; without it the line reads `Promoted D4-PAR-15 → TC-alfkqd-PAR-15 in ...`):

```text
$ issuekit :promote D4-PAR-15 --issue TC-alfkqd -n
>>> tom_build_kit
  -> :promote Test D4-PAR-15 not found in project
>>> tom_d4rt
  -> :promote Would rename D4-PAR-15 → TC-alfkqd-PAR-15 in test/parser/array_parser_test.dart:5
>>> tom_crypto_go
  -> :promote Test D4-PAR-15 not found in project

Done. No errors.
```

A refusal names the project that holds the part:

```text
  -> :promote ERROR: TC-alfkqd already has the module part PAR-15 (in BK): give another with --as
```

It does not touch the baselines: a test whose ID is in its name appears under the new ID in the next testkit run; a test with a marker comment keeps its baseline row, which is found by its name.

```go
// before                         // after :promote GO-PAR-15 --issue TC-alfkqd
// test-id: GO-PAR-15             // test-id: TC-alfkqd-PAR-15
func TestNested(t *testing.T) {}  func TestNested(t *testing.T) {}
```

Since `D4-PAR-15` and `TC-alfkqd-PAR-15` in one project are the same test, they should not both exist. Promotion replaces the old ID.

#### :promote examples

```bash
# Promote a test to a test of issue TC-alfkqd
issuekit :promote D4-PAR-15 --issue TC-alfkqd

# The issue has a PAR-15 in another project already: another module part
issuekit :promote D4-PAR-15 --issue TC-alfkqd --as PAR-15B

# Preview the change without modifying
issuekit :promote BK-BLD-3 --issue TC-algaBC --dry-run
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :promote: [Summary](#promote-summary) | [Use Case](#promote-use-case) | [Examples](#promote-examples) — [`:new`](#new) | [`:reject`](#reject)

---

### :reject

#### :reject options

```text
issuekit :reject <owner>/<repo>#<number> --reason <text>
```

| Option | Description |
| --- | --- |
| `--reason <text>` | Why it is rejected (required) |

#### :reject summary

Comments `Rejected: <reason>` on the report, labels it `tom-rejected` and closes it; no issue item is created. An accepted report is refused (close its issue item instead). Needs a GitHub token (`GITHUB_TOKEN`, or `issuekit: github_auth` in `buildkit_master.yaml`).

#### :reject examples

```bash
issuekit :reject al-the-bear/tom_uam#18 --reason "Works as specified"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :reject: [Summary](#reject-summary) | [Examples](#reject-examples) — [`:promote`](#promote) | [`:rename-issue`](#rename-issue)

---

### :rename-issue

#### :rename-issue options

```text
issuekit :rename-issue <issue-id> <new-issue-id>
```

#### :rename-issue summary

Renames an issue — after two machines allocated the same id (`:validate` reports it). The new id keeps the quest's key and must be free ignoring case; the old id goes into the issue's notes, and every `duplicate_of` naming it follows. Its tests follow too: in the sources of its test entries' projects every `<old id>` and `<old id>-<part>` becomes `<new id>` and `<new id>-<part>` (only as a whole ID), and so do the entries' `ids`. With `-n` it lists the ids it would rewrite and writes nothing.

#### :rename-issue examples

```bash
issuekit :rename-issue TC-alfkqd TC-alfkqdb
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :rename-issue: [Summary](#rename-issue-summary) | [Examples](#rename-issue-examples) — [`:reject`](#reject) | [`:reopen`](#reopen)

---

### :reopen

#### :reopen options

```text
issuekit :reopen <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :reopen summary

Moves the issue's flow to `new` (from `closed`, `duplicate` or `wontfix` — a reopen; or `resolved` by `tool`). An archived issue moves back to its live file; `duplicate_of` is cleared. The core status is `in-progress` again. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :reopen examples

```bash
issuekit :reopen TC-alfkqd --note "Regression: TC-alfkqd-PAR-7 fails again"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :reopen: [Summary](#reopen-summary) | [Examples](#reopen-examples) — [`:rename-issue`](#rename-issue) | [`:resolve`](#resolve)

---

### :resolve

#### :resolve options

```text
issuekit :resolve <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--fix <text>` | The fix applied (`issue.resolution`) |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :resolve summary

Moves the issue's flow to `resolved` (from `verifying`). The fix is confirmed: only the user resolves an issue (`--by agent` is refused). `--fix` is written as its resolution. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :resolve examples

```bash
issuekit :resolve TC-alfkqd --fix "Added null check in parser"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :resolve: [Summary](#resolve-summary) | [Examples](#resolve-examples) — [`:reopen`](#reopen) | [`:run-tests`](#run-tests)

---

### :run-tests

#### :run-tests options

```text
issuekit :run-tests [options]
```

| Option | Description |
| --- | --- |
| `--github` | Dispatch the test workflow on the tests repository via GitHub Actions instead of running the tests locally |
| `--workflow <file>` | With `--github`: the workflow file (default `nightly_tests.yml`) |
| `--ref <ref>` | With `--github`: the branch or tag the workflow runs on (default `main`) |
| `--wait` | With `--github`: wait for the run and report its conclusion (polls its status) |

#### :run-tests summary

Runs the tests. By default locally, as a person starts them: `testkit :test` over the workspace (`testkit -R <workspace-root> :test`), its output in the terminal; this needs no GitHub token. With `--github` it dispatches a test workflow (`workflow_dispatch`) on the tests repository instead. GitHub Actions is off on the fleet's repositories apart from a few exceptions, so before dispatching it checks the repository's Actions permission and refuses with a clear message when Actions is off there. `--workflow`, `--ref` and `--wait` apply to `--github` only.

#### :run-tests use case

After a fix, before a release or during a triage session: run the whole workspace's tests with testkit and record them in the baselines (then `:aggregate` and `:sync` read them). On a repository that enables Actions for it (a test repository), `--github` starts the same run there, and `--wait` reports whether it passed.

```mermaid
graph TB
    RT[":run-tests"]
    RT -->|"default"| TK["testkit -R &lt;workspace&gt; :test<br/>on this machine"]
    RT -->|"--github"| AC{"Actions on in<br/>the tests repository?"}
    AC -->|"no"| RF["Refused: run locally<br/>or enable Actions"]
    AC -->|"yes"| GA["workflow_dispatch<br/>(--workflow, --ref)"]
    GA -->|"--wait"| WR["Run's conclusion"]
```

#### :run-tests examples

```bash
# Run the workspace's tests here
issuekit :run-tests

# Dispatch the nightly workflow and wait for its conclusion
issuekit :run-tests --github --wait

# Another workflow, on another branch
issuekit :run-tests --github --workflow smoke.yml --ref dev
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :run-tests: [Summary](#run-tests-summary) | [Use Case](#run-tests-use-case) | [Examples](#run-tests-examples) — [`:resolve`](#resolve) | [`:scan`](#scan)

---

### :scan

#### :scan options

```text
issuekit :scan [<issue-id>] [options]
```

| Option | Description |
| --- | --- |
| `<issue-id>` | Only the tests @code of this issue (optional) |
| `--state=<status>` | Only the tests of the issues at this flow status, read from the issue items |
| `--update` | After the traversal, write the issues' test entries @tests: `ids` and `scanned` of every entry whose project was scanned; a project whose tests name an issue without an entry for it gets one |
| `--missing-tests` | After the traversal, list the test entries of the scanned projects without a full test (a stub or nothing) |
| `--output=<spec>` | The tests of every project as one table (project, testId, issue, file, line) after the traversal, in `plain`, `csv`, `json` or `md`, to stdout or with `<format>:<file>` to the file |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :scan summary

Scans the workspace for tests @code of issues @issues and prints per project each test's ID, file and line, a stub marked `(stub)`. This is the core discovery mechanism — it finds every ID that starts with an issue id, `<issue id>[-<module part>]`, in the test sources of every language testkit runs (Dart, Flutter, Go, Rust, Python, Java, Kotlin, Scala, JavaScript, TypeScript, C, C++): at the start of a test's free-text name (`test('TC-alfkqd-PAR-7: ...')`), or in a marker comment above a test whose name is an identifier (`// test-id: TC-alfkqd-PAR-7` above `func TestParse`, `# test-id: ...` in Python). Which forms each language takes: [Test IDs in Every Language](issue_tracking.md#test-ids-in-every-language). A file holding `issuekit: fixture-ids` is skipped. `:scan` needs no GitHub token.

With `--update` it writes what it found into the issue items' test entries; an id that resolves to no issue is named and not written, a project without a `project_id` is named and not recorded. With `--missing-tests` it lists the entries without a full test. With `--output` it writes every project's tests as one table after the traversal.

#### :scan use case

`:scan` is the bridge between the issue items and the codebase. It answers questions that no other tool can:

```mermaid
graph TB
    subgraph "Questions :scan Answers"
        Q1["What tests @code exist for issue TC-alfkqd?"]
        Q2["Which projects have tests for TC-alfkqd?"]
        Q3["Which issues @issues have no tests yet?"]
        Q4["What's the test coverage for all issues?"]
    end

    SC[":scan"]

    subgraph "How It Works"
        S1["Traverse each project's test sources"]
        S2["Match ids starting with an issue id in test names and test-id: markers"]
        S3["Note file and line"]
        S4["Report results; --update records them"]
    end

    Q1 & Q2 & Q3 & Q4 --> SC --> S1 --> S2 --> S3 --> S4
```

**Scanning for a specific issue:**

```text
$ issuekit :scan TC-alfkqd
>>> tom_build_kit
  -> :scan Found 1 test(s):
TC-alfkqd-BLD-12     test/build/edge_cases_test.dart:4
>>> tom_d4rt
  -> :scan Found 2 test(s):
TC-alfkqd-PAR-8      test/parser/array_null_test.dart:4
TC-alfkqd-PAR-7      test/parser/array_parser_test.dart:6
>>> tom_crypto_go
  -> :scan No tests for issue TC-alfkqd

Done. No errors.
```

Per project, each test ID with its file and line, relative to the project. `:scan` reads no baseline: whether the tests pass is what `:verify` and `:sync` report.

**Recording the tests in the test entries:**

```text
$ issuekit :scan --update
...
Updated the test entries of 2 issue(s):
  TC-alfkqd — BK: TC-alfkqd-BLD-12; D4: TC-alfkqd-PAR-7, TC-alfkqd-PAR-8
  TC-algaBC — BK: -
```

`TC-algaBC` has an entry for `BK`, which holds no test of it any more: its `ids` become empty. `BK` had no entry for `TC-alfkqd` before; it was added.

**Detecting missing tests:**

```mermaid
graph LR
    STUB["Stub TC-algaBD in the code<br/>(no module part yet)"]
    FULL["Test @code TC-alfkqd-PAR-7<br/>(full test ID)"]

    SC[":scan --missing-tests"]
    SC -->|"detects"| STUB
    SC -->|"does NOT flag"| FULL
```

A stub is a test written with the issue id alone, `TC-algaBD` (`test('TC-algaBD: Timeout in long-running scripts', ..., skip: 'stub')`, or `// test-id: TC-algaBD` above a declaration): the issue's place in the code before its reproduction test exists. `--missing-tests` lists the test entries whose project holds a stub or no test of the issue:

```text
$ issuekit :scan --missing-tests
...
Missing tests (2):
  TC-algaBD D4: stub only (assigned)
  TC-algaBE BK: no test (assigned)
```

This is the signal that drives test creation — Copilot or a developer sees which issues need reproduction tests.

#### :scan examples

```bash
# Scan for all tests @code of issue TC-alfkqd
issuekit :scan TC-alfkqd

# Scan all issue-linked tests across the workspace
issuekit :scan

# Record the tests in the issues' test entries
issuekit :scan --update

# Only scan tom_d4rt
issuekit :scan --project tom_d4rt

# The test entries without a full test
issuekit :scan --missing-tests

# Only the tests of issues at flow status testing
issuekit :scan --state testing

# Export scan results as CSV
issuekit :scan --output=csv:scan_results.csv
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :scan: [Summary](#scan-summary) | [Use Case](#scan-use-case) | [Examples](#scan-examples) — [`:run-tests`](#run-tests) | [`:search`](#search)

---

### :search

#### :search options

```text
issuekit :search "<text>" [options]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest |
| `--archived` | Search the archive too |
| `--output <format>` | `plain`, `csv`, `json`, `md`, or `<format>:<file>` |

#### :search summary

Lists the issues whose id, title, text, notes, context, expected behaviour, root cause or resolution contain the text, ignoring case.

#### :search examples

```bash
issuekit :search RangeError
issuekit :search parser --quest tom_d4rt --archived --output=md
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :search: [Summary](#search-summary) | [Examples](#search-examples) — [`:scan`](#scan) | [`:show`](#show)

---

### :show

#### :show options

```text
issuekit :show <issue-id>
issuekit :show <old test entry id>      # D4-42: a migrated issue
issuekit :show <repo>#<number>          # tom_issues#42: a migrated issue
```

#### :show summary

Prints everything the issue item holds: quest, product and archive state, flow status and core status, severity, reporter, report, dates, tags, labels, context, expected, root cause, resolution, duplicate, candidate, change items, test entries (per project its module, the test ids of the last `:scan --update` with when it ran, and the specification sections its tests are derived from), the flow's history, its text and notes. An id of a retired quest names that quest; an id that resolves nowhere is refused. A migrated issue is found by its old name too: an old test entry id (`D4-42`) or the old issue as `<repo>#<number>` (`tom_issues#42`, `al-the-bear/tom_issues#42`), by its `migrated_from`.

#### :show examples

```bash
issuekit :show TC-alfkqd
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :show: [Summary](#show-summary) | [Examples](#show-examples) — [`:search`](#search) | [`:snapshot`](#snapshot)

---

### :snapshot

#### :snapshot options

```text
issuekit :snapshot [options]
```

| Option | Description |
| --- | --- |
| `--issues-only` | Only snapshot issues @issues from tom_issues |
| `--tests-only` | Only snapshot test entries @tests from tom_tests |
| `--output=<dir>` | Output folder (default: `snapshots/` of the tests clone, `issuekit: tests_clone:`) |
| `-n`, `--dry-run` | Fetch nothing, write nothing; say where it would write |

#### :snapshot summary

Exports all issues @issues from tom_issues and all test entries @tests from tom_tests, open and closed, to dated JSON files: `<folder>/issues/snapshot_<YYYYMMDD>.json` and `<folder>/tests/snapshot_<YYYYMMDD>.json`, the folder being `--output` or the tests clone's `snapshots/` (a second snapshot on the same day replaces the first). Without either it prints the counts and writes nothing. It commits nothing: the person or workflow that runs it commits the files to tom_tests for git-based versioning.

#### :snapshot use case

The snapshots ensure that all issue tracking data is preserved and versioned. `:snapshot` exports the complete state of both GitHub Issue trackers:

```mermaid
graph TB
    SN[":snapshot"]

    subgraph "tom_issues (@issues)"
        I1["Issue #42"]
        I2["Issue #56"]
        I3["Issue #103"]
    end

    subgraph "tom_tests (@tests)"
        T1["Test entry D4-42"]
        T2["Test entry BK-56"]
        T3["Test entry CR-103"]
    end

    subgraph "Snapshot Files"
        F1["tom_tests/snapshots/issues/<br/>snapshot_20260211.json"]
        F2["tom_tests/snapshots/tests/<br/>snapshot_20260211.json"]
    end

    I1 & I2 & I3 --> SN --> F1
    T1 & T2 & T3 --> SN --> F2
```

A person runs `:snapshot` and commits the files; on a repository that has GitHub Actions on, a workflow can do the same:

```mermaid
sequenceDiagram
    participant GA as issuekit :snapshot<br/>(by hand or a workflow)
    participant GH1 as tom_issues<br/>(@issues)
    participant GH2 as tom_tests<br/>(@tests)
    participant FS as tom_tests<br/>(file system)
    participant GIT as Git

    GA->>GH1: Fetch all issues via API
    GA->>GH2: Fetch all test entries via API
    GA->>FS: Write snapshots/issues/snapshot_YYYYMMDD.json
    GA->>FS: Write snapshots/tests/snapshot_YYYYMMDD.json
    Note over GA,GIT: then, by hand or in the workflow
    GA->>GIT: git add snapshots/ && git commit
    Note over GIT: Versioning via git history
```

**Recovery scenarios:**

| Scenario | Recovery Command |
| --- | --- |
| Accidental issue deletion | `issuekit :import snapshots/issues/snapshot_20260210.json` |
| Test entry corruption | `issuekit :import snapshots/tests/snapshot_20260210.json --repo tests` |
| Full disaster recovery | Import both snapshots from previous date |
| Audit/history | `git log --oneline snapshots/` to see daily changes |

Output (workspace `/work/ws`, `tests_clone: ../tom_tests`):

```text
$ issuekit :snapshot
Snapshot created: 5 issues, 1 tests
Wrote /work/tom_tests/snapshots/issues/snapshot_20261203.json
Wrote /work/tom_tests/snapshots/tests/snapshot_20261203.json

Done. No errors.
```

**Snapshot file format:**

```json
{
  "exported_at": "2026-12-03T10:18:31.045429Z",
  "source": "al-the-bear/tom_issues",
  "issues": [
    {
      "number": 42,
      "title": "Array parser crashes on empty arrays",
      "state": "open",
      "labels": [
        "testing",
        "severity:high",
        "project:D4"
      ],
      "body": "Parsing `[]` throws a RangeError instead of returning an empty list.",
      "created_at": "2026-07-27T12:00:01.000Z",
      "updated_at": "2026-07-27T12:00:01.000Z"
    }
  ]
}
```

`:import` reads a snapshot file: it creates an issue from each entry's title, body and labels (new numbers; comments are not in a snapshot). Each day's snapshot is a complete point-in-time export, enabling recovery to any date.

#### :snapshot examples

```bash
# Full snapshot (both issues and tests)
issuekit :snapshot

# Only snapshot issues @issues
issuekit :snapshot --issues-only

# Only snapshot test entries @tests
issuekit :snapshot --tests-only

# Custom output directory
issuekit :snapshot --output=backups/2026-02/

# Snapshot and commit, in the tests clone
issuekit :snapshot && \
  git -C ../tom_tests add snapshots/ && \
  git -C ../tom_tests commit -m "Snapshot $(date +%Y-%m-%d)"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :snapshot: [Summary](#snapshot-summary) | [Use Case](#snapshot-use-case) | [Examples](#snapshot-examples) — [`:show`](#show) | [`:status`](#status)

---

### :status

#### :status options

```text
issuekit :status <issue-id> <status> [options]
```

| Option | Description |
| --- | --- |
| `--of <issue-id>` | With `duplicate`: the original |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :status summary

Moves the issue to the named status by any transition the flow allows; the flow and its actors are as for the named commands.

#### :status examples

```bash
issuekit :status TC-alfkqd assigned
issuekit :status TC-alfkqd new --by tool --note "regression"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :status: [Summary](#status-summary) | [Examples](#status-examples) — [`:snapshot`](#snapshot) | [`:summary`](#summary)

---

### :summary

#### :summary options

```text
issuekit :summary [options]
```

| Option | Description |
| --- | --- |
| `--quest <quest>` | Only this quest |
| `--archived` | Count the archive too |
| `--output <format>` | `plain` (the dashboard), `csv` or `md` (rows `group,name,count`), `json` (`total`, `byStatus`, `bySeverity`, `byQuest`, `byProduct`, `missingTests`), or `<format>:<file>` |

#### :summary summary

Counts the issues by flow status, severity, quest and product; _Missing tests_ counts the `assigned` issues none of whose test entries has a test yet.

#### :summary examples

```bash
issuekit :summary
issuekit :summary --quest tom_core --output=json
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :summary: [Summary](#summary-summary) | [Examples](#summary-examples) — [`:status`](#status) | [`:sync`](#sync)

---

### :sync

#### :sync options

```text
issuekit :sync [options]
```

| Option | Description |
| --- | --- |
| `--auto` | Make the suggested moves, by the tool: reopen the regressions, move the others |
| `--dry-run`, `-n` | With `--auto`: apply nothing |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :sync summary

Moves the issue items @issues by their tests' @code results across the workspace. Per project it reads the issue-linked tests and their latest testkit baseline status; then it reads each linked issue item — an archived one included — and prints the Sync Report: the issues whose flow the tests call for moving. With `--auto` it makes the moves, each by the tool (`by: tool`). This is the automation backbone — run after each test run. It needs no GitHub token.

| Issue status | Tests | Suggested |
| --- | --- | --- |
| `resolved` or `closed` | a linked test fails | → `new`: a regression, the issue is reopened — an archived one moved back to its live file — with a note naming the failing tests |
| `assigned` | a full linked test exists | → `testing` |
| `testing` | every linked test passes (none failing, none missing from the baselines) | → `verifying` |
| `verifying` | a linked test fails | → `testing` |

Any other issue is left as it is: an issue in `testing` whose reproduction test still fails is what `testing` means, and an issue at `new` or `analyzed` is assigned first. Stubs (`TC-alfkqd`) count as no test. An id that resolves to no issue is named under _Not checked_.

#### :sync use case

`:sync` is the command that closes the feedback loop. It cross-references every issue item @issues the tests name with the actual test @code results in the codebase:

```mermaid
graph TB
    SY[":sync"]

    subgraph "For assigned issues @issues"
        A1["Scan for full tests @code"]
        A2{"Full test found?"}
        A3["Suggest → testing"]
        A4["No change"]
        A1 --> A2
        A2 -->|"Yes"| A3
        A2 -->|"No (still stub)"| A4
    end

    subgraph "For testing and verifying issues @issues"
        T1["Check test results"]
        T2{"All tests pass?"}
        T3["testing: suggest → verifying"]
        T4["verifying: suggest → testing"]
        T1 --> T2
        T2 -->|"Yes"| T3
        T2 -->|"No"| T4
    end

    subgraph "For resolved/closed issues @issues"
        R1["Check for regressions"]
        R2{"Any test fails?"}
        R3["REOPEN the issue item @issues<br/>(an archived one moves back)"]
        R4["All clear"]
        R1 --> R2
        R2 -->|"Yes (OK → X)"| R3
        R2 -->|"No"| R4
    end

    SY --> A1 & T1 & R1
```

**The regression loop:**

```mermaid
graph LR
    FIX["Bug fixed<br/>test passes"] --> CLOSE["Issue @issues closed"]
    CLOSE --> NIGHT["Later :sync"]
    NIGHT --> CHK{"Test still passes?"}
    CHK -->|"OK"| CLOSE
    CHK -->|"FAIL"| REOPEN["Issue @issues reopened<br/>Note: 'Regression: TC-alfkqd-PAR-7 fails'"]
    REOPEN --> FIX
```

Without `--auto`, `:sync` reports suggested changes but doesn't apply them. With `--auto`, it applies transitions and reopens automatically — what a test workflow runs after the tests.

Output: `TC-alfkqd` is at `testing` with one reproduction test still failing (no change), `TC-algaBC` is `resolved` and its test now fails, `CRY-almcde` is `assigned` and its test exists:

```text
$ issuekit :sync
>>> tom_build_kit
  -> :sync 2 issue-linked test(s): 1 passing, 1 failing
>>> tom_d4rt
  -> :sync 2 issue-linked test(s): 1 passing, 1 failing
>>> tom_crypto_go
  -> :sync 1 issue-linked test(s): 1 failing
Sync Report
===========

Issue       Current   Suggested  Reason
----------  --------  ---------  ---------------------------------
CRY-almcde  assigned  → testing  Full test CRY-almcde-ENC-4 found
TC-algaBC   resolved  → new      Regression: TC-algaBC-BLD-3 fails

Run with --auto to apply changes.

Done. No errors.
```

With `--auto` the last line is `Applied 2 change(s).`; with `--auto -n` it is `Dry run: nothing applied.`; when no issue needs a change the report says `No changes suggested.`

#### :sync examples

```bash
# Show what would change (the default)
issuekit :sync

# --auto, applying nothing
issuekit :sync --auto -n

# Apply all changes automatically
issuekit :sync --auto

# Sync only the tests of tom_d4rt
issuekit :sync --project tom_d4rt

# In a test workflow, after the tests
issuekit :sync --auto
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :sync: [Summary](#sync-summary) | [Use Case](#sync-use-case) | [Examples](#sync-examples) — [`:summary`](#summary) | [`:testing`](#testing)

---

### :testing

#### :testing options

```text
issuekit :testing <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user`, `agent` or `tool`; checked against the issue flow. Default: `tool` where the flow lets the tool make it, else `user` |

#### :testing summary

Moves the issue's flow to `testing` (from `assigned`, `blocked` or `verifying`) once a reproduction test exists: it scans the projects of the issue's test entries for the issue's tests and refuses while none is a full test (a stub is not). Without `--note` the move's note names the tests found. An issue without test entries is refused (`:assign` it first). A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

```text
$ issuekit :testing TC-alfkqd
TC-alfkqd: assigned → testing (Full test TC-alfkqd-PAR-7 found)
```

#### :testing examples

```bash
issuekit :testing TC-alfkqd
issuekit :testing TC-alfkqd --by agent --note "seen in CI"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :testing: [Summary](#testing-summary) | [Examples](#testing-examples) — [`:sync`](#sync) | [`:validate`](#validate)

---

### :validate

#### :validate options

```text
issuekit :validate [options]
```

| Option | Description |
| --- | --- |
| `--fix` | Automatically fix simple conflicts (e.g., remove duplicate regular IDs after promotion) |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :validate summary

Checks the test @code IDs of every project it visits: no ID twice in a project, no regular test beside the test it was promoted to (the regular ID carries the project's `project_id` and its project-specific part is a promoted test's module part). With `--fix` the regular one is commented out.

After the traversal it checks the issue-linked IDs it found: each resolves to an issue (an archived issue's and a retired quest's resolve; an id whose key no quest has, or that names no issue of its quest, is a `test-id` finding), and a module part is its issue's in one project only. Then it checks the quests' issue files once: every issue file reads and holds only issue items, no issue item stands in another todo file, each issue carries its quest's key and its file's product, has its `issue` flow entry at a known status with the core status the flow gives, ids are unique across the workspace ignoring case, no quest key is held by two quests, no quest key equals the `project_id` of a project the traversal visited (keys and project ids are one namespace), and no repository is an incoming repository of two quests (`intake-claimed-twice`). Any finding fails the run. With a GitHub token it also lists the repositories of `repos.yaml` that no quest takes in but that hold open reports.

#### :validate use case

```mermaid
graph TB
    VA[":validate"]

    subgraph "Check 1: an ID twice"
        C1["Test @code D4-PAR-15 in parser_test.dart<br/>Test @code D4-PAR-15 in other_test.dart"]
        C1R["ERROR: Duplicate D4-PAR-15"]
    end

    subgraph "Check 2: Regular + promoted conflict"
        C2["D4-PAR-15 exists<br/>TC-alfkqd-PAR-15 also exists"]
        C2R["ERROR: PAR-15 exists both as<br/>regular and promoted"]
    end

    subgraph "Check 3: Issue-linked IDs"
        C3["TC-alfkqz-PAR-7<br/>but quest TC has no issue TC-alfkqz"]
        C3R["test-id finding"]
    end

    VA --> C1 --> C1R
    VA --> C2 --> C2R
    VA --> C3 --> C3R
```

Output: in tom_d4rt, `D4-PAR-15` stands in two files and was also promoted to `TC-alfkqd-PAR-15`, and `TC-alfkqz-PAR-9` names an issue that does not exist:

```text
$ issuekit :validate
>>> tom_build_kit
  -> :validate 2 tests validated — no issues
>>> tom_d4rt
  -> :validate ERROR: 2 error(s):
Duplicate D4-PAR-15: test/parser/array_parser_test.dart:5 AND test/parser/other_test.dart:4
Conflict: regular D4-PAR-15 AND promoted TC-alfkqd-PAR-15
>>> tom_crypto_go
  -> :validate 2 tests validated — no issues
  -> :validate ERROR: Issues: 1 finding(s):
test-id TC-alfkqz-PAR-9: in D4 names no issue: no issue TC-alfkqz in quest tom_cli
Unowned repositories with open reports: not listed (no GitHub token)
```

The per-project checks report paths relative to the project. An error fails the run (exit 1).

Run `:validate` after bulk promotions, imports, or test reorganizations to ensure the ID scheme is consistent.

#### :validate examples

```bash
# Validate the entire workspace
issuekit :validate

# Validate only tom_d4rt
issuekit :validate --project tom_d4rt

# Validate and auto-fix simple conflicts
issuekit :validate --fix
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :validate: [Summary](#validate-summary) | [Use Case](#validate-use-case) | [Examples](#validate-examples) — [`:testing`](#testing) | [`:verify`](#verify)

---

### :verify

#### :verify options

```text
issuekit :verify <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user`, `agent` or `tool`; checked against the issue flow. Default: `tool` |

#### :verify summary

Moves the issue's flow to `verifying` (from `testing`) once every test of the issue passes: it scans the projects of the issue's test entries and reads each test's result in its project's latest testkit baseline, and refuses while a test is not run or fails (naming each). A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

```text
$ issuekit :verify TC-alfkqd
Error: TC-alfkqd: not every test passes in the latest baselines: TC-alfkqd-PAR-8 fails
```

#### :verify examples

```bash
issuekit :verify TC-alfkqd
issuekit :verify TC-alfkqd --by agent --note "seen in CI"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :verify: [Summary](#verify-summary) | [Examples](#verify-examples) — [`:validate`](#validate) | [`:wontfix`](#wontfix)

---

### :wontfix

#### :wontfix options

```text
issuekit :wontfix <issue-id> [options]
```

| Option | Description |
| --- | --- |
| `--note <text>` | A line `[<time>] issue: <from> → <to> (<by>): <text>` in the issue's notes |
| `--by <actor>` | Who makes the move: `user` (default), `agent` or `tool`; checked against the issue flow |

#### :wontfix summary

Moves the issue's flow to `wontfix` (from `new` or `analyzed`). Intended behaviour or out of scope; the core status becomes `cancelled`. A move the flow does not allow, or one the actor may not make, is refused with the reason and changes nothing.

#### :wontfix examples

```bash
issuekit :wontfix TC-alfkqd
issuekit :wontfix TC-alfkqd --by agent --note "seen in CI"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :wontfix: [Summary](#wontfix-summary) | [Examples](#wontfix-examples) — [`:verify`](#verify)

---

## Related Documentation

- [Issue Tracking — Concept and Workflow](issue_tracking.md) — Architecture, design principles, full conceptual documentation
- [Test Tracking — Concept and Workflow](../../tom_test_kit/doc/test_tracking.md) — Testkit workflow and commands
- [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) — Standard navigation options
- [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md) — Configuration and project discovery

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands)
