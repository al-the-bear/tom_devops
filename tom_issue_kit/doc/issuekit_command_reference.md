# issuekit — Command Reference

Complete command reference for the `issuekit` CLI. Each command includes options, a use-case summary, detailed workflow explanation with diagrams, and usage examples for different scenarios.

For the underlying concepts, architecture, and design principles, see [Issue Tracking — Concept and Workflow](issue_tracking.md).

**Terminology:** This document uses `@issues` for entries in `tom_issues`, `@tests` for test entries in `tom_tests`, and `@code` for tests in project source code. See [Terminology](issue_tracking.md#terminology) for full definitions.

---

## Table of Contents

1. [Introduction](#introduction)
   - [Architecture Overview](#architecture-overview)
   - [ID Scheme](#id-scheme)
   - [Issue Lifecycle](#issue-lifecycle)
   - [The Pipeline](#the-pipeline)
   - [Convention-Based Test Linking](#convention-based-test-linking)
   - [Project Traversal Options](#project-traversal-options)
2. [Commands](#commands)
   - [`:aggregate`](#aggregate)
   - [`:analyze`](#analyze)
   - [`:assign`](#assign)
   - [`:close`](#close)
   - [`:edit`](#edit)
   - [`:export`](#export)
   - [`:import`](#import)
   - [`:init`](#init)
   - [`:link`](#link)
   - [`:list`](#list)
   - [`:new`](#new)
   - [`:promote`](#promote)
   - [`:reopen`](#reopen)
   - [`:resolve`](#resolve)
   - [`:run-tests`](#run-tests)
   - [`:scan`](#scan)
   - [`:search`](#search)
   - [`:show`](#show)
   - [`:snapshot`](#snapshot)
   - [`:summary`](#summary)
   - [`:sync`](#sync)
   - [`:testing`](#testing)
   - [`:validate`](#validate)
   - [`:verify`](#verify)

---

## Introduction

`issuekit` is the issue tracking CLI for the Tom Framework. It bridges the gap between discovering a problem and confirming it is fixed — across a multi-repository workspace, using GitHub Issues as the database and convention-based test linking for traceability.

This reference documents every command in detail. The introduction recaps the essential architecture and conventions; for the full conceptual discussion see [Issue Tracking — Concept and Workflow](issue_tracking.md).

### Architecture Overview

issuekit operates across three GitHub repositories and any number of project repositories. It uses **two GitHub Issue trackers** — `tom_issues` for problem reports (@issues) and `tom_tests` for test entries (@tests).

```mermaid
graph TB
    subgraph "Public"
        TI["tom_issues<br/>GitHub Issues tab<br/>Problem reports (@issues)"]
    end

    subgraph "Private"
        TT["tom_tests<br/>GitHub Issues tab<br/>Test entries (@tests)<br/>+ Baselines + Snapshots"]
    end

    subgraph "Project Repositories (public or private)"
        P1["tom_module_d4rt<br/>Code + tests (@code)"]
        P2["tom_module_basics<br/>Code + tests (@code)"]
        P3["tom_module_crypto<br/>Code + tests (@code)"]
        PN["... other repos"]
    end

    Reporter -->|files issue @issues| TI
    Copilot -->|"files issue @issues via issuekit"| TI

    IK["issuekit CLI"]

    TI <-->|"GitHub API<br/>read/update @issues"| IK
    TT <-->|"GitHub API<br/>read/update @tests"| IK
    IK -->|"scan for tests @code"| P1
    IK -->|"scan for tests @code"| P2
    IK -->|"scan for tests @code"| P3
    IK -->|aggregate results + snapshots| TT

    GA["GitHub Action<br/>in tom_tests"] -->|"checkout all repos<br/>run testkit"| P1
    GA -->|"checkout all repos<br/>run testkit"| P2
    GA -->|"checkout all repos<br/>run testkit"| P3
    GA -->|commit baselines + snapshots| TT
    GA -->|"update @issues via API"| TI
```

| Repository | Visibility | Purpose |
| --- | --- | --- |
| **`tom_issues`** | Public | External issue intake (@issues) — reporters file issues here |
| **`tom_tests`** | Private | Test entries (@tests) as GitHub Issues — project/module metadata, consolidated baselines, snapshots |
| **Project repos** | Public or private | Contain the actual code and tests (@code) |

### Key Actors

| Actor | Role |
| --- | --- |
| **Reporter** | Files an issue (@issues) in `tom_issues` (human or Copilot) |
| **Triage** | Analyzes root cause, assigns to project, creates test entry @tests (`:analyze`, `:assign`) |
| **Developer / Copilot** | Creates test (@code), fixes bug, verifies |
| **issuekit** | Orchestrates lifecycle, scans tests, syncs state |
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

Wherever a command takes `--project` (`:new`, `:analyze`, `:assign`, `:edit`, `:list`, `:export`), the value may be the project's `project_id`, its name or its folder name: `--project tom_d4rt` and `--project D4` name the same project, and the command stores its `project_id` (labels `project:D4`, test entries `[D4-42]`). A value that names no project of the workspace, several, or one without a `project_id` in its `buildkit.yaml` is refused.

**Issue IDs** (@issues) — just the GitHub Issue number in `tom_issues`: `#42`, `#103`.

**Test IDs** (@tests and @code) — two forms:

```mermaid
graph LR
    subgraph "Regular Test ID"
        R["D4-PAR-15"]
        R1["Project: D4"] --> R
        R2["Project-specific: PAR-15"] --> R
    end

    subgraph "Issue-Linked Test ID"
        I["D4-42-PAR-7"]
        I1["Project: D4"] --> I
        I2["Issue @issues: #42"] --> I
        I3["Project-specific: PAR-7"] --> I
    end

    subgraph "Stub (needs test)"
        S["D4-42"]
        S1["Project: D4"] --> S
        S2["Issue @issues: #42"] --> S
    end
```

| Form | Format | Example | When |
| --- | --- | --- | --- |
| Regular | `<PROJECT_ID>-<project-specific>` | `D4-PAR-15` | Normal development |
| Issue-linked | `<PROJECT_ID>-<issue>-<project-specific>` | `D4-42-PAR-7` | Linked to an issue @issues |
| Stub | `<PROJECT_ID>-<issue>` | `D4-42` | Issue assigned, no test @code yet |

**Promotion**: `D4-PAR-15` → `D4-42-PAR-15` (insert issue number; project-specific part stays the same).

**Uniqueness**: The `<project-specific>` part must be unique within the project. issuekit `:validate` checks this.

### Issue Lifecycle

Issues (@issues) move through a defined state machine, with each transition driven by an issuekit command:

```mermaid
stateDiagram-v2
    [*] --> NEW : new
    NEW --> ANALYZED : analyze
    NEW --> ASSIGNED : assign (project known)
    NEW --> DUPLICATE : duplicate detected
    NEW --> WONTFIX : out of scope

    ANALYZED --> ASSIGNED : assign

    ASSIGNED --> TESTING : testing (test created)
    ASSIGNED --> BLOCKED : external blocker

    TESTING --> VERIFYING : verify (all pass)
    TESTING --> BLOCKED : external blocker

    VERIFYING --> RESOLVED : resolve (confirmed)
    VERIFYING --> TESTING : verification fails

    RESOLVED --> CLOSED : close
    RESOLVED --> NEW : sync (regression)

    CLOSED --> NEW : sync (regression)

    BLOCKED --> ASSIGNED : blocker removed
    BLOCKED --> TESTING : blocker removed
```

| State | issuekit command | What happens |
| --- | --- | --- |
| → NEW | `:new` | Issue @issues created in `tom_issues` via API |
| → ANALYZED | `:analyze` | Root cause recorded, comment added |
| → ASSIGNED | `:assign` | Project identified, test entry @tests created in `tom_tests` with stub ID, labels updated |
| → TESTING | `:testing` | Full test @code verified (not just stub), label updated |
| → VERIFYING | `:verify` | All linked tests @code pass, label updated |
| → RESOLVED | `:resolve` | Fix confirmed by reporter, label updated |
| → CLOSED | `:close` | Issue @issues closed via API |
| → NEW (reopen) | `:sync` / `:reopen` | Regression detected or manual reopen |

### The Pipeline

The complete issue-to-resolution flow, showing which commands drive each step:

```mermaid
graph TB
    A["1. :new<br/>Issue @issues reported in tom_issues (#42)"] --> B["2. :analyze<br/>Root cause identified"]
    B --> B2["3. :assign --project tom_d4rt<br/>Test entry @tests created in tom_tests<br/>Stub D4-42, labels: project:D4"]
    B2 --> C["4. :scan --missing-tests<br/>Detects stub without test"]
    C --> C2["5. Developer creates test @code<br/>D4-42-PAR-7 (FAIL)"]
    C2 --> C3["6. :testing 42<br/>Confirms test exists"]
    C3 --> D["7. Developer fixes bug"]
    D --> E["8. testkit :test<br/>D4-42-PAR-7: OK/X"]
    E --> F["9. :verify 42<br/>All tests pass → VERIFYING"]
    F --> G["10. Reporter confirms<br/>(human verification)"]
    G --> H["11. :resolve 42 + :close 42<br/>Updates @issues via API"]
    H --> I["12. Test D4-42-PAR-7<br/>permanent regression guard"]
    I --> J{"Regression?"}
    J -->|"test fails later"| K[":sync detects<br/>reopens #42"]
    K --> C2
    J -->|"test keeps passing"| L["Issue @issues stays closed"]
```

### Copilot Cross-Project Issue Reporting

Copilot sessions can file issues (@issues) against other projects and pick them up later:

```mermaid
sequenceDiagram
    participant C1 as Copilot Session 1<br/>(working on tom_d4rt)
    participant GH1 as tom_issues<br/>(@issues)
    participant GH2 as tom_tests<br/>(@tests)
    participant C2 as Copilot Session 2<br/>(triage session)
    participant C3 as Copilot Session 3<br/>(working on tom_crypto)

    Note over C1: Discovers bug in tom_crypto<br/>while working on tom_d4rt
    C1->>GH1: :new "Cipher fails on empty input"<br/>--reporter copilot

    Note over C2: Triage session reviews new issues
    C2->>GH1: :list --state new
    C2->>GH1: :analyze 103 --project tom_crypto
    Note over GH2: Test entry @tests CR-103 created<br/>labels: project:CR, module:cipher

    Note over C3: Working on tom_crypto,<br/>checks for assigned issues @issues
    C3->>GH2: :scan --missing-tests
    Note over C3: Sees CR-103 stub (no test yet)
    C3->>C3: Creates test @code CR-103-ENC-4
    C3->>GH1: :testing 103
    Note over C3: Fixes bug, test passes
    C3->>GH1: :verify 103
```

### Convention-Based Test Linking

The mechanism that connects issues (@issues) to tests (@code) without a database:

```mermaid
graph TB
    subgraph "Linking Mechanism"
        A["1. :assign 42 --project tom_d4rt<br/>Creates test entry @tests D4-42 in tom_tests"]
        B["2. Developer writes test @code<br/>D4-42-PAR-7 in source"]
        C["3. :scan 42<br/>Scans test sources for 'D4-42-'"]
        D["4. testkit tracks it<br/>as normal test"]
        E["5. :verify reads baselines<br/>checks pass/fail"]
        F["6. :sync updates @issues<br/>based on test results"]
    end

    A --> B --> C --> D --> E --> F
```

| What | How |
| --- | --- |
| Find all tests for issue #42 | Scan the projects' test sources for `<PROJECT_ID>-42-` in test names and `test-id:` marker comments |
| Find which project owns issue #42 | Query `tom_tests` for test entries with `42` in ID, read `project:` label |
| Check test status | Read the latest testkit baseline, `testlog/baseline_*.csv` (else `doc/`), by ID or by the name the runner reports |
| Detect missing tests | Look for stubs (`D4-42`) without project-specific parts |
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
Project  Test ID       Description                           Issue  0210_1430  0211_0800
-------  ------------  ------------------------------------  -----  ---------  ---------
BK       BK-42-BLD-12  Build with an empty pubspec list      #42    OK         OK
BK       BK-56-BLD-3   Build in a path with spaces           #56    OK         X
D4       D4-42-PAR-8   Array parser null element             #42    X          X
D4       D4-42-PAR-7   Array parser crashes on empty arrays  #42    X          OK
CR       CR-103-ENC-4  TestCipherEmptyInput                  #103   X          X

Regression: BK-56-BLD-3 (#56) OK → X
Fix: D4-42-PAR-7 (#42) X → OK
No tests clone configured (issuekit: tests_clone: in buildkit_master.yaml): nothing written to the tests repository.

Done. No errors.
```

The description is the test's name after its ID; for a test with a `test-id:` marker it is the name of its declaration (`TestCipherEmptyInput`). Stubs (`D4-120`) are left out: they have no results. With `tests_clone` set, the last line names the two files written instead, and the consolidated baseline is the same table as CSV:

```csv
Project,Test ID,Description,Issue,0210_1430,0211_0800
BK,BK-42-BLD-12,Build with an empty pubspec list,#42,OK,OK
BK,BK-56-BLD-3,Build in a path with spaces,#56,OK,X
D4,D4-42-PAR-8,Array parser null element,#42,X,X
D4,D4-42-PAR-7,Array parser crashes on empty arrays,#42,X,OK
CR,CR-103-ENC-4,TestCipherEmptyInput,#103,X,X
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

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :aggregate: [Summary](#aggregate-summary) | [Use Case](#aggregate-use-case) | [Examples](#aggregate-examples) — [`:analyze`](#analyze) | [`:verify`](#verify)

---

### :analyze

#### :analyze options

```text
issuekit :analyze <issue-number> [options]
```

| Option | Description |
| --- | --- |
| `--root-cause=<text>` | Explanation of the root cause |
| `--project=<name>` | Identified target project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id` (also triggers assignment + test entry creation @tests) |
| `--module=<name>` | Identified target module within the project (a `module:` label on the test entry @tests) |
| `--note=<text>` | Additional analysis notes |

#### :analyze summary

Records analysis findings for an issue @issues — root cause, affected project, and module. Adds a structured comment to the GitHub Issue in tom_issues. If `--project` is provided, also assigns the issue and creates a test entry @tests (stub) in tom_tests, combining the `:analyze` and `:assign` steps.

#### :analyze use case

After an issue @issues is filed (`:new`), someone must investigate it: what's the root cause, and which project owns the fix? This is the triage step.

`:analyze` records the findings directly on the issue @issues as a structured comment. This creates an audit trail — future readers can see the reasoning behind the project assignment.

```mermaid
graph TB
    subgraph "Before :analyze"
        I1["Issue @issues #42<br/>State: NEW<br/>Title: Array parser crashes<br/>No analysis yet"]
    end

    A[":analyze 42<br/>--root-cause '...'<br/>--project tom_d4rt"]

    subgraph "After :analyze"
        I2["Issue @issues #42<br/>State: ASSIGNED<br/>Labels: assigned"]
        T2["Test entry @tests D4-42<br/>in tom_tests<br/>Labels: project:D4, stub"]
    end

    I1 --> A --> I2
    A --> T2
```

When `--project` is provided, `:analyze` is a two-in-one command: it records the analysis AND assigns the issue. Without `--project`, it only records the analysis and moves the issue to `ANALYZED`.

```mermaid
graph LR
    NEW -->|":analyze (no project)"| ANALYZED
    NEW -->|":analyze --project X"| ASSIGNED
    ANALYZED -->|":assign"| ASSIGNED
```

The analysis comment on the issue @issues includes:

- Root cause explanation
- Target project and module (if identified)
- Additional notes
- Timestamp and analyst identity

This information helps the developer who later creates the test @code understand what to test and where to look.

#### :analyze examples

```bash
# Analyze with root cause and project (combines analyze + assign)
issuekit :analyze 42 \
  --root-cause "Array parser does not handle length-0 case in _parseArrayElements()" \
  --project tom_d4rt \
  --module parser

# Analyze without assigning (root cause unclear, needs more investigation)
issuekit :analyze 42 \
  --note "Likely a parser issue, but could also be in the tokenizer. Need to check both."

# Analyze with project but no module
issuekit :analyze 103 \
  --root-cause "CipherEngine.encrypt does not guard against empty input" \
  --project tom_crypto
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :analyze: [Summary](#analyze-summary) | [Use Case](#analyze-use-case) | [Examples](#analyze-examples) — [`:aggregate`](#aggregate) | [`:assign`](#assign)

---

### :assign

#### :assign options

```text
issuekit :assign <issue-number> --project=<name> [options]
```

| Option | Description |
| --- | --- |
| `--project=<name>` | Target project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id` (required) |
| `--module=<name>` | Target module within the project (a `module:` label on the test entry @tests) |
| `--assignee=<name>` | Person or entity responsible for the fix |

#### :assign summary

Assigns an issue @issues to a specific project by creating a test entry @tests (stub) in tom_tests with the appropriate project label. Updates the issue @issues labels to `assigned`. This is the step that establishes ownership — after assignment, the issue belongs to a project and appears in that project's scan results.

#### :assign use case

Once the root cause is identified (via `:analyze` or direct knowledge), the issue @issues must be assigned to the project that owns the fix. `:assign` does three things:

1. Creates a **test entry @tests** (stub `D4-42`) in tom_tests — this is the initial link between the issue and the project
2. Updates the test entry **labels** in tom_tests to `project:<PROJECT_ID>`, `stub`, and optionally `module:<MODULE_ID>`
3. Updates the issue @issues **labels** in tom_issues to `assigned`
4. Adds a **comment** to the issue @issues noting the assignment

```mermaid
graph TB
    subgraph "Before :assign"
        I1["Issue @issues #42<br/>State: ANALYZED<br/>No project assignment"]
    end

    A[":assign 42 --project tom_d4rt"]

    subgraph "After :assign"
        I2["Issue @issues #42<br/>State: ASSIGNED<br/>Labels: assigned"]
        T2["Test entry @tests D4-42<br/>in tom_tests<br/>Labels: project:D4, stub"]
    end

    subgraph "Detectable by"
        S1[":scan --missing-tests<br/>Shows D4-42 as 'needs test @code'"]
        S2[":list --project tom_d4rt<br/>Issue appears in project list"]
    end

    I1 --> A --> I2
    A --> T2
    T2 --> S1
    I2 --> S2
```

The stub test entry `D4-42` is critical: it signals to `:scan --missing-tests` that this issue is assigned but has no test @code yet. This drives the next step — test creation.

If the target project is already known at filing time, `:new --project tom_d4rt` can skip the `:analyze` / `:assign` steps entirely.

#### :assign examples

```bash
# Assign to a project
issuekit :assign 42 --project tom_d4rt

# Assign with module and person
issuekit :assign 42 --project tom_d4rt --module parser --assignee alexis

# Assign a cross-project issue to tom_crypto
issuekit :assign 103 --project tom_crypto --module cipher
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :assign: [Summary](#assign-summary) | [Use Case](#assign-use-case) | [Examples](#assign-examples) — [`:analyze`](#analyze) | [`:close`](#close)

---

### :close

#### :close options

```text
issuekit :close <issue-number>
```

No additional options. The issue @issues must be in `RESOLVED` state.

#### :close summary

Closes a resolved issue @issues via the GitHub API. Adds a resolution summary comment and closes the issue. The linked tests @code remain in the codebase permanently as regression guards.

#### :close use case

`:close` is the final step in the issue lifecycle. After the fix has been verified (`:verify`) and the resolution confirmed (`:resolve`), `:close` archives the issue @issues.

```mermaid
graph LR
    V[":verify 42<br/>All tests @code pass"] --> R[":resolve 42<br/>Reporter confirms"]
    R --> C[":close 42<br/>Archive issue @issues"]
    C --> G["Test @code D4-42-PAR-7<br/>stays as regression guard"]
    G --> SY{":sync"}
    SY -->|"test still passes"| OK["Issue @issues stays closed"]
    SY -->|"test fails"| RE["Issue @issues reopened automatically"]
```

The issue @issues is closed via the GitHub API. A summary comment is added listing:

- All linked test @code IDs and their final status
- The fix description (from `:resolve`)
- Closure timestamp

Closing an issue does NOT delete anything — the test @code remains, the issue @issues remains accessible in GitHub, and `:sync` continues to monitor it for regressions. If a linked test ever fails again, `:sync` will automatically reopen the issue @issues.

#### :close examples

```bash
# Close a resolved issue
issuekit :close 42

# Close after verifying and resolving
issuekit :verify 42    # → VERIFYING
issuekit :resolve 42 --fix "Added empty check"  # → RESOLVED
issuekit :close 42     # → CLOSED
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :close: [Summary](#close-summary) | [Use Case](#close-use-case) | [Examples](#close-examples) — [`:assign`](#assign) | [`:edit`](#edit)

---

### :edit

#### :edit options

```text
issuekit :edit <issue-number> [field options]
```

| Option | Description |
| --- | --- |
| `--title=<text>` | Update issue title |
| `--severity=<level>` | Update severity: `critical`, `high`, `normal`, `low` |
| `--context=<text>` | Update discovery context |
| `--expected=<text>` | Update expected behavior |
| `--symptom=<text>` | Update observable symptoms |
| `--tags=<t1,t2,...>` | Replace tags (comma-separated) |
| `--project=<name>` | Reassign to a different project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id`; moves the test entry @tests (label, title prefix, body) |
| `--module=<name>` | Set the module: the test entry's @tests `module:` label and body line |
| `--assignee=<name>` | Update assignee |

#### :edit summary

Modifies fields on an existing issue @issues via the GitHub API. Any field can be updated independently. Project and module also live on the issue's test entry @tests in tom_tests (where `:analyze` and `:assign` put them), found as the entry whose title starts `[<project id>-<issue>]`: `--project` moves it (its `project:` label, its title prefix `[D4-42]` → `[BA-42]`, its body lines) and changes the issue's `project:` label; `--module` sets the entry's `module:` label and its `- **Module**:` body line. An issue without a test entry (never assigned) is refused with `issue #42 has no test entry in tom_tests (assign it first)` before anything changes.

#### :edit use case

Issues @issues evolve as understanding improves. Initial reports may have the wrong severity, unclear descriptions, or need reassignment to a different project after deeper analysis.

```mermaid
graph TB
    subgraph "Before :edit"
        I1["Issue @issues #42<br/>severity: normal"]
        T1["Test entry @tests D4-42<br/>project: D4"]
    end

    E[":edit 42 --severity high<br/>--module tokenizer"]

    subgraph "After :edit"
        I2["Issue @issues #42<br/>severity: high"]
        T2["Test entry @tests D4-42<br/>project: D4, module: tokenizer"]
    end

    I1 --> E --> I2
    T1 --> E --> T2
```

When reassigning to a different project (`--project`), the test entry @tests is updated with new labels:

```mermaid
graph LR
    A["Test @tests D4-42<br/>Labels: project:D4"] -->|":edit 42 --project tom_basics"| B["Test @tests BA-42<br/>Labels: project:BA"]
```

Note: if tests @code already exist with the old project ID (`D4-42-PAR-7`), they must be manually renamed — `:edit` does not rewrite test source files. It only updates the test entry @tests in tom_tests.

#### :edit examples

```bash
# Update severity
issuekit :edit 42 --severity critical

# Update title after better understanding
issuekit :edit 42 --title "Array parser crashes on empty AND null arrays"

# Reassign to different project
issuekit :edit 42 --project tom_basics --module collections

# Add tags
issuekit :edit 42 --tags "parser,regression,critical"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :edit: [Summary](#edit-summary) | [Use Case](#edit-use-case) | [Examples](#edit-examples) — [`:close`](#close) | [`:export`](#export)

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

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :import: [Summary](#import-summary) | [Use Case](#import-use-case) | [Examples](#import-examples) — [`:export`](#export) | [`:init`](#init)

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

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :init: [Summary](#init-summary) | [Use Case](#init-use-case) | [Examples](#init-examples) — [`:import`](#import) | [`:link`](#link)

---

### :link

#### :link options

```text
issuekit :link <issue-number> --test-id=<id> [options]
```

| Option | Description |
| --- | --- |
| `--test-id=<id>` | The test @code ID to link (required) |
| `--test-file=<path>` | Path to the test file (optional, for non-standard locations) |
| `--note=<text>` | Reason for the explicit link |

#### :link summary

Explicitly links a test @code to an issue @issues as an override for non-standard IDs. Normally, issuekit discovers issue-test links by scanning for the `<PROJECT_ID>-<issue>-` pattern. `:link` handles cases where a test doesn't follow the convention but is still relevant.

#### :link use case

Most test linking happens automatically via the ID convention. But there are edge cases:

- A test was written before the convention was established
- A test covers multiple issues and the ID can only encode one
- A third-party test or integration test doesn't follow the naming scheme

```mermaid
graph TB
    subgraph "Normal (automatic)"
        T1["Test @code D4-42-PAR-7<br/>(convention-based)"]
        SC[":scan 42"] -->|"discovers"| T1
    end

    subgraph "Override (explicit)"
        T2["Test @code legacy_parser_test<br/>(no convention ID)"]
        LK[":link 42 --test-id legacy_parser_test"] -->|"registers"| T2
    end
```

Explicit links are stored as comments on the issue @issues and are also checked by `:verify` and `:sync`.

#### :link examples

```bash
# Link a legacy test
issuekit :link 42 --test-id "legacy_parser_empty_array" \
  --test-file "test/legacy/parser_test.dart" \
  --note "Pre-convention test, still relevant"

# Link a test that covers multiple issues
issuekit :link 103 --test-id "D4-42-PAR-7" \
  --note "This test also exercises the cipher bug path"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :link: [Summary](#link-summary) | [Use Case](#link-use-case) | [Examples](#link-examples) — [`:init`](#init) | [`:list`](#list)

---

### :list

#### :list options

```text
issuekit :list [filters]
```

| Option | Description |
| --- | --- |
| `--state=<state>` | Filter by state label (`new`, `analyzed`, `assigned`, `testing`, `verifying`, `resolved`) |
| `--severity=<level>` | Filter by severity (`critical`, `high`, `normal`, `low`) |
| `--project=<name>` | Filter by assigned project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id` |
| `--tags=<t1,t2>` | Filter by tags/labels |
| `--reporter=<name>` | Filter by reporter (e.g., `copilot`) |
| `--all` | Include closed issues (default: only open) |
| `--sort=<field>` | Sort by: `created`, `severity`, `state`, `project` |
| `--output=<spec>` | Without it: one line per issue. With it: the issues as a table (number, severity, project, state, title, labels) in `plain`, `csv`, `json` or `md`, written to stdout, or with `<format>:<file>` to the file |
| `--repo=<issues\|tests>` | Which tracker to list from (default: `issues`; `tests` lists the test entries @tests) |

#### :list summary

Lists entries from `tom_issues` (@issues) or `tom_tests` (@tests) with filtering and sorting. The primary discovery command for finding issues by state, severity, project, or tags. Used during triage sessions to review new issues and by developers to check their project's workload.

#### :list use case

`:list` is the workhorse for issue discovery. Different stakeholders use it differently:

```mermaid
graph TB
    subgraph "Triage Session"
        T1[":list --state new"]
        T2["Review each new issue @issues"]
        T3[":analyze / :assign"]
        T1 --> T2 --> T3
    end

    subgraph "Developer Starting Work"
        D1[":list --project tom_d4rt --state assigned"]
        D2["Pick issue @issues to work on"]
        D3[":scan --missing-tests"]
        D1 --> D2 --> D3
    end

    subgraph "Test Entry Review"
        E1[":list --repo tests --project tom_d4rt"]
        E2["See all test entries @tests for D4"]
        E1 --> E2
    end
```

Output (plain format): one line per issue with its number, severity, project, state and title:

```text
#42  [HIGH]  D4  TESTING  Array parser crashes on empty arrays
#56  [NORMAL]  BK  RESOLVED  Build fails on Windows with spaces in path
#78  [LOW]  CR  NEW  Cipher documentation typo in example
#103  [HIGH]  CR  ASSIGNED  Cipher fails on empty input
#120  [NORMAL]  D4  ASSIGNED  Timeout in long-running scripts

Done. No errors.
```

#### :list examples

```bash
# All new issues @issues (triage queue)
issuekit :list --state new

# All issues @issues assigned to tom_d4rt
issuekit :list --project tom_d4rt

# Critical issues @issues across all projects
issuekit :list --severity critical

# Issues @issues filed by Copilot
issuekit :list --reporter copilot

# All issues @issues including closed, sorted by creation date
issuekit :list --all --sort created

# Export the list as CSV
issuekit :list --state testing --output=csv:testing_issues.csv

# Combine filters
issuekit :list --project tom_crypto --severity high --state assigned

# List all test entries @tests for a project
issuekit :list --repo tests --project tom_d4rt

# List test entries @tests that are stubs (no test yet)
issuekit :list --repo tests --tags stub
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :list: [Summary](#list-summary) | [Use Case](#list-use-case) | [Examples](#list-examples) — [`:link`](#link) | [`:new`](#new)

---

### :new

#### :new options

```text
issuekit :new "<title>" [options]
```

| Option | Description |
| --- | --- |
| `--severity=<level>` | Severity: `critical`, `high`, `normal` (default), `low` |
| `--context=<text>` | Where/how the problem was discovered |
| `--expected=<text>` | Expected behavior |
| `--symptom=<text>` | Observable symptoms (defaults to title if not set) |
| `--tags=<t1,t2,...>` | Comma-separated tags (mapped to GitHub labels) |
| `--project=<name>` | Pre-assign to a project, a project's `project_id`, its name or its folder name (`tom_d4rt`); stored as the `project_id` (skips NEW → goes directly to ASSIGNED, creates test entry @tests) |
| `--reporter=<name>` | Reporter name (default: configured user, or `copilot` for AI sessions) |

#### :new summary

Creates a new issue @issues in the `tom_issues` GitHub repository via the API. This is the entry point for all issues — the first step in the pipeline. If `--project` is provided, the issue skips the NEW state and goes directly to ASSIGNED with a test entry @tests (stub) created in tom_tests.

#### :new use case

`:new` is used whenever someone (human or Copilot) discovers a problem. The command captures enough context to act on the issue later, even if the filer doesn't have time to investigate now.

```mermaid
graph TB
    subgraph "Filing an Issue"
        D["Discovery<br/>(human or Copilot)"]
        N[":new 'title'<br/>--severity --context --tags"]
        GH["Issue @issues #42<br/>in tom_issues"]
        D --> N --> GH
    end

    subgraph "Without --project"
        S1["State: NEW"]
        S2["Next: :analyze / :assign"]
        GH --> S1 --> S2
    end

    subgraph "With --project"
        S3["State: ASSIGNED"]
        S4["Test entry @tests D4-42<br/>created in tom_tests"]
        S5["Next: create test @code"]
        GH --> S3 --> S4 --> S5
    end
```

**Copilot cross-project filing**: When Copilot discovers a bug in project B while working on project A, it files the issue immediately with `--reporter copilot`. The triage session picks it up later.

```mermaid
sequenceDiagram
    participant C as Copilot<br/>(working on tom_d4rt)
    participant GH as tom_issues<br/>(@issues)

    Note over C: Working on parser refactoring...<br/>discovers bug in tom_crypto
    C->>GH: :new "Cipher fails on empty input"<br/>--severity high --reporter copilot<br/>--context "Seen while testing D4RT encryption bridge"
    Note over GH: Issue @issues #103 created<br/>Labels: new, severity:high, reporter:copilot
    Note over C: Continues parser work (bug recorded, won't get lost)
```

The issue captures:

- **Title**: Brief problem description
- **Severity**: How urgent (affects triage priority)
- **Context**: Where/how discovered (helps reproduction)
- **Expected behavior**: What should happen instead
- **Tags**: Categorization for filtering

#### :new examples

```bash
# Minimal — just a title
issuekit :new "Memory leak in long-running server"

# With severity and tags
issuekit :new "Incorrect UTF-8 decoding" --severity high --tags "encoding,parser"

# Pre-assigned to a project (skips triage)
issuekit :new "Timeout on large files" --project tom_d4rt \
  --context "Seen during stress test with 500MB JSON"

# Copilot filing a cross-project bug
issuekit :new "Cipher fails on empty input" \
  --severity high \
  --reporter copilot \
  --context "Discovered while implementing D4RT bridge encryption" \
  --expected "Empty input should produce empty output" \
  --tags "crypto,cipher,edge-case"

# Full details upfront
issuekit :new "Build output missing on Windows" \
  --severity normal \
  --symptom "buildkit :build produces no output files on Windows with spaces in path" \
  --expected "Output files should be generated regardless of path characters" \
  --context "Reported by CI runner on windows-latest" \
  --tags "build,windows,path" \
  --project tom_build_kit
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :new: [Summary](#new-summary) | [Use Case](#new-use-case) | [Examples](#new-examples) — [`:list`](#list) | [`:promote`](#promote)

---

### :promote

#### :promote options

```text
issuekit :promote <test-id> --issue <issue-number>
```

| Option | Description |
| --- | --- |
| `<test-id>` | Current test @code ID (regular format, e.g., `D4-PAR-15`) (required) |
| `--issue <number>` | Issue @issues number to link to (required) |
| `--dry-run` | Show what would change without modifying files |

#### :promote summary

Promotes a regular test @code to an issue-linked test by inserting the issue number into the ID. The project-specific part stays the same, preserving the test's identity. The source file is modified in-place.

#### :promote use case

Sometimes a test that was written for a feature turns out to be relevant to a reported issue @issues. Instead of creating a duplicate test, the existing one can be promoted:

```mermaid
graph TB
    subgraph "Before :promote"
        T1["D4-PAR-15<br/>Regular test @code — no issue link<br/>test('D4-PAR-15: Parser handles nested...']"]
    end

    P[":promote D4-PAR-15 --issue 42"]

    subgraph "After :promote"
        T2["D4-42-PAR-15<br/>Issue-linked test @code<br/>test('D4-42-PAR-15: Parser handles nested...']"]
    end

    T1 --> P --> T2

    subgraph "What stays the same"
        S1["Project-specific ID: PAR-15"]
        S2["Test logic unchanged"]
        S3["testkit baseline tracks the rename"]
    end
```

The promotion:

1. **Scans** each project for the test ID, in every language issuekit reads (the test's name or its `test-id:` marker comment)
2. **Renames** the ID in the source file: `D4-PAR-15` → `D4-42-PAR-15`, only on the lines that spell it (the name, or the marker and a declaration below it that names it too) and only as a whole ID: `D4-PAR-150` is left alone
3. **Preserves** the project-specific part (`PAR-15`) — this is the stable identity

Output (`-n`; without it the line reads `Promoted D4-PAR-15 → D4-42-PAR-15 in ...`):

```text
$ issuekit :promote D4-PAR-15 --issue 42 -n
>>> tom_build_kit
  -> :promote Test D4-PAR-15 not found in project
>>> tom_d4rt
  -> :promote Would rename D4-PAR-15 → D4-42-PAR-15 in test/parser/array_parser_test.dart:5
>>> tom_crypto_go
  -> :promote Test D4-PAR-15 not found in project

Done. No errors.
```

It touches neither the test entry @tests in tom_tests nor the baselines: a test whose ID is in its name appears under the new ID in the next testkit run; a test with a marker comment keeps its baseline row, which is found by its name.

```go
// before                         // after :promote GO-PAR-15 --issue 42
// test-id: GO-PAR-15             // test-id: GO-42-PAR-15
func TestNested(t *testing.T) {}  func TestNested(t *testing.T) {}
```

Since the uniqueness rule says `D4-PAR-15` and `D4-42-PAR-15` refer to the same conceptual test, they should not both exist. Promotion replaces the old ID.

#### :promote examples

```bash
# Promote a test to link to issue #42
issuekit :promote D4-PAR-15 --issue 42

# Preview the change without modifying
issuekit :promote BK-BLD-3 --issue 56 --dry-run

# Promote a crypto test
issuekit :promote CR-ENC-7 --issue 103
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :promote: [Summary](#promote-summary) | [Use Case](#promote-use-case) | [Examples](#promote-examples) — [`:new`](#new) | [`:reopen`](#reopen)

---

### :reopen

#### :reopen options

```text
issuekit :reopen <issue-number> [options]
```

| Option | Description |
| --- | --- |
| `--note=<text>` | Reason for reopening |

#### :reopen summary

Reopens a closed or resolved issue @issues. Used when a regression is detected manually or when the original fix is found to be incomplete. Adds a comment with the reason and resets the state to NEW.

#### :reopen use case

There are two paths to reopening:

```mermaid
graph TB
    subgraph "Automatic (via :sync)"
        SY[":sync detects regression<br/>Test @code D4-42-PAR-7: OK → X"]
        SY --> AR["Automatically reopens issue @issues #42<br/>Comment: 'Regression detected'"]
    end

    subgraph "Manual (via :reopen)"
        HU["Developer/reporter discovers<br/>fix was incomplete"]
        HU --> MR[":reopen 42<br/>--note 'Fix only handles arrays, not objects'"]
    end

    AR --> NEW["Issue @issues #42<br/>State: NEW<br/>(cycle restarts)"]
    MR --> NEW
```

`:sync` handles automatic reopening for regressions detected by test failures. `:reopen` handles the manual case — when someone realizes the fix was incomplete or a new aspect of the same problem surfaces.

After reopening, the issue @issues restarts the lifecycle at NEW. The existing tests @code remain and new ones can be added.

#### :reopen examples

```bash
# Manual reopen with explanation
issuekit :reopen 42 --note "Fix only addressed empty arrays, not null elements"

# Reopen after user report
issuekit :reopen 103 --note "Reporter still sees the issue in production"

# Simple reopen
issuekit :reopen 56
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :reopen: [Summary](#reopen-summary) | [Use Case](#reopen-use-case) | [Examples](#reopen-examples) — [`:promote`](#promote) | [`:resolve`](#resolve)

---

### :resolve

#### :resolve options

```text
issuekit :resolve <issue-number> [options]
```

| Option | Description |
| --- | --- |
| `--fix=<text>` | Short description of the fix applied |
| `--note=<text>` | Additional notes |

#### :resolve summary

Confirms that the fix addresses the original issue @issues. Requires the issue to be in `VERIFYING` state (all tests @code pass). This is the human confirmation step — the reporter or reviewer confirms the original symptom is gone.

#### :resolve use case

`:verify` checks that tests pass (machine verification). `:resolve` is the **human confirmation** that the original problem is actually solved.

```mermaid
graph TB
    subgraph "Machine Verification"
        V[":verify 42"]
        V --> CHK{"All tests @code pass?"}
        CHK -->|"Yes"| VER["State: VERIFYING<br/>'The tests pass'"]
        CHK -->|"No"| FAIL["Stay in TESTING<br/>Report failing tests"]
    end

    subgraph "Human Verification"
        R[":resolve 42"]
        Q{"Does the original<br/>problem still occur?"}
        Q -->|"No — it's fixed"| RES["State: RESOLVED<br/>'The problem is gone'"]
        Q -->|"Yes — test too narrow"| BACK["Back to TESTING<br/>Need better test"]
    end

    VER --> Q
```

**Why two steps?** A reproduction test might be too narrow. The test passes, but the original problem still occurs under different conditions. `:resolve` is the checkpoint where a human confirms the fix actually works from the reporter's perspective.

The developer also updates the test expectation at this point — removing `(FAIL)` from the test description since the test now represents expected behavior:

```dart
// Before resolve:
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00] (FAIL)', ...);

// After resolve:
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00]', ...);
```

#### :resolve examples

```bash
# Resolve with fix description
issuekit :resolve 42 --fix "Added empty check in ArrayParser._parseArrayElements()"

# Resolve with additional notes
issuekit :resolve 103 --fix "Guard clause for empty input" \
  --note "Also added documentation for edge cases"

# Simple resolve
issuekit :resolve 56
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :resolve: [Summary](#resolve-summary) | [Use Case](#resolve-use-case) | [Examples](#resolve-examples) — [`:reopen`](#reopen) | [`:run-tests`](#run-tests)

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
issuekit :scan [<issue-number>] [options]
```

| Option | Description |
| --- | --- |
| `<issue-number>` | Scan for a specific issue's tests @code (optional) |
| `--state=<state>` | Only the tests of issues in this state: the issues in that state are listed once from tom_issues (so it needs the GitHub token) |
| `--missing-tests` | Show issues that have only stub test entries @tests (no test @code yet) |
| `--output=<spec>` | The tests of every project as one table (project, testId, issue, file, line) after the traversal, in `plain`, `csv`, `json` or `md`, to stdout or with `<format>:<file>` to the file |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :scan summary

Scans the workspace for tests @code linked to issues @issues via the ID convention, and prints per project each linked test's ID, file and line. This is the core discovery mechanism — it finds all `<PROJECT_ID>-<issue-number>-<project-specific>` IDs in the test sources of every language testkit runs (Dart, Flutter, Go, Rust, Python, Java, Kotlin, Scala, JavaScript, TypeScript, C, C++): at the start of a test's free-text name (`test('D4-42-PAR-7: ...')`), or in a marker comment above a test whose name is an identifier (`// test-id: D4-42-PAR-7` above `func TestParse`, `# test-id: ...` in Python). Which forms each language takes: [Test IDs in Every Language](issue_tracking.md#test-ids-in-every-language). With `--missing-tests` it lists the stubs in the code (`D4-120`: an issue's test not written yet). With `--state <state>` it keeps the tests of the issues in that state, listed once from tom_issues (the one case `:scan` needs the GitHub token). With `--output` it writes every project's tests as one table after the traversal.

#### :scan use case

`:scan` is the bridge between the GitHub Issue world and the codebase world. It answers questions that no other tool can:

```mermaid
graph TB
    subgraph "Questions :scan Answers"
        Q1["What tests @code exist for issue #42?"]
        Q2["Which projects have tests for #42?"]
        Q3["Which issues @issues have no tests yet?"]
        Q4["What's the test coverage for all issues?"]
    end

    SC[":scan"]

    subgraph "How It Works"
        S1["Traverse each project's test sources"]
        S2["Match PROJECT_ID-ISSUE- in test names and test-id: markers"]
        S3["Note file and line"]
        S4["Report results"]
    end

    Q1 & Q2 & Q3 & Q4 --> SC --> S1 --> S2 --> S3 --> S4
```

**Scanning for a specific issue:**

```text
$ issuekit :scan 42
>>> tom_build_kit
  -> :scan Found 1 test(s):
BK-42-BLD-12     test/build/edge_cases_test.dart:4
>>> tom_d4rt
  -> :scan Found 2 test(s):
D4-42-PAR-8      test/parser/array_null_test.dart:4
D4-42-PAR-7      test/parser/array_parser_test.dart:6
>>> tom_crypto_go
  -> :scan No tests for issue #42

Done. No errors.
```

Per project, each test ID with its file and line, relative to the project. `:scan` reads no baseline: whether the tests pass is what `:show` and `:verify` report.

**Detecting missing tests:**

```mermaid
graph LR
    STUB["Stub D4-120 in the code<br/>(no project-specific part yet)"]
    FULL["Test @code D4-42-PAR-7<br/>(full test ID)"]

    SC[":scan --missing-tests"]
    SC -->|"detects"| STUB
    SC -->|"does NOT flag"| FULL
```

A stub is a test written with only the project ID and the issue number, `D4-120` (`test('D4-120: Timeout in long-running scripts', ..., skip: 'stub')`, or `// test-id: D4-120` above a declaration): the issue's place in the code before its reproduction test exists. `--missing-tests` lists the stubs:

```text
$ issuekit :scan --missing-tests
>>> tom_build_kit
  -> :scan No issue-linked tests found
>>> tom_d4rt
  -> :scan Found 1 test(s):
D4-120           test/runtime/timeout_test.dart:4
>>> tom_crypto_go
  -> :scan No issue-linked tests found

Done. No errors.
```

This is the signal that drives test creation — Copilot or a developer sees which issues need reproduction tests.

#### :scan examples

```bash
# Scan for all tests @code linked to issue #42
issuekit :scan 42

# Scan all issue-linked tests across the workspace
issuekit :scan

# Only scan tom_d4rt
issuekit :scan --project tom_d4rt

# Find issues with only stub test entries (no test @code)
issuekit :scan --missing-tests

# Find missing tests in one project
issuekit :scan --missing-tests --project tom_crypto

# Only scan issues in TESTING state
issuekit :scan --state testing

# Export scan results as CSV
issuekit :scan --output=csv:scan_results.csv
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :scan: [Summary](#scan-summary) | [Use Case](#scan-use-case) | [Examples](#scan-examples) — [`:run-tests`](#run-tests) | [`:search`](#search)

---

### :search

#### :search options

```text
issuekit :search "<query>" [options]
```

| Option | Description |
| --- | --- |
| `<query>` | Search text (required) |
| `--output=<spec>` | The matches as a table (number, title, state, labels, url) in `plain`, `csv`, `json` or `md`, to stdout or with `<format>:<file>` to the file |
| `--repo=<issues\|tests>` | Which tracker to search (default: `issues`) |

#### :search summary

Full-text search across all entries in `tom_issues` (@issues) or `tom_tests` (@tests). Uses the GitHub Issues search API to find entries by content, including titles, descriptions, and comments.

#### :search use case

When you need to find issues @issues by keyword — a specific error message, a component name, or a symptom — `:search` queries the GitHub search API. It searches across titles, descriptions, and all comments.

```mermaid
graph LR
    Q[":search 'RangeError'"]
    Q --> API["GitHub Search API"]
    API --> R1["Issue @issues #42: Array parser crashes..."]
    API --> R2["Issue @issues #89: Map indexer RangeError..."]
```

Unlike `:list` (which filters by structured fields), `:search` is a free-text search — useful when you don't know the exact state, project, or tags but remember a keyword.

#### :search examples

```bash
# Search issues @issues by error message
issuekit :search "RangeError"

# Search issues @issues by component
issuekit :search "ArrayParser"

# Search issues @issues by symptom
issuekit :search "empty input"

# Search test entries @tests
issuekit :search "parser" --repo tests
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :search: [Summary](#search-summary) | [Use Case](#search-use-case) | [Examples](#search-examples) — [`:scan`](#scan) | [`:show`](#show)

---

### :show

#### :show options

```text
issuekit :show <issue-number>
```

No additional options. Shows all available information for the issue @issues.

#### :show summary

Shows a single issue @issues with its linked tests @code: per project, each test linked to the issue with its latest testkit baseline status (`NOT RUN` when the baseline has no row of it) and its file and line; then the issue itself from tom_issues — title, state, labels, assignee, dates and description. This is the single-issue deep dive.

#### :show use case

`:show` combines two sources: the workspace (the linked tests @code and their status in each project's baseline) and the issue @issues in tom_issues. It's the command to run before starting work on an issue.

```mermaid
graph TB
    SH[":show 42"]

    subgraph "From the workspace (@code)"
        W1["Linked tests: D4-42-PAR-7, D4-42-PAR-8"]
        W2["Test files and line numbers"]
        W3["Status from the latest baseline"]
    end

    subgraph "From tom_issues (@issues)"
        G1["Title, description, labels"]
        G2["State, assignee, dates"]
    end

    SH --> W1 & W2 & W3
    SH --> G1 & G2
```

Output:

```text
$ issuekit :show 42
>>> tom_build_kit
  -> :show Issue #42 tests in project:
BK-42-BLD-12     OK/OK    test/build/edge_cases_test.dart:4
>>> tom_d4rt
  -> :show Issue #42 tests in project:
D4-42-PAR-8      X/OK     test/parser/array_null_test.dart:4
D4-42-PAR-7      OK/OK    test/parser/array_parser_test.dart:6
>>> tom_crypto_go
  -> :show No tests for issue #42 in this project
Issue #42: Array parser crashes on empty arrays
State: open
Labels: testing, severity:high, project:D4
Assignee: unassigned
Created: 2026-07-27 12:00:01.000Z
Updated: 2026-07-27 12:00:01.000Z

Parsing [] throws a RangeError instead of returning an empty list.

Done. No errors.
```

The status is testkit's cell, result before expectation: `OK/OK` passes, `X/OK` fails where it should pass, `OK/X` passes where it was expected to fail (a reproduction test marked `(FAIL)` whose bug is fixed).

#### :show examples

```bash
# Show full details for issue #42
issuekit :show 42

# Show a newly filed issue (no tests yet)
issuekit :show 103
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :show: [Summary](#show-summary) | [Use Case](#show-use-case) | [Examples](#show-examples) — [`:search`](#search) | [`:snapshot`](#snapshot)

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

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :snapshot: [Summary](#snapshot-summary) | [Use Case](#snapshot-use-case) | [Examples](#snapshot-examples) — [`:show`](#show) | [`:summary`](#summary)

---

### :summary

#### :summary options

```text
issuekit :summary [options]
```

| Option | Description |
| --- | --- |
| `--output=<spec>` | `plain` (the dashboard, the default), `json` (the counts), `csv` / `md` (rows of group, name, count); `<format>:<file>` writes the file |

#### :summary summary

Displays a dashboard overview of all issues @issues — counts by state, severity, and project. Highlights issues needing attention: assigned issues without a test @code yet, and issues awaiting verification.

#### :summary use case

`:summary` gives a bird's-eye view of the issue landscape. It's the first command to run at the start of a session or triage meeting.

```mermaid
graph TB
    SUM[":summary"]

    subgraph "Output Sections"
        S1["By State<br/>NEW: 3 | ASSIGNED: 5 | TESTING: 8<br/>VERIFYING: 2 | RESOLVED: 1"]
        S2["By Severity<br/>CRITICAL: 1 | HIGH: 4 | NORMAL: 10 | LOW: 4"]
        S3["By Project<br/>D4: 7 | BK: 3 | CR: 5 | BA: 2"]
        S4["Attention<br/>Missing tests: 3 | Awaiting verify: 2"]
    end

    SUM --> S1 & S2 & S3 & S4
```

Output (plain format), here after `:verify 42` moved #42 to VERIFYING:

```text
Issue Tracking Summary
======================

Total: 5 issues

By State:
  VERIFYING      1
  RESOLVED       1
  NEW            1
  ASSIGNED       2

By Severity:
  HIGH           2
  NORMAL         2
  LOW            1

By Project:
  D4             2
  BK             1
  CR             2

Attention:
  Missing tests:       2
  Awaiting verify:     1

Done. No errors.
```

The counts cover every issue, open and closed. *Missing tests* counts the issues in ASSIGNED (an issue moves to TESTING when its test is found); *Awaiting verify* counts the issues in VERIFYING; a line whose count is 0 is left out.

#### :summary examples

```bash
# Full dashboard
issuekit :summary

# Export as Markdown
issuekit :summary --output=md:summary.md
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :summary: [Summary](#summary-summary) | [Use Case](#summary-use-case) | [Examples](#summary-examples) — [`:snapshot`](#snapshot) | [`:sync`](#sync)

---

### :sync

#### :sync options

```text
issuekit :sync [options]
```

| Option | Description |
| --- | --- |
| `--auto` | Apply the suggested changes: reopen the regressions, set the new states |
| `--dry-run`, `-n` | With `--auto`: apply nothing |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :sync summary

Synchronizes issue @issues states with test @code results across the workspace. Per project it reads the issue-linked tests and their latest testkit baseline status; then it reads each linked issue's state and prints the Sync Report: the issues whose state the tests call for changing. With `--auto` it applies the changes. This is the automation backbone — run after each test run.

| Issue state | Tests | Suggested |
| --- | --- | --- |
| RESOLVED or CLOSED | a linked test fails | → NEW: a regression, the issue is reopened with a comment naming the failing tests |
| NEW, ANALYZED or ASSIGNED | a full linked test exists | → TESTING |
| TESTING | every linked test passes (none failing, none missing from the baselines) | → VERIFYING |

Any other issue is left as it is: an issue in TESTING whose reproduction test still fails is what TESTING means. Stubs (`D4-120`) count as no test. An issue that cannot be read is named under *Not checked*.

#### :sync use case

`:sync` is the command that closes the feedback loop. It cross-references every issue @issues in `tom_issues` with the actual test @code results in the codebase:

```mermaid
graph TB
    SY[":sync"]

    subgraph "For NEW, ANALYZED, ASSIGNED Issues @issues"
        A1["Scan for full tests @code"]
        A2{"Full test found?"}
        A3["Suggest → TESTING"]
        A4["No change"]
        A1 --> A2
        A2 -->|"Yes"| A3
        A2 -->|"No (still stub)"| A4
    end

    subgraph "For TESTING Issues @issues"
        T1["Check test results"]
        T2{"All tests pass?"}
        T3["Suggest → VERIFYING"]
        T4["Report failing tests"]
        T1 --> T2
        T2 -->|"Yes"| T3
        T2 -->|"No"| T4
    end

    subgraph "For RESOLVED/CLOSED Issues @issues"
        R1["Check for regressions"]
        R2{"Any test fails?"}
        R3["REOPEN issue @issues<br/>Add regression comment"]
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
    CHK -->|"FAIL"| REOPEN["Issue @issues reopened<br/>Comment: 'Regression in D4-42-PAR-7'"]
    REOPEN --> FIX
```

Without `--auto`, `:sync` reports suggested changes but doesn't apply them. With `--auto`, it applies transitions and reopens automatically — what a test workflow runs after the tests.

Output: #42 is in TESTING with one reproduction test still failing (no change), #56 is RESOLVED and its test now fails, #103 is ASSIGNED and its test exists:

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

Issue  Current   Suggested  Reason
-----  --------  ---------  -----------------------------
#56    RESOLVED  → NEW      Regression: BK-56-BLD-3 fails
#103   ASSIGNED  → TESTING  Full test CR-103-ENC-4 found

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

# Sync only tom_d4rt issues
issuekit :sync --project tom_d4rt

# In a test workflow, after the tests
issuekit :sync --auto
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :sync: [Summary](#sync-summary) | [Use Case](#sync-use-case) | [Examples](#sync-examples) — [`:summary`](#summary) | [`:testing`](#testing)

---

### :testing

#### :testing options

```text
issuekit :testing <issue-number>
```

No additional options. The issue @issues must be in `ASSIGNED` state.

#### :testing summary

Marks that a reproduction test @code has been created for an issue @issues. Per project it looks for the issue's tests: a project with at least one **full** test ID moves the issue @issues to TESTING (its state label becomes `testing`; severity, project and other labels stay), a project with only a stub (`D4-42`) fails with a message saying so. Under `-n` nothing is changed. The test entries @tests in tom_tests are not touched.

#### :testing use case

After an issue @issues is assigned (`:assign`), someone creates a reproduction test @code. `:testing` is the confirmation step — it verifies the test actually exists before transitioning the issue:

```mermaid
graph TB
    subgraph "Before :testing"
        I1["Issue @issues #42<br/>State: ASSIGNED"]
        C1["Developer created:<br/>test @code<br/>test('D4-42-PAR-7: ...') in source"]
    end

    TE[":testing 42"]

    subgraph ":testing checks"
        C2["Scan workspace for D4-42-*"]
        C3{"Full test @code found?<br/>(not just stub D4-42)"}
        C4["D4-42-PAR-7 ✓"]
        C5["Error: no full test found"]
    end

    subgraph "After :testing"
        I2["Issue @issues #42<br/>State: TESTING<br/>Label: testing"]
    end

    I1 --> TE --> C2 --> C3
    C3 -->|"Yes"| C4 --> I2
    C3 -->|"No"| C5
```

The distinction between a **stub test entry @tests** and a **full test @code**:

| ID | Type | Has project-specific part? | `:testing` accepts? |
| --- | --- | --- | --- |
| `D4-42` | Stub (in the code, or a test entry @tests) | No | No |
| `D4-42-PAR-7` | Full test @code | Yes (`PAR-7`) | Yes |

`:testing` refuses to proceed if only a stub exists. This ensures that the issue has an actual reproduction test, not just an assignment marker.

#### :testing examples

```bash
# Mark that a test exists for issue #42
issuekit :testing 42

# After creating the test in source:
# test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10] (FAIL)', () { ... });
issuekit :testing 42
```

Output:

```text
$ issuekit :testing 42
>>> tom_build_kit
  -> :testing Found 1 full test(s) for #42: BK-42-BLD-12
>>> tom_d4rt
  -> :testing Found 2 full test(s) for #42: D4-42-PAR-8, D4-42-PAR-7
>>> tom_crypto_go
  -> :testing No tests for issue #42

Done. No errors.
```

With only a stub in a project:

```text
$ issuekit :testing 120
>>> tom_build_kit
  -> :testing No tests for issue #120
>>> tom_d4rt
  -> :testing ERROR: Only stub(s) found for #120: D4-120 — create a full test with project-specific ID
>>> tom_crypto_go
  -> :testing No tests for issue #120

=== Errors ===
  tom_d4rt :testing — Only stub(s) found for #120: D4-120 — create a full test with project-specific ID
1 error(s) in 1 project(s).
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :testing: [Summary](#testing-summary) | [Use Case](#testing-use-case) | [Examples](#testing-examples) — [`:sync`](#sync) | [`:validate`](#validate)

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

Checks test @code ID uniqueness across the workspace. Ensures no duplicate project-specific IDs within a project, no conflicts between regular and promoted IDs, and that all issue numbers in test IDs reference existing issues @issues in tom_issues.

#### :validate use case

The uniqueness rule says that `<project-specific-ids>` must be unique within a project. `:validate` enforces this:

```mermaid
graph TB
    VA[":validate"]

    subgraph "Check 1: Duplicate project-specific IDs"
        C1["Test @code D4-PAR-15 in parser_test.dart<br/>Test @code D4-PAR-15 in other_test.dart"]
        C1R["ERROR: Duplicate PAR-15 in D4"]
    end

    subgraph "Check 2: Regular + promoted conflict"
        C2["D4-PAR-15 exists<br/>D4-42-PAR-15 also exists"]
        C2R["ERROR: PAR-15 exists both as<br/>regular and promoted"]
    end

    subgraph "Check 3: Invalid issue references"
        C3["D4-999-PAR-7<br/>but issue @issues #999 doesn't exist"]
        C3R["WARNING: Issue #999 not found<br/>in tom_issues"]
    end

    VA --> C1 --> C1R
    VA --> C2 --> C2R
    VA --> C3 --> C3R
```

Output: in tom_d4rt, `D4-PAR-15` stands in two files and was also promoted to `D4-42-PAR-15`, and `D4-999-PAR-9` names an issue that does not exist:

```text
$ issuekit :validate
>>> tom_build_kit
  -> :validate 2 tests validated — no issues
>>> tom_d4rt
  -> :validate ERROR: 2 error(s):
Duplicate D4-PAR-15: test/parser/array_parser_test.dart:5 AND test/parser/other_test.dart:4 AND test/parser/other_test.dart:5
Conflict: regular D4-PAR-15 AND promoted D4-42-PAR-15
1 warning(s):
Issue #999 not found in tom_issues
>>> tom_crypto_go
  -> :validate 2 tests validated — no issues

=== Errors ===
  tom_d4rt :validate — 2 error(s):
Duplicate D4-PAR-15: test/parser/array_parser_test.dart:5 AND test/parser/other_test.dart:4 AND test/parser/other_test.dart:5
Conflict: regular D4-PAR-15 AND promoted D4-42-PAR-15
1 warning(s):
Issue #999 not found in tom_issues
1 error(s) in 1 project(s).
```

The checks run per project; the paths are relative to the project. An error fails the project (exit 1); warnings alone do not.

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
issuekit :verify <issue-number> [options]
```

| Option | Description |
| --- | --- |
| `-R, --root[=<path>]` | Workspace root |
| `-s, --scan=<path>` | Scan directory |
| `-r, --recursive` | Recurse |
| `-p, --project=<pattern>` | Filter projects |
| `-i, --include=<pattern>` | Include pattern |
| `-o, --exclude=<pattern>` | Exclude pattern |

#### :verify summary

Checks whether all reproduction tests @code for an issue @issues now pass. Scans each project for the linked tests and reads the project's latest testkit baseline; a project whose tests do not all pass fails and names them (a test missing from the baseline is `NOT RUN`). After the last project, if no project failed and at least one had tests, it moves the issue to VERIFYING (its state label becomes `verifying`); under `-n` it says it would. This is the machine verification step.

The baseline is `testlog/baseline_*.csv`, where testkit writes it, else `doc/baseline_*.csv` (older testkit versions); the latest by name is read, its last result column taken. A test's rows are found the way its runner reports it:

- **By ID:** the row whose ID column holds the test ID — a test whose ID starts its name (Dart, Flutter, JavaScript, TypeScript, Scala, Kotlin backtick names, Catch2 and doctest, ...).
- **By name:** a test with a `test-id:` marker comment has no ID in its row; its rows are those whose name is the declaration below the marker as its runner reports it: `TestParse` and its subtests `TestParse/...` (Go), `module::tests::parse` (Rust), `test_parse[...]` per parameter (pytest), `parseEmpty()` (JUnit), `Parses` in the group `Calc` (Google Test's `TEST(Calc, Parses)`), the function name (Unity, Check, CppUnit).

A test with several rows (subtests, parameters) passes only when all of them pass.

#### :verify use case

After the developer fixes the bug and testkit shows the test passing (`OK/X`), `:verify` confirms this across all linked tests — potentially in multiple projects:

```mermaid
graph TB
    subgraph "Developer fixes bug"
        FIX["Fix applied in tom_d4rt"]
        TK["testkit :test<br/>D4-42-PAR-7: OK/X<br/>D4-42-PAR-8: OK/X"]
    end

    VE[":verify 42"]

    subgraph ":verify process"
        S1["1. Scan workspace for D4-42-*, BK-42-*, ..."]
        S2["2. Find tests @code: D4-42-PAR-7, D4-42-PAR-8, BK-42-BLD-12"]
        S3["3. Read testkit baselines for each project"]
        S4{"4. All pass?"}
        S5["→ VERIFYING<br/>Update issue @issues label"]
        S6["Report failures:<br/>BK-42-BLD-12: still FAIL"]
    end

    FIX --> TK --> VE --> S1 --> S2 --> S3 --> S4
    S4 -->|"All pass"| S5
    S4 -->|"Some fail"| S6
```

`:verify` checks ALL linked tests @code, not just ones in the developer's project. An issue in `tom_d4rt` might also have tests in `tom_build_kit` — all must pass for verification.

```mermaid
graph LR
    subgraph "Issue @issues #42 tests @code"
        T1["D4-42-PAR-7  ✓ OK"]
        T2["D4-42-PAR-8  ✓ OK"]
        T3["BK-42-BLD-12  ✗ FAIL"]
    end

    VE{":verify 42"}
    VE --> R["NOT VERIFIED<br/>BK-42-BLD-12 still fails<br/>in tom_build_kit"]
```

Only when ALL linked tests pass does the issue @issues move to VERIFYING:

```text
$ issuekit :verify 42
>>> tom_build_kit
  -> :verify ALL PASS — BK-42-BLD-12: OK
>>> tom_d4rt
  -> :verify ALL PASS — D4-42-PAR-8: OK, D4-42-PAR-7: OK
>>> tom_crypto_go
  -> :verify No tests for issue #42
Issue #42 → VERIFYING: all 3 linked test(s) pass in 2 project(s)

Done. No errors.
```

While a test still fails, the issue stays where it is, although the tests of another project pass:

```text
$ issuekit :verify 42
>>> tom_build_kit
  -> :verify ALL PASS — BK-42-BLD-12: OK
>>> tom_d4rt
  -> :verify ERROR: SOME FAIL — D4-42-PAR-8: X/OK, D4-42-PAR-7: OK
>>> tom_crypto_go
  -> :verify No tests for issue #42

=== Errors ===
  tom_d4rt :verify — SOME FAIL — D4-42-PAR-8: X/OK, D4-42-PAR-7: OK
1 error(s) in 1 project(s).
```

If testkit hasn't been run recently, `:verify` reports `NOT RUN` for those tests; a project without any baseline fails with `No testkit baseline found — run testkit :test first`.

#### :verify examples

```bash
# Verify issue #42
issuekit :verify 42

# Verify issue #103
issuekit :verify 103

# Verify scanning only specific projects
issuekit :verify 42 -i "tom_d4rt" -i "tom_build_kit"
```

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands) | :verify: [Summary](#verify-summary) | [Use Case](#verify-use-case) | [Examples](#verify-examples) — [`:validate`](#validate) | [`:aggregate`](#aggregate)

---

## Related Documentation

- [Issue Tracking — Concept and Workflow](issue_tracking.md) — Architecture, design principles, full conceptual documentation
- [Test Tracking — Concept and Workflow](../../tom_test_kit/doc/test_tracking.md) — Testkit workflow and commands
- [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) — Standard navigation options
- [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md) — Configuration and project discovery

[TOC](#table-of-contents) | [Intro](#introduction) | [Commands](#commands)
