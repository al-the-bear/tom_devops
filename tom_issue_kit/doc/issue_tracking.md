# Issue Tracking — Concept and Workflow

This document defines the issue tracking process supported by Tom Issue Kit's `issuekit` CLI. It describes the architecture of three interconnected GitHub repositories, the lifecycle of an issue from discovery through verified resolution, the ID conventions that link issues to reproduction tests via codebase scanning, automated Copilot-driven issue filing, and the commands that orchestrate the workflow.

---

## Table of Contents

1. [Overview](#overview)
2. [Issues Kept in the Quests](#issues-kept-in-the-quests)
3. [Terminology](#terminology)
4. [The Problem](#the-problem)
5. [Architecture](#architecture)
6. [Design Principles](#design-principles)
7. [ID Scheme](#id-scheme)
8. [Issue Lifecycle](#issue-lifecycle)
9. [The Issue-to-Resolution Pipeline](#the-issue-to-resolution-pipeline)
10. [Convention-Based Test Linking](#convention-based-test-linking)
11. [Copilot-Driven Issue Reporting](#copilot-driven-issue-reporting)
12. [Consolidated Test Tracking](#consolidated-test-tracking)
13. [Regression Detection and Automated Reopening](#regression-detection-and-automated-reopening)
14. [Command Reference](#command-reference)
15. [Integration with Testkit and Buildkit](#integration-with-testkit-and-buildkit)
16. [Test Runs — Local and GitHub Actions](#test-runs--local-and-github-actions)
17. [Backup and Versioning](#backup-and-versioning)
18. [Initial Setup from Existing Codebase](#initial-setup-from-existing-codebase)
19. [Configuration](#configuration)
20. [Project Traversal](#project-traversal)

---

## Overview

`issuekit` bridges the gap between **discovering a problem** and **confirming it is fixed**. It keeps every accepted issue as an **issue item** in the quest that owns it, moves it through the issue flow, links it to tests by convention-based test ids, and synchronizes states with the test results.

Issues and tests live in these places:

| Place | Purpose |
| --- | --- |
| **The quests' issue files** (`_ai/quests/<quest>/issues[.<product>].<quest>.todo.yaml`) | Every accepted issue (@issues) as an issue item, with its test entries (@tests): which projects and modules it concerns ([Issues Kept in the Quests](#issues-kept-in-the-quests)) |
| **`tom_issues`** (public) | Reports from outside |
| **`tom_tests`** (private) | Consolidated baselines, regression reports, snapshots |
| **Project repos** (public or private) | The actual code and tests (@code) |

Tom Issue Kit fills the space that neither `testkit` nor `buildkit` covers:

| Tool | Scope |
| --- | --- |
| **testkit** | Runs tests (@code), tracks test results over time, detects regressions |
| **buildkit** | Builds, analyzes, and manages projects |
| **issuekit** | Records discovered problems as issue items in the quests (@issues), tracks the projects they concern as test entries (@tests), moves them through the issue flow, and synchronizes states with test results (@code) |

`testkit` tells you _what_ failed. `issuekit` tells you _why_ it matters, _where_ it belongs, _what_ to do about it, and — critically — **whether the fix actually resolved the original problem**.

---

## Issues Kept in the Quests

An accepted issue is an **issue item** in the quest that owns it: an item of the todo model's item format (`tom_todo_model`) whose stored item type is `issue`. It is not a todo — the quest's todo views and queue walks pass it by; the work an issue leads to is its candidate todo. The design is `_ai/quests/build_tom/issues_in_quests.md`.

### Where issues live

| File | Holds |
| --- | --- |
| `_ai/quests/<quest>/issues.<quest>.todo.yaml` | The quest's own issues (no `product`) |
| `_ai/quests/<quest>/issues.<product>.<quest>.todo.yaml` | The issues of one product of the quest (`product: <product>` on each) |
| `issues-archived.<quest>.todo.yaml`, `issues-archived.<product>.<quest>.todo.yaml` | Archived issues, stamped `archived: <date>`; an issue is never deleted |

Issue files hold only issue items, and issue items live only in issue files. They are written through `tom_todo_model`'s file store, which reads the file again before it splices an item in, and written whole by renaming a temporary file over the file. Creating and renaming an issue hold the quest's lock `_ai/quests/<quest>/.issues.lock` while they read the ids and write.

### The issue item

```yaml
todos:
  - id: TC-alfkqd
    item_types:
      - issue
    title: Array parser crashes on empty arrays
    description: The parser throws a RangeError on `[]`.
    status: in-progress
    product: parser
    created: "2026-12-06"
    updated: "2026-12-07"
    author: alexis
    processes:
      - process: issue
        status: assigned
        history:
          - {status: new, at: "2026-12-06T11:42:29+01:00", by: user}
          - {status: assigned, at: "2026-12-07T09:10:02+01:00", by: agent}
    issue:
      severity: high
      reporter: {name: alexis}
      context: Discovered while running the tom_d4rt tests
      tests:
        - {project: D4SRC, module: parser}
```

The keys under `issue:` are `severity` (`critical`, `high`, `normal` by default, `low`), `reporter` (`login` for a report from outside, `name` for an issue filed in the workspace), `report` (`repo`, `number`, `url` of the GitHub report it was accepted from), `labels`, `context`, `expected`, `root_cause`, `resolution`, `duplicate_of`, `candidate` (`<quest>/<todo id>`), `change_items` (`<product>@<version>#<item id>`), `tests` (one entry per project: `project`, `module`, `ids`, `scanned`, `spec_sections`), `mirror` and `migrated_from`.

### The issue id

An issue id is `<quest key>-<date code>`, with a clash letter appended when needed: `TC-alfkqd`, `TC-alfkqda`. The quest key is the `key:` of the quest's record `_ai/quests/<quest>/quest.yaml`. The date code is six characters from the creation time in UTC; every position's alphabet is in Unicode code-point order, so the ids of one quest sort by time:

| Position | Alphabet | Values |
| --- | --- | --- |
| 1 year | `a` … `z` | 2026 … 2051 |
| 2 month | `a` … `l` | January … December |
| 3 day | `a` … `z`, `ß`, `ä`, `ñ`, `ö`, `ü` | 1 … 26, 27 … 31 |
| 4 hour | `a` … `x` | 0 … 23 |
| 5 minute, 6 second | `A` … `Z`, `a` … `z`, `Ä`, `Ö`, `Ü`, `ä`, `ö`, `ü`, `Œ`, `œ` | 0 … 59 |

`TC-alfkqd` was created on 2026-12-06 at 10:42:29 UTC. issuekit appends `a`, `b`, … when the id is taken in the quest — **ignoring case**, because GitHub labels are unique without regard to case. Two machines creating an issue of one quest in the same second can still allocate the same id; `:validate` reports it and `:rename-issue` renames the later one.

A quest key and a buildkit `project_id` are one namespace: `buildkit :projects --check-ids` and `issuekit :validate` report a project id that is also a quest key. When a quest with issues (or tests carrying its key) is retired, the descriptor `_ai/quest_repos/<quest>.quest.yaml` keeps its `key` with `retired: <date>`, so the key stays reserved and its ids still resolve.

**Resolving an id:** the key names the quest; the item is looked up in that quest's issue files, live first, then archived. An id of an archived issue resolves; an id of a retired quest resolves to that quest; an id whose key no quest has does not resolve.

### The issue flow

An issue's lifecycle is the state-only process `issue` — the flow facet [`_ai/processes/issue/issue.flow.yaml`](../../../../_ai/processes/issue/issue.flow.yaml), which issuekit bundles for a workspace that has none. Its state lives in the item's `processes` entry `{process: issue, status, history}`; the history keeps up to 1000 moves, each with its time and who made it.

| From | To | By |
| --- | --- | --- |
| `new` | `analyzed`, `assigned`, `duplicate`, `wontfix` | agent, user |
| `analyzed` | `assigned`, `duplicate`, `wontfix` | agent, user |
| `assigned` | `testing` | tool, agent, user |
| `assigned`, `testing` | `blocked` | agent, user |
| `blocked` | `assigned`, `testing` | agent, user |
| `testing` | `verifying` | tool, agent, user |
| `verifying` | `testing` | tool, agent, user |
| `verifying` | `resolved` | user |
| `resolved` | `closed` | user, tool |
| `resolved` | `new` | tool (a regression) |
| `closed` | `new` | tool, user — a reopen |
| `duplicate`, `wontfix` | `new` | user — a reopen |

`closed`, `duplicate` and `wontfix` are the end statuses. While the flow is not at an end the item's core `status` is `in-progress`; `closed` makes it `completed`, `duplicate` and `wontfix` `cancelled`. A reopen leaves an end status — the only transitions that may — and moves an archived issue back to its live file. Every command that moves the flow checks the move and the actor (`--by user|agent|tool`, default `user`) against the facet and refuses anything else with the reason; `--note` adds a line `[<time>] issue: <from> → <to> (<by>): <note>` to the item's notes. An issue is changed through issuekit, not through the extension's generic flow tool.

### Reports from outside: the intake and the mirror

GitHub stays the place where people outside report problems. Each quest takes in the reports of its **incoming repositories**:

- by default the GitHub repositories (the `origin` of the root's `repos.yaml` entries) that hold the projects of the quest's products (`products[].projects` in its `quest.yaml`);
- plus and minus what the record says:

  ```yaml
  # _ai/quests/<quest>/quest.yaml
  issue_intake:
    add: [al-the-bear/tom_issues]
    exclude: [al-the-bear/tom_basics]
  ```

- a repository is an incoming repository of one quest at most: `:validate` reports a repository two quests take in (`intake-claimed-twice`) and, with a GitHub token, lists the repositories of `repos.yaml` that no quest takes in but that hold open reports.

| Command | What it does |
| --- | --- |
| `:incoming [--quest <q>]` | Lists the open reports of the incoming repositories that are neither accepted nor rejected |
| `:accept <owner>/<repo>#<n>` | Creates the issue item in the owning quest (`--quest`, else the quest that takes the repository in) and product (`--product`, needed when the repository holds projects of several products; else the one whose projects it holds): flow at `new`, `issue.report` (`repo`, `number`, `url`), `reporter.login`, the report quoted with its link as the text. Then the report is labelled `tom-issue:<id>`, gets the line `Tom issue: <id> (quest <quest>)` at the end of its body and the comment _Accepted as `<id>`_. A report already labelled `tom-issue:<id>` answers that id and changes nothing |
| `:reject <owner>/<repo>#<n> --reason <text>` | Comments the reason, labels the report `tom-rejected` and closes it; no item is created |
| `:mirror [--quest <q>]` | Brings every report of the quests' issue items (archived ones included) level with its item; a run changes nothing that is already in step |

**The mirror.** Every flow move of an issue item with a `report` — by any command — sets the report's label `tom-status:<status>`, replacing the previous `tom-status:` label, and records `issue.mirror` (`status`, `at`). `closed`, `duplicate` and `wontfix` close the report with a closing comment (the resolution, the original's id, or the note); a reopen reopens it with a comment. A report whose item is archived stays closed. Labels the mirror did not write (`needs-info`, the extension's `awaiting-confirmation`) stay as they are. `:rename-issue` moves the report's `tom-issue:` label and body line to the new id.

The mirror needs a GitHub token. Without one the commands on issue items still run; a move of an item with a report says that its report is not mirrored, and `:mirror` brings it level later. `:incoming`, `:accept`, `:reject` and `:mirror` need the token. A repository the token cannot read is skipped and named.

**Internal issues.** An issue found inside the workspace is created in the quest directly (`:new`); it has `reporter.name` and no report, and never reaches GitHub.

### Commands on issue items

`:new`, `:edit`, `:analyze`, `:assign`, `:testing`, `:verify`, `:resolve`, `:close`, `:reopen`, `:block`, `:duplicate`, `:wontfix`, `:status`, `:archive`, `:move-issue`, `:rename-issue`, `:link`, `:list`, `:show`, `:search` and `:summary` work on the issue items and need no GitHub token (with one, they mirror every move); `:incoming`, `:accept`, `:reject` and `:mirror` work on the reports and need it; `:validate` checks the issue files and the incoming repositories after its traversal. Each is described in the [command reference](issuekit_command_reference.md).

---

## Terminology

This document uses precise terminology to distinguish three different concepts that all relate to "issues" and "tests." Every occurrence is annotated with **@issues**, **@tests**, or **@code** to avoid ambiguity.

| Term | Annotation | Definition |
| --- | --- | --- |
| **Issue** | @issues | An issue item in the quest that owns it ([Issues Kept in the Quests](#issues-kept-in-the-quests)). Represents a discovered problem — filed by a reporter or an agent. |
| **Test entry** | @tests | An entry of the issue item's `issue.tests`: one project (and module) the issue concerns. May or may not yet have a corresponding test in code. |
| **Test** (code) | @code | An actual test in a project's source code, in any language testkit runs (see [Test IDs in Every Language](#test-ids-in-every-language)), that exercises the behavior described by an issue (@issues). |

### The Three Layers

```mermaid
graph TB
    subgraph "@issues and @tests — the quest's issue file"
        I["Issue item TC-alfkqd<br/>Problem description, severity, context<br/>Flow: new → ... → closed<br/>Test entries: D4SRC (parser), BK"]
    end

    subgraph "@code — project repos"
        C["test/parser/array_parser_test.dart<br/>test('D4-42-PAR-7: Array parser crashes...', () { ... })"]
    end

    I ---|"ID convention<br/>(test ID in test description)"| C
```

### Source of Truth Rules

| Information | Source of Truth | NOT stored in |
| --- | --- | --- |
| Problem description, severity, symptoms | @issues (the issue item) | @code |
| Project assignment, module | @tests (the issue item's `issue.tests`) | @code |
| Test implementation | @code (the projects' test sources) | @issues, @tests |
| Test results (pass/fail) | @code via testkit baselines | @issues, @tests (derived) |
| Issue-to-test links | ID convention (scanned; the last scan's ids recorded in `issue.tests[].ids`) | — |

**Key rule**: Adding a second test (@code) for an issue (@issues) is done by simply creating a test with a corresponding ID (e.g., `D4-42-PAR-8`). issuekit discovers it automatically by scanning. There are no link records to maintain — the codebase IS the link.

---

## The Problem

In a multi-project workspace, problems surface in many ways:

- A test fails during development and the cause isn't immediately clear
- A consumer of a component reports unexpected behavior
- A developer notices incorrect output while working on something else
- Copilot discovers a bug while working on an unrelated task in another project
- A code review reveals a latent bug
- An edge case is discovered that no test covers

In all these cases, the person (or AI) who discovers the problem may not have time to fix it right now, may not know which project owns the bug, or may not be the right person to fix it. Without a lightweight way to record the issue, it gets lost — mentioned in a chat message, a mental note, or a TODO comment buried in code.

**The core requirement:** Record the issue immediately with enough context to act on it later, then track it through a defined pipeline until resolution is **verified** — not just "fixed" but confirmed that the original problem no longer occurs.

**The structural challenge:** Projects move between repositories, repositories get split or merged, but issue tracking must remain stable. The tracking system cannot be coupled to repository structure.

---

## Architecture

### Where Each Part Lives

```mermaid
graph TB
    subgraph "The workspace's _ai"
        Q["_ai/quests/&lt;quest&gt;/issues[.&lt;product&gt;].&lt;quest&gt;.todo.yaml<br/>Issue items (@issues) with their test entries (@tests)"]
        F["_ai/processes/issue/issue.flow.yaml<br/>The issue flow"]
    end

    subgraph "GitHub"
        TI["Incoming repositories<br/>Reports from outside, mirrored"]
        TT["tom_tests<br/>Consolidated baselines, reports, snapshots"]
    end

    subgraph "Project Repositories (public or private)"
        P1["tom_module_d4rt<br/>Code + tests (@code)"]
        P2["tom_module_basics<br/>Code + tests (@code)"]
    end

    IK["issuekit CLI"]
    IK <-->|"read / write issue items"| Q
    IK -->|"checks every move against"| F
    IK -->|"scan for tests @code"| P1
    IK -->|"scan for tests @code"| P2
    IK -->|"aggregate baselines + snapshots"| TT
    Reporter -->|"files a report"| TI
    IK <-->|":accept, :reject, the mirror"| TI
```

### The Quests' Issue Files (@issues, @tests)

Every accepted issue is an issue item in the quest that owns it, with its test entries — the projects and modules it concerns — in its `issue.tests` ([Issues Kept in the Quests](#issues-kept-in-the-quests)). This is the single source of truth for an issue and its project assignment. An issue's id names its quest, never a package or a repository.

### Incoming Repositories — Reports from Outside

- **Anyone can file a report** in a quest's incoming repository (`tom_issues`, or a product's code repository). Reporters see their report's status — the `tom-status:<status>` label the mirror keeps — and the comments.
- **A quest takes it in or rejects it** (`:accept`, `:reject`); an accepted report carries `tom-issue:<id>`.
- **File attachments** (screenshots, logs, repro scripts) are attached directly to the report.
- **Issue labels** map to lifecycle states (`new`, `analyzed`, `assigned`, `testing`, `verifying`, `resolved`) and severity (`severity:critical`, `severity:high`, etc.); `issuekit :init` sets them up.

### `tom_tests` — Consolidated View

`tom_tests` is a **file repository** for what issuekit collects across the projects:

- **Baselines:** Aggregated baseline CSVs from all projects (`:aggregate`).
- **Snapshots:** JSON exports for backup and versioning (`:snapshot`).
- **Reports:** Regression reports, issue-to-test mapping.

**No test code.** Tests (@code) live in their respective project repositories.

```text
tom_tests/
├── baselines/
│   ├── consolidated_0211_0800.csv
│   └── ...
├── snapshots/
│   ├── issues/
│   └── tests/
├── reports/
│   ├── regression_report.md
│   └── issue_status.md
└── README.md
```

### Project Repositories (@code)

- **Contain:** The actual code and the tests (@code) linked to issues via IDs.
- **Tests (@code) use the `<PROJECT_ID>-<issue-number>-<project-specific-ids>` naming convention** in test descriptions to link back to issues (@issues).
- **Projects are identified by Project ID**, not by repository. When a project moves between repos, its tests (@code) and Project ID move with it.

### Why This Separation Matters

Neither the issue nor its test entries store a repository path. An issue's id is its quest's key and a date code, its test entries name projects by Project ID, and its tests are found by scanning. When `tom_d4rt` moves from `tom_module_d4rt` to its own repository, nothing about the issue changes.

---

## Design Principles

### 1. The Quest as the Home of an Issue

Issues (@issues) and their test entries (@tests) are issue items in the quest that owns them, in the workspace's `_ai` files. This gives us:

- Ids that never depend on a GitHub number, a package, a project or a repository, so tests keep their links when packages move
- One home for an issue, its todos, its candidate and its tests, versioned with the quest
- An archive that keeps every issue readable and its id resolvable
- GitHub still where people outside report problems (`tom_issues`), and where the consolidated baselines and reports live (`tom_tests`)

### 2. Codebase as Source of Truth for Test Linking

The primary linking mechanism between issues (@issues) and tests (@code) is the **test description in source code**, not a database. By embedding the issue number in the test ID using a naming convention, we can **scan the codebase** to discover all tests (@code) related to any issue — across all projects and repositories.

This eliminates synchronization problems: there is no link record that can get out of date. The test code IS the link.

### 3. Convention Over Configuration

Issue-to-test linking works through ID conventions, not explicit registration. When a developer writes a test (@code) with the correct ID format, issuekit can discover it automatically. Adding a second test for an issue is simply creating another test with a matching ID — no metadata updates needed.

### 4. One Source of Truth — No Duplication

Each piece of information has exactly one authoritative location:

| Information | Source of Truth |
| --- | --- |
| Problem description, severity, symptoms | @issues (the issue item) |
| Project assignment, module | @tests (the issue item's `issue.tests`) |
| Test implementation | @code (the projects' test sources) |
| Test results (pass/fail) | @code via testkit baselines |

Project and module are stored **only** in the issue item's test entries (@tests). When a project assignment changes, it changes in one place only.

### 5. Verified Resolution

An issue (@issues) is not resolved just because someone says "I fixed it." Resolution requires **proof**: the test (@code) must pass. And the issue is not closed until the original reporter or a reviewer confirms that the fix addresses the **original symptom**, not just the test case.

### 6. Repository-Independent Tracking

Issues (@issues) are tracked by Project ID, not by repository path. Projects can move between repositories, repositories can be split or merged, and the tracking remains intact. An issue's id names its quest, its test entries name Project IDs, and the `tom_tests` consolidated view references only Project IDs and test IDs — never a repository path.

### 7. Every Issue Has a Test

Every issue (@issues) in a project MUST have an associated test (@code), even if it starts as a symbolic stub. An issue assigned to a project IS always also a test entry (@tests). This ensures that every issue is machine-scannable and that verification can be automated.

---

## ID Scheme

The ID scheme creates a globally unique, scannable connection between issues, projects, and tests. It extends the existing test ID convention to optionally include a `tom_issues` issue number.

### Project ID

Each project in the workspace has a short unique prefix, defined as `project_id` in the project's `buildkit.yaml`. Project IDs should be **as short as possible** while remaining unique and easy to remember:

| Project | Project ID |
| --- | --- |
| `tom_d4rt` | `D4SRC` |
| `tom_d4rt_generator` | `D4GEN` |
| `tom_d4rt_dcli` | `D4SDCLI` |
| `tom_build_kit` | `BK` |
| `tom_test_kit` | `TK` |
| `tom_issue_kit` | `IK` |
| `tom_crypto` | `CRYPTO` |
| `tom_basics` | `BASICS` |

The examples in this document use short, made-up IDs for readability: `D4` for a parser project named `tom_d4rt`, `BK` for `tom_build_kit`, `CR` for a crypto project. The real ID of every project is the `project_id` of its `buildkit.yaml` (`buildkit :projects --all` lists them). A command's `--project` takes a project's `project_id`, its name or its folder name and stores the `project_id`: `--project tom_d4rt` writes `project:D4` and the test entry `[D4-42]`.

A Project ID is 2 to 8 upper-case letters and digits, starting with a letter (`D4`, `TODOM`, `BLDBAS`): the shared rule of `tom_build_base` (`projectIdError`), which `buildkit :projects --check-ids` checks as well. IDs must be unique across the workspace. Each project declares its ID:

```yaml
# buildkit.yaml
project_id: D4
```

### Issue ID

An issue's id is its quest's key and a date code, `TC-alfkqd` ([The issue id](#the-issue-id)). In issuekit commands the issue is referenced by its id:

```bash
issuekit :show TC-alfkqd
issuekit :verify TC-alfkqd
```

### Test IDs

Test IDs follow a unified convention with two forms: **issue-linked** and **regular**.

#### Regular Test IDs (no issue)

Tests created during normal development — for new features, examples, refactoring — use the existing convention:

```text
<PROJECT_ID>-<project-specific-ids>
```

The `<project-specific-ids>` part is project-defined and free-form, typically using category codes and numbers. It must be **unique within the project**.

**Examples:**

```text
D4-PAR-15          → tom_d4rt, parser test 15
D4-INT-GLOB-43     → tom_d4rt, integration / globals test 43
BK-BLD-3           → tom_build_kit, build test 3
CR-ENC-7           → tom_crypto, encryption test 7
```

```dart
test('D4-PAR-15: Parser handles nested objects [2026-01-15 10:00]', () { ... });
test('BK-BLD-3: Build with missing pubspec fails gracefully [2026-01-20 09:00]', () { ... });
```

#### Issue-Linked Test IDs

Tests linked to a `tom_issues` issue embed the issue number between the Project ID and the project-specific part:

```text
<PROJECT_ID>-<issue-number>-<project-specific-ids>
```

| Component | Description |
| --- | --- |
| `<PROJECT_ID>` | Project prefix (e.g., `D4`, `BK`) |
| `<issue-number>` | The GitHub issue number from `tom_issues` |
| `<project-specific-ids>` | Project-defined test identifier — must be unique within the project |

**Examples:**

```text
D4-42-PAR-7        → tom_d4rt, issue #42, parser test 7
D4-42-PAR-8        → tom_d4rt, issue #42, parser test 8
BK-42-BLD-3        → tom_build_kit, issue #42, build test 3
D4-156-INT-GLOB-43 → tom_d4rt, issue #156, integration / globals test 43
```

```dart
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00] (FAIL)', () {
  final result = parseArray('[]');
  expect(result, isEmpty);
});
```

#### Test ID Promotion

A regular test can be **promoted** to an issue-linked test by inserting the issue number. Since the project-specific part is unique within the project, the test retains its identity:

```text
D4-PAR-15              → regular test (no issue)
D4-42-PAR-15           → promoted: now linked to issue #42
```

This is useful when a test that was written for a feature turns out to be relevant to a reported issue. The project-specific ID (`PAR-15`) remains the same — only the issue number is inserted.

#### Issue Stub IDs

When an issue is first assigned to a project during triage, an initial stub is created with just the Project ID and issue number:

```text
D4-42                  → stub: issue #42 assigned to tom_d4rt, no test yet
```

This stub has no project-specific part. issuekit detects this as a "test missing" state — the issue is assigned but no reproduction test has been created yet. During test creation, the ID is promoted:

```text
D4-42                  → stub (detected as "needs test")
D4-42-PAR-7            → test created (stub promoted to full test ID)
```

#### Uniqueness Rules

- The `<project-specific-ids>` part must be **unique within the project**, regardless of whether an issue number is present.
- `D4-PAR-15` and `D4-42-PAR-15` refer to the same conceptual test (PAR-15 in D4) — one is just issue-linked. They should not both exist simultaneously; promotion replaces the old ID.
- issuekit provides a `:validate` command to check test ID uniqueness across the workspace.

### Test IDs in Every Language

issuekit links tests in every language testkit runs: **Dart, Flutter, Go, Rust, Python, Java, Kotlin, Scala, JavaScript, TypeScript, C and C++**. A test carries its ID in one of two places:

- **At the start of the test's name**, where the framework takes free text: `<ID>: <description>`. testkit reads the ID from that name and writes it into the baseline's ID column.
- **In a marker comment on the line above the test's declaration**, where the test's name is an identifier: `// test-id: D4-42-PAR-7` (`# test-id: ...` in Python). Annotations, attributes, decorators and comments may stand between the marker and the declaration. testkit lists such a test under the name its runner reports; issuekit takes that name from the declaration below the marker.

| Language | Files scanned | ID in the name | Marker above |
| --- | --- | --- | --- |
| Dart, Flutter | `*_test.dart` | `test('D4-42-PAR-7: ...')`, `group(...)`, `testWidgets(...)` | — |
| Go | `*_test.go` | — (`t.Run` names lose their spaces) | `func TestParse(t *testing.T)` |
| Rust | `*.rs` | — | `#[test] fn parses_empty()` |
| Python | `*.py` | — | `def test_parse(...)` (pytest, unittest) |
| Java | `*.java` | `@DisplayName("D4-42-PAR-7: ...")` | `@Test void parsesEmpty()` |
| Kotlin | `*.kt` | ``fun `D4-42-PAR-7: ...`()``, `@DisplayName`, Kotest `test("...")`, `"...": { }` | `@Test fun parsesEmpty()` |
| Scala | `*.scala` | `test("D4-42-PAR-7: ...")`, `"D4-42-PAR-7: ..." in { }`, `it`, `describe` | `def parsesEmpty()` |
| JavaScript, TypeScript | `*.js`, `*.mjs`, `*.cjs`, `*.jsx`, `*.ts`, `*.tsx`, `*.mts`, `*.cts` | `test(...)`, `it(...)`, `describe(...)`, `suite`, `context`, `specify`, also `it.skip(...)`, `test.each([...])(...)` | — |
| C | `*.c` | — | `void test_parse(void)` (Unity, CUnit), `START_TEST(parse)` (Check) |
| C++ | `*.cc`, `*.cpp`, `*.cxx`, `*.c++` | `TEST_CASE("D4-42-PAR-7: ...")`, `SCENARIO`, `SECTION`, `SUBCASE` (Catch2, doctest) | `TEST(Calc, Parses)` (Google Test: `Calc.Parses`), `BOOST_AUTO_TEST_CASE(parses)`, `void testParse()` (CppUnit) |

```go
// test-id: D4-42-PAR-7
func TestParseEmptyArray(t *testing.T) { ... }
```

```python
# test-id: D4-42-PAR-7
@pytest.mark.parametrize("text", ["[]", "[ ]"])
def test_parse_empty_array(text): ...
```

The scan walks the whole project folder; it does not enter hidden folders, folders with `@` in their name, dependencies and build output (`node_modules`, `build`, `target`, `dist`, `out`, `coverage`, `vendor`, `venv`, `__pycache__`, `testlog`) or a nested project (a folder with its own `pubspec.yaml`, `package.json`, `go.mod`, `Cargo.toml`, `pyproject.toml`, `setup.py`, `pom.xml`, `build.gradle`, `build.gradle.kts`, `build.sbt` or `buildkit.yaml`), which is scanned as a project of its own.

### Why This Matters

Given issue `#42`, we can find **every reproduction test in the entire workspace** by scanning the test sources for the pattern `<PROJECT_ID>-42-` in test names and marker comments:

```text
tom_d4rt/test/parser/array_parser_test.dart       → D4-42-PAR-7
tom_d4rt/test/parser/array_null_test.dart          → D4-42-PAR-8
tom_build_kit/test/build/edge_cases_test.dart      → BK-42-BLD-3
```

No database. No link records. The codebase is the source of truth.

---

## Issue Lifecycle

An issue moves through the issue flow `_ai/processes/issue/issue.flow.yaml` ([The issue flow](#the-issue-flow) lists its transitions and who makes each); its status is kept in the issue item's `processes` entry:

```mermaid
stateDiagram-v2
    [*] --> NEW: Issue reported
    NEW --> ANALYZED: Root cause identified
    NEW --> ASSIGNED: Project already known
    NEW --> DUPLICATE: Same as existing issue
    NEW --> WONTFIX: Out of scope

    ANALYZED --> ASSIGNED: Project identified

    ASSIGNED --> TESTING: Reproduction test created
    ASSIGNED --> BLOCKED: Waiting on external factor

    TESTING --> VERIFYING: All linked tests pass
    TESTING --> BLOCKED: Waiting on external factor

    VERIFYING --> RESOLVED: Reporter confirms fix
    VERIFYING --> TESTING: Verification fails (test too narrow)

    RESOLVED --> CLOSED: Archived
    RESOLVED --> NEW: Regression detected (reopen)

    CLOSED --> NEW: Regression detected (reopen)
    DUPLICATE --> NEW: Reopened
    WONTFIX --> NEW: Reopened

    ANALYZED --> DUPLICATE: Same as existing issue
    ANALYZED --> WONTFIX: Out of scope

    BLOCKED --> ASSIGNED: Blocker removed
    BLOCKED --> TESTING: Blocker removed
```

### States

| State | Meaning | Entry Condition | Exit Criteria |
| --- | --- | --- | --- |
| **NEW** | Issue discovered and recorded as an issue item in its quest | Issue filed (by a reporter, a user or an agent) | Symptom and context provided |
| **ANALYZED** | Root cause identified or narrowed down | Root cause determined | Affected project identified |
| **ASSIGNED** | Ownership clear — a test entry for each project it concerns | Project identified | Developer can act on it |
| **TESTING** | Full reproduction test exists in the target project | Test created with `(FAIL)` expectation | Developer works on fix |
| **VERIFYING** | Fix applied — reproduction test now passes | All linked tests pass | Original reporter confirms fix addresses the symptom |
| **RESOLVED** | Original issue confirmed fixed | Reporter confirms the original symptom is gone | Awaiting archival |
| **CLOSED** | Done; `:archive` moves it to the archive file | Issue closed after resolution | A regression reopens it |

**Key distinction between VERIFYING and RESOLVED:**

- **VERIFYING** = "The test passes" — the code fix works. But does it actually solve the original problem as the reporter experienced it? The reproduction test may be too narrow, or the fix may only address part of the issue.
- **RESOLVED** = "The original problem is gone" — confirmed by the reporter, reviewer, or by passing a broader acceptance test.

### Additional States

| State | Meaning |
| --- | --- |
| **BLOCKED** | Cannot proceed — waiting on external factor (dependency, information, decision) |
| **DUPLICATE** | Same root cause as another issue — linked to original (`issue.duplicate_of`); an end status |
| **WONTFIX** | Intentional behavior or out of scope — documented and ended |

CLOSED, DUPLICATE and WONTFIX end the flow: the issue item's core status becomes `completed` (CLOSED) or `cancelled`. Until then it is `in-progress`.

---

## The Issue-to-Resolution Pipeline

This is the complete workflow from problem discovery to confirmed resolution.

```mermaid
graph TB
    A["1. Issue (@issues) recorded<br/>as an issue item in its quest (D4R-alixqd)"] --> B["2. Triage<br/>(analyze + assign to project)"]
    B --> B2["2b. Test entry (@tests) added<br/>to the issue item: project D4, module parser"]
    B2 --> C["3. issuekit detects missing test<br/>(stub has no project-specific ID)"]
    C --> C2["3b. Developer creates test (@code)<br/>D4-42-PAR-7 (FAIL)"]
    C2 --> D["4. Developer fixes bug"]
    D --> E["5. testkit detects test passes<br/>(OK/X in baseline)"]
    E --> F["6. issuekit :verify D4R-alixqd<br/>the linked tests pass → verifying"]
    F --> G["7. Reporter confirms fix<br/>(human verification)"]
    G --> H["8. issuekit :resolve + :close<br/>the issue item → closed"]
    H --> I["9. Test D4-42-PAR-7 remains<br/>as permanent regression guard"]
    I --> J{"Regression?"}
    J -->|"test fails later"| K["issuekit :sync detects<br/>the regression: reopen"]
    K --> C2
    J -->|"test keeps passing"| L["Issue @issues stays closed"]
```

### Step 1: Record the Issue (→ NEW)

Someone discovers a problem and records it in the quest that owns it:

```bash
issuekit :new "JSON parser crashes on empty arrays" \
  --quest tom_d4rt \
  --severity high \
  --context "Discovered while running tom_d4rt tests, test D4-PAR-12 fails with RangeError" \
  --expected "Empty arrays should parse to an empty list" \
  --tags "parser,json,crash"
```

issuekit creates the issue item (@issues) `D4R-alixqd` in `_ai/quests/tom_d4rt/issues.tom_d4rt.todo.yaml` (with `--product`, in that product's file), its flow at `new`.

### Step 2: Triage — Analyze and Assign (→ ANALYZED → ASSIGNED)

Triage determines the root cause and which project owns it:

```bash
issuekit :analyze D4R-alixqd \
  --root-cause "Array parser does not handle length-0 case in _parseArrayElements()" \
  --project tom_d4rt \
  --module parser
```

`:analyze` records the root cause and moves the issue to `analyzed`; with `--project` it adds the project's **test entry (@tests)** to the issue item and moves on to `assigned`:

```yaml
    issue:
      root_cause: Array parser does not handle length-0 case in _parseArrayElements()
      tests:
        - {project: D4, module: parser}
```

`:assign D4R-alixqd --project <p>` adds a further project's test entry. The project and module are stored **only** in the test entries.

### Step 3: Detect Missing Test and Create Reproduction Test (→ TESTING)

issuekit can detect issues (@issues) whose test (@code) is not written yet: a stub in the code, a test ID without a project-specific part (`D4-120`, as a test name or a `test-id:` marker), marks the place. `:scan --missing-tests` lists the stubs:

```bash
issuekit :scan --missing-tests
```

Output:

```text
>>> tom_build_kit
  -> :scan No issue-linked tests found
>>> tom_d4rt
  -> :scan Found 1 test(s):
D4-120           test/runtime/timeout_test.dart:4
>>> tom_crypto_go
  -> :scan No issue-linked tests found

Done. No errors.
```

`:summary` counts the issues in ASSIGNED as _Missing tests_.

The developer (or Copilot) creates a test (@code) in the target project, promoting the stub to a full test ID:

```dart
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00] (FAIL)', () {
  final result = parseArray('[]');
  expect(result, isEmpty);
});
```

Once the reproduction test exists, the issue (@issues) moves to `testing`:

```bash
issuekit :testing D4R-alixqd --note "D4-42-PAR-7 reproduces it"
```

**Multiple tests per issue:** One issue (@issues) can spawn multiple tests (@code), potentially across projects:

```dart
// In tom_d4rt — tests the parser directly (@code)
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00] (FAIL)', ...);

// In tom_d4rt — tests a related edge case (@code)
test('D4-42-PAR-8: Array parser crashes on null elements [2026-02-10 14:00] (FAIL)', ...);

// In tom_build_kit — tests that build handles the parser error gracefully (@code)
test('BK-42-BLD-12: Build recovers from parser crash on empty arrays [2026-02-10 15:00] (FAIL)', ...);
```

All three are discoverable by scanning for `-42-` in test IDs prefixed by a known Project ID.

### Step 4: Fix the Bug

The developer fixes the bug in the target project:

```bash
testkit :test -c "fixed empty array parsing"
```

If the test (@code) now passes, testkit shows it as `OK/X` (passed unexpectedly — progress!).

### Step 5: Verify the Fix (→ VERIFYING)

When the linked tests pass in the testkit baselines (`issuekit :sync` reports it per issue), the issue moves to `verifying`:

```bash
issuekit :verify D4R-alixqd
```

### Step 6: Confirm Resolution (→ RESOLVED)

Once the reporter or reviewer confirms the fix:

```bash
issuekit :resolve D4R-alixqd --fix "Added empty check in ArrayParser._parseArrayElements()"
```

Only the user moves an issue to `resolved` (the flow refuses `--by agent`).

The developer updates the test (@code) expectation from `(FAIL)` to `(PASS)` or removes it:

```dart
test('D4-42-PAR-7: Array parser crashes on empty arrays [2026-02-10 14:00]', ...);
```

Now testkit tracks it as `OK/OK` — a healthy test. Any future regression will show as `X/OK`.

### Step 7: Close the Issue (→ CLOSED)

```bash
issuekit :close D4R-alixqd
issuekit :archive --quest tom_d4rt
```

The issue item is `closed` (its core status `completed`); `:archive` moves it to `issues-archived.tom_d4rt.todo.yaml`, where its id still resolves. The test (@code) **remains in the codebase permanently** as a regression guard.

---

## Convention-Based Test Linking

This is the key mechanism that connects issues (@issues) to tests (@code) without maintaining a database of links.

### How It Works

1. **Assign an issue (@issues)** to a project → issuekit adds a test entry (@tests) with the project and module to the issue item
2. **Create the test (@code)** with an issue-linked ID: `D4-42-PAR-7`
3. **issuekit discovers it** by scanning the test sources of every project testkit runs (see [Test IDs in Every Language](#test-ids-in-every-language)) for `<PROJECT_ID>-<issue-number>-` in test names and marker comments
4. **testkit tracks it** as a normal test — the ID format is transparent to testkit
5. **issuekit reads testkit baselines** to check if linked tests pass or fail
6. **issuekit reports the fixes and regressions** (`:sync`)

### Scanning

The `:scan` command discovers all tests (@code) for an issue (@issues):

```bash
issuekit :scan 42
```

Output:

```text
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

`:show 42` lists the same tests with their baseline status, and the issue itself.

Other scanning modes:

```bash
issuekit :scan                         # All issue-linked tests
issuekit :scan --project tom_d4rt      # Only in tom_d4rt
issuekit :scan --state testing         # Only for issues in TESTING state
issuekit :scan --missing-tests         # The stubs: issues whose test is not written yet
```

### Test Promotion

Existing tests (@code) can be promoted to issue-linked tests when a connection is discovered:

```bash
issuekit :promote D4-PAR-15 --issue 42
```

This renames the test ID from `D4-PAR-15` to `D4-42-PAR-15` in the source file, in any language: on the line that spells it (the test's name, or its marker comment and a declaration below it that names it too), where it stands as a whole ID — `D4-PAR-15` is not touched inside `D4-PAR-150`. The project-specific part (`PAR-15`) stays the same, preserving the test's identity in testkit baselines.

### Why Not a Database?

A database approach (stored link records) has synchronization problems:

| Problem | Database approach | Convention approach |
| --- | --- | --- |
| Test renamed/moved | Database out of date | Scan finds it wherever it is |
| Test deleted | Stale reference | Scan finds nothing — clear signal |
| New test added | Must run re-registration | Scan discovers it automatically |
| Test in wrong project | Reference to wrong location | ID prefix makes project clear |
| Multiple tests per issue | Must register each one | All discovered automatically |
| Project moves to new repo | Links break | Project ID goes with the project |

---

## Copilot-Driven Issue Reporting

### The Problem: Cross-Project Bug Discovery

Copilot often works on one project and discovers a bug in another. It cannot fix the bug immediately — it's working on something else. The bug must be recorded so it doesn't get lost.

### The Flow

```mermaid
sequenceDiagram
    participant C1 as Agent Session 1<br/>(working on tom_d4rt)
    participant Q as Quest tom_crypto<br/>(issue items)
    participant C2 as Agent Session 2<br/>(triage session)
    participant C3 as Agent Session 3<br/>(working on tom_crypto)

    Note over C1: Discovers bug in tom_crypto<br/>while working on tom_d4rt
    C1->>Q: issuekit :new "Cipher fails on empty input"<br/>--quest tom_crypto --by agent

    Note over C2: Triage session reviews new issues
    C2->>Q: issuekit :list --quest tom_crypto --state new
    C2->>Q: issuekit :analyze TCR-alixqd<br/>--project tom_crypto --module cipher --by agent
    Note over Q: Test entry (@tests) CR, module cipher<br/>the issue is assigned

    Note over C3: Working on tom_crypto,<br/>checks for assigned issues
    C3->>Q: issuekit :list --quest tom_crypto --state assigned
    C3->>C3: Creates the reproduction test (@code)
    C3->>Q: issuekit :testing TCR-alixqd --by agent
    Note over C3: Fixes bug, test passes
    C3->>Q: issuekit :verify TCR-alixqd --by agent
```

### How an Agent Files an Issue

When an agent discovers a bug in another project, it records it in the quest that owns that project:

```bash
issuekit :new "Cipher fails on empty input" \
  --quest tom_crypto \
  --severity high \
  --context "Discovered while implementing D4RT bridge encryption. CipherEngine.encrypt('') throws ArgumentError instead of returning empty ciphertext." \
  --expected "Empty input should produce empty output" \
  --tags "crypto,cipher,edge-case" \
  --reporter copilot \
  --by agent
```

This creates the issue item `TCR-alixqd` in `_ai/quests/tom_crypto/issues.tom_crypto.todo.yaml`, its flow at `new`, `reporter.name: copilot`.

### Triage Session

A separate agent session (or the developer) reviews new issues (@issues):

1. **List unprocessed issues:** `issuekit :list --quest tom_crypto --state new`
2. **Analyze each one:** Determine root cause, identify the target project
3. **Assign:** `issuekit :analyze TCR-alixqd --project tom_crypto --module cipher --by agent` (or `:assign`)
4. The issue item gets the test entry (@tests) `{project: CR, module: cipher}` and moves to `assigned`.

### Detection by the Project's Agent

When an agent starts working on a project, it checks for work:

```bash
issuekit :list --quest tom_crypto --state assigned
issuekit :scan --missing-tests --project tom_crypto
```

Its agent can then:

1. Read the issue (@issues) details (`issuekit :show TCR-alixqd`: symptom, context, expected behavior)
2. Investigate the bug
3. Create a reproduction test (@code)
4. Fix the bug
5. Move it on: `issuekit :testing TCR-alixqd --by agent`, then `:verify`

An agent may move an issue to every status but `resolved`: confirming the fix is the user's.

### Issues Without Tests

When an issue (@issues) is first filed, it has no test (@code). At `assigned`, its test entries (@tests) name the projects but no test exists yet; `:summary` counts such issues as _Missing tests_.

---

## Consolidated Test Tracking

### How `tom_tests` Works

`tom_tests` is a private **file repository** for the baselines, reports and snapshots issuekit collects across the projects; `issuekit: tests_clone:` in `buildkit_master.yaml` names its local clone:

```text
tom_tests/
├── baselines/
│   ├── consolidated_0211_0800.csv    # Full workspace baseline from Feb 11, 08:00
│   ├── consolidated_0212_0800.csv    # Full workspace baseline from Feb 12, 08:00
│   └── ...
├── snapshots/
│   ├── issues/
│   └── tests/
├── reports/
│   ├── regression_report.md          # Current regression status
│   └── issue_status.md               # Current issue-to-test mapping
└── README.md
```

### Test Entries (@tests) in the Issue Item

An issue's test entries are part of its issue item: `issue.tests`, one entry per project it concerns. When an issue (@issues) is assigned to a project, its test entry is added:

```text
$ issuekit :assign D4R-alixqd --project D4 --module runtime
Assigned D4R-alixqd to D4 (assigned; test entries: D4)

Done. No errors.
```

```yaml
    issue:
      tests:
        - project: D4
          module: runtime
```

Each entry holds `project` and `module`, the test ids found in the project at the last scan (`ids`, `scanned`) and the specification sections its tests were derived from (`spec_sections`).

### Consolidated Baselines

A consolidated baseline merges testkit baselines from all projects into a single CSV: `issuekit :aggregate` writes it to `baselines/consolidated_<MMDD_HHMM>.csv` of the tests repository's clone named by `issuekit: tests_clone:` in `buildkit_master.yaml`. One row per issue-linked test, one column per test run:

```csv
Project,Test ID,Description,Issue,0210_1430,0211_0800
BK,BK-42-BLD-12,Build with an empty pubspec list,#42,OK,OK
BK,BK-56-BLD-3,Build in a path with spaces,#56,OK,X
D4,D4-42-PAR-8,Array parser null element,#42,X,X
D4,D4-42-PAR-7,Array parser crashes on empty arrays,#42,X,OK
CR,CR-103-ENC-4,TestCipherEmptyInput,#103,X,X
```

This gives a single-file view of every issue's test (@code) status across the entire workspace, with history.

### Regression Detection

By comparing each test's last two results, regressions are immediately visible. `:aggregate` prints the changes and writes them to `reports/regression_report.md` beside the consolidated baseline:

```text
Regression: BK-56-BLD-3 (#56) OK → X
Fix: D4-42-PAR-7 (#42) X → OK
```

A test whose first result is a failure is a new failure (`-- → X`).

---

## Regression Detection and Automated Reopening

### The Regression Loop

```mermaid
graph LR
    A["Test run<br/>(issuekit :run-tests)"] --> B["issuekit :sync<br/>reads the baselines"]
    B --> C{"A linked test of a RESOLVED<br/>or CLOSED issue fails?"}
    C -->|"Yes"| D["issuekit :sync detects<br/>regression"]
    D --> E["Reopen issue @issues<br/>via GitHub API"]
    E --> F["Add comment:<br/>'Regression detected —<br/>test D4-42-PAR-7 now fails'"]
    C -->|"No"| G["All clear"]
    B --> H["Issue @issues in TESTING<br/>whose tests all pass:<br/>→ VERIFYING"]
```

### How `:sync` Works

The `:sync` command cross-references issues (@issues) in `tom_issues` with test (@code) results:

Per project it reads the issue-linked tests and their status in the latest testkit baseline; then it reads the state of each issue they link to:

1. For issues in `NEW`, `ANALYZED` or `ASSIGNED` state: if a full test (not just a stub) is found, suggests `→ TESTING`.
2. For issues in `TESTING` state: if all their tests pass, suggests `→ VERIFYING`. A reproduction test that still fails leaves the issue in TESTING.
3. For issues in `RESOLVED` or `CLOSED` state: if a linked test (@code) fails, it is a regression: suggests `→ NEW`, and with `--auto` **reopens the issue (@issues)** with a comment naming the failing tests.

It prints the suggestions as the Sync Report; `--auto` applies them:

```text
Sync Report
===========

Issue  Current   Suggested  Reason
-----  --------  ---------  -----------------------------
#56    RESOLVED  → NEW      Regression: BK-56-BLD-3 fails
#103   ASSIGNED  → TESTING  Full test CR-103-ENC-4 found

Run with --auto to apply changes.
```

This creates a fully automated feedback loop: fix a bug → test passes → issue resolves. Bug reappears → test fails → issue reopens. No manual tracking required.

---

## Command Reference

For the complete command reference with detailed use cases, diagrams, and examples, see [issuekit — Command Reference](issuekit_command_reference.md).

### Quick Reference

#### Issue Management

| Command | Description |
| --- | --- |
| `:incoming` | List the open reports of the quests' incoming repositories not yet taken in |
| `:accept` | Take a report in: the issue item in the owning quest, the report labelled `tom-issue:<id>` |
| `:reject` | Reject a report: the reason commented, the report closed |
| `:mirror` | Bring every accepted report level with its issue item |
| `:new` | Create an issue item in a quest (`--quest`, `--product`), its flow at `new` |
| `:edit` | Edit an issue's fields |
| `:analyze` | Record the analysis → `analyzed`; with `--project` its test entry → `assigned` |
| `:assign` | Add a project's test entry; a `new` or `analyzed` issue → `assigned` |
| `:testing` | → `testing`: a reproduction test exists |
| `:verify` | → `verifying`: every linked test passes |
| `:resolve` | → `resolved`: the fix is confirmed (the user only) |
| `:close` | → `closed` |
| `:reopen` | → `new` from an end status; an archived issue moves back to its live file |
| `:block`, `:duplicate`, `:wontfix` | → `blocked`, `duplicate` (`--of`), `wontfix` |
| `:status` | Any transition the flow allows, by name |
| `:archive` | Move ended issues to the `-archived` file |
| `:move-issue` | Move an issue to another product's file of its quest |
| `:rename-issue` | Rename an issue after an id clash |
| `:link` | Record the candidate todo or a change item |

### Discovery and Querying

| Command | Description |
| --- | --- |
| `:list` | List the quests' issues with filtering and sorting |
| `:show` | Show everything an issue item holds |
| `:search` | Search the issues' title, text, notes and context |
| `:scan` | Scan workspace for tests linked to issues via ID convention |
| `:summary` | Dashboard: counts by status, severity, quest, product |

### Test Management

| Command | Description |
| --- | --- |
| `:promote` | Promote a regular test to issue-linked (insert issue number) |
| `:validate` | Check test ID uniqueness across the workspace, the quests' issue files, ids and keys, and the incoming repositories |

### Workflow Integration

| Command | Description |
| --- | --- |
| `:sync` | Sync issue states with test results — detect fixes and regressions |
| `:aggregate` | Aggregate testkit baselines into `tom_tests` consolidated view |
| `:export` | Export issues as CSV, JSON, or Markdown |
| `:import` | Import issues from a file |
| `:init` | Initialize a project repo for issue tracking (set up templates, labels) |

---

## Integration with Testkit and Buildkit

### The Complete Chain

```mermaid
graph TB
    subgraph "Issue Lifecycle"
        I1["Issue item D4R-alixqd<br/>created in quest tom_d4rt"]
        I2["Test entry D4 added<br/>(assigned, no test)"]
        I3["Test D4-42-PAR-7 created<br/>in tom_d4rt (FAIL)"]
        I4["Developer fixes bug"]
        I5["testkit :test<br/>D4-42-PAR-7: OK/X"]
        I6["issuekit :verify D4R-alixqd<br/>all tests pass → verifying"]
        I7["Reporter confirms<br/>→ RESOLVED → CLOSED"]
    end

    subgraph "Regression Guard"
        R1["Later test runs"]
        R2{"D4-42-PAR-7<br/>still passes?"}
        R3["All clear"]
        R4["issuekit :sync<br/>reports the regression → reopen"]
    end

    I1 --> I2 --> I3 --> I4 --> I5 --> I6 --> I7
    I7 --> R1 --> R2
    R2 -->|"OK"| R3
    R2 -->|"FAIL"| R4
    R4 -->|"reopen"| I3
```

### How Scanning Connects the Dots

| Question | Answer from scanning |
| --- | --- |
| "What tests exist for issue #42?" | Scan the projects' test sources for `<PROJECT_ID>-42-` in test names and marker comments |
| "Do those tests pass?" | Check testkit baselines in the corresponding projects |
| "Which project has tests for this issue?" | The Project ID prefix (e.g., `D4-`) |
| "Does this issue have a full test yet?" | Check if any match has a project-specific part beyond the stub |
| "Is this issue still a problem?" | `:verify` — if all tests pass, the fix works |
| "Did a fix regress?" | `:sync` — checks resolved/closed issues against test results |

### Testkit Baseline Cross-Reference

`:verify`, `:sync`, `:show` and `:aggregate` read the project's latest testkit baseline, `testlog/baseline_*.csv` (where testkit writes it), else `doc/baseline_*.csv` (where older testkit versions wrote it), and take each test's latest result. A test's rows are found per runner:

- **By ID:** the row whose ID column holds the test ID — every test whose ID is in its name.
- **By name:** for a test with a marker comment, the rows without an ID whose name is the declaration's name as its runner reports it: `TestParse` and its subtests `TestParse/...` (Go), `module::tests::parse` (Rust), `test_parse[...]` per parameter (pytest), `parseEmpty()` (JUnit), `Parses` in the group `Calc` (Google Test's `Calc.Parses`).

When several rows belong to a test (subtests, parameters), it passes only when all of them pass.

If testkit hasn't been run recently, `:verify` will report `NOT RUN`.

### Buildkit Integration

- **Project discovery:** Uses the same detection as buildkit (`pubspec.yaml`)
- **Project IDs:** Defined in the project's `buildkit.yaml` (`project_id`), used by both buildkit and issuekit
- **Workspace navigation:** Shares the standard tom_build_base navigation options

---

## Test Runs — Local and GitHub Actions

The workspace's tests are run by a person, from the repository: `issuekit :run-tests` runs `testkit :test` over the workspace on this machine (`testkit -R <workspace-root> :test`), and the baselines it writes are what `:aggregate` and `:sync` read. Nothing schedules it.

GitHub Actions is off on the fleet's repositories, with a few exceptions. A repository that enables Actions for it (a test repository) can hold a test workflow; `issuekit :run-tests --github` dispatches it (`--workflow`, default `nightly_tests.yml`; `--ref`, default `main`) and, with `--wait`, reports the run's conclusion. On a repository with Actions off it refuses before dispatching and says so.

### Why the tests repository?

A workflow there runs from `tom_tests` (private) because:

- The full repository list stays hidden (workflow YAML is not public)
- Test results stay private
- The PAT (Personal Access Token) is stored in a private repo's secrets

### A test workflow

The shape of such a workflow, for a repository that has Actions on:

```yaml
# tom_tests/.github/workflows/nightly_tests.yml
name: Nightly Test Run

on:
  schedule:
    - cron: '0 8 * * *'    # Daily at 08:00 UTC
  workflow_dispatch:         # Manual trigger

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout tom_tests
        uses: actions/checkout@v4

      - name: Checkout workspace repos
        run: |
          repos=(
            "tom_module_basics:xternal/tom_module_basics"
            "tom_module_d4rt:xternal/tom_module_d4rt"
            "tom_module_crypto:xternal/tom_module_crypto"
            # ... all project repos
          )
          for entry in "${repos[@]}"; do
            IFS=: read -r repo path <<< "$entry"
            git clone "https://x-access-token:${{ secrets.MULTI_REPO_PAT }}@github.com/al-the-bear/${repo}.git" "$path"
          done

      - name: Setup Dart
        uses: dart-lang/setup-dart@v1

      - name: Run tests across all projects
        run: |
          # Run testkit :baseline in each project

      - name: Aggregate results
        run: |
          # issuekit :aggregate

      - name: Sync issue states
        run: |
          # issuekit :sync --auto
        env:
          GITHUB_TOKEN: ${{ secrets.MULTI_REPO_PAT }}

      - name: Export snapshots for backup
        run: |
          # issuekit :snapshot
        env:
          GITHUB_TOKEN: ${{ secrets.MULTI_REPO_PAT }}

      - name: Commit results
        run: |
          git add baselines/ snapshots/ reports/
          git commit -m "chore: nightly test run $(date +%Y-%m-%d)"
          git push
```

### Multi-Repo Access

A **fine-grained PAT** scoped to the organization's repos provides access to both public and private repositories.

### Triggering from issuekit

```bash
issuekit :run-tests                    # testkit :test over the workspace, here
issuekit :run-tests --github --wait    # the workflow on the tests repository
```

`--github` reads the repository's Actions permission first and sends a `workflow_dispatch` event only when Actions is on.

---

## Backup and Versioning

### Why Backup?

GitHub Issues are durable, but having a local, versioned copy provides:

- **Disaster recovery**: If GitHub loses data or an account is compromised
- **Audit trail**: Git history shows how issues and tests evolved over time
- **Offline access**: Query the JSON files without API calls
- **Migration**: Data is portable to another issue tracker if needed

### The Snapshot Mechanism

The `:snapshot` command exports all issues (@issues) and test entries (@tests) to JSON files in the clone of `tom_tests` named by `issuekit: tests_clone:` (or the folder `--output` names); whoever runs it commits them:

```mermaid
graph LR
    GH1["tom_issues<br/>(@issues)"] -->|"GitHub API<br/>list all issues"| SNAP[":snapshot"]
    GH2["tom_tests<br/>(@tests)"] -->|"GitHub API<br/>list all issues"| SNAP
    SNAP --> F1["snapshots/issues/<br/>snapshot_20260211.json"]
    SNAP --> F2["snapshots/tests/<br/>snapshot_20260211.json"]
    F1 --> GIT["git commit"]
    F2 --> GIT
```

Each snapshot captures:

- All issues/test entries (open and closed)
- Number, title, state, labels and body
- Creation and update timestamps

Comments are not exported.

### Storage Format

```text
tom_tests/snapshots/
├── issues/
│   ├── snapshot_20260211.json    # All @issues on Feb 11
│   ├── snapshot_20260212.json    # All @issues on Feb 12
│   └── ...
└── tests/
    ├── snapshot_20260211.json    # All @tests on Feb 11
    ├── snapshot_20260212.json    # All @tests on Feb 12
    └── ...
```

Each JSON file holds the export time, the repository and the issues:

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

### Recovery from Snapshot

If issues are lost, `:import` can recreate them:

```bash
issuekit :import tom_tests/snapshots/issues/snapshot_20260211.json
issuekit :import tom_tests/snapshots/tests/snapshot_20260211.json --repo tests
```

### GitHub API Considerations

- **Rate limits**: 5000 requests/hour with PAT. A snapshot takes one request per 100 issues of each repository — well within limits for a daily run.
- **Pagination**: The API returns 100 issues per page. `:snapshot` handles pagination automatically.
- **Recovery**: `:import` creates new issues (new numbers) from a snapshot's titles, bodies and labels.

### On-Demand Snapshots

`:snapshot` is run by hand (or by a workflow on a repository with GitHub Actions on):

```bash
issuekit :snapshot                    # Export both @issues and @tests
issuekit :snapshot --issues-only      # Export only tom_issues
issuekit :snapshot --tests-only       # Export only tom_tests test entries
```

---

## Initial Setup from Existing Codebase

When adopting issuekit in a codebase that already has tests (@code), you need to:

1. Scan existing tests for IDs
2. Decide which tests should be linked to issues
3. Create the initial test entries (@tests) in `tom_tests`

### Scanning Existing Tests

```bash
testkit :list                         # List all tests with their IDs
issuekit :scan                        # List all issue-linked tests (those with issue numbers in IDs)
```

### Initial Import Workflow

```mermaid
graph TB
    A["1. :scan existing tests (@code)"] --> B["2. Identify tests that represent issues"]
    B --> C["3. For each: file matching issue @issues"]
    C --> D["4. :assign creates test entry @tests"]
    D --> E["5. :testing links test to issue"]
```

For a codebase with many existing tests:

```bash
# Step 1: Export existing tests to CSV
testkit :list --output=csv:existing_tests.csv

# Step 2: Review and annotate (offline)
# Mark which tests should be issue-linked

# Step 3: Bulk create issues
issuekit :import annotated_tests.csv --create-issues

# Step 4: Bulk assign to projects
# (issuekit infers project from test ID prefix)
issuekit :assign --bulk annotated_tests.csv
```

### Test Result Storage

Test (@code) results are stored in testkit baselines (per-project) and aggregated to consolidated baselines (in tom_tests). The storage structure:

**Per-project (in each project repo, `testlog/` is gitignored):**

```text
tom_d4rt/testlog/
├── baseline_0211_0800.csv
├── baseline_0212_0800.csv
└── last_testrun.json
```

**Consolidated (in the tom_tests clone named by `issuekit: tests_clone:`):**

```text
tom_tests/baselines/
├── consolidated_0211_0800.csv
├── consolidated_0212_0800.csv
└── ...
```

Naming convention: `baseline_MMDD_HHMM.csv` for per-project (the time of the first run), `consolidated_MMDD_HHMM.csv` for aggregated (the time `:aggregate` ran).

---

## Configuration

issuekit reads configuration from the `issuekit:` section of `buildkit_master.yaml` (workspace level) and the project's `buildkit.yaml` (project level). The workspace is `TOM_WORKSPACE_ROOT` when set, else the nearest directory holding `buildkit_master.yaml`.

### Workspace Configuration

```yaml
# buildkit_master.yaml (issuekit section)
issuekit:
  issue_tracking:
    issues_repo: al-the-bear/tom_issues
    tests_repo: al-the-bear/tom_tests
    default_severity: normal
    default_reporter: alexis
  tests_clone: ../tom_tests       # optional: where :aggregate writes
```

`tests_clone` is a local clone of the tests repository, absolute or relative to the workspace root: `:aggregate` writes the consolidated baseline (`baselines/consolidated_<MMDD_HHMM>.csv`) and the regression report (`reports/regression_report.md`) into it and commits nothing. Without it `:aggregate` only prints.

### Project Configuration

```yaml
# buildkit.yaml
project_id: D4
```

### GitHub Authentication

The token comes from `issuekit: github_auth:` in `buildkit_master.yaml`: a `token` written there, else the environment variable `env_variable` names (default `GITHUB_TOKEN`), else the file `token_file` names.

```yaml
issuekit:
  github_auth:
    env_variable: GITHUB_TOKEN    # the default
    token_file: ~/.tom/github_token
```

`:scan`, `:promote`, `:aggregate` and a local `:run-tests` need no token.

### Label Mapping

Labels are split between the two issue trackers to maintain the one-source-of-truth principle.

**tom_issues labels (@issues)** — created by `:init --repo tom_issues`:

| Label | Color | Purpose |
| --- | --- | --- |
| `new` | blue | Issue just filed |
| `analyzed` | purple | Root cause identified |
| `assigned` | yellow | Assigned to a project |
| `testing` | orange | Reproduction test exists |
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

**Note:** `tom_issues` does NOT have `project:` or `module:` labels. Project and module are stored in the issue item's test entries (@tests).

**tom_tests labels (@tests)** — created by `:init --repo tom_tests`:

| Label | Color | Purpose |
| --- | --- | --- |
| `project:<ID>` | varies | Project assignment (e.g., `project:D4`) |
| `module:<name>` | varies | Module assignment (e.g., `module:parser`) |
| `stub` | yellow | Test entry created, no test yet |
| `has-tests` | green | At least one test exists |
| `all-pass` | green | All linked tests pass |
| `some-fail` | red | At least one test fails |

To find which projects an issue concerns, read its test entries: `issuekit :show <id>`.

---

## Project Traversal

issuekit uses the same navigation system as testkit and buildkit for workspace scanning:

| Option | Description |
| --- | --- |
| `-R, --root[=<path>]` | Workspace mode: detect or specify workspace root |
| `-s, --scan=<path>` | Scan a specific directory for projects |
| `-r, --recursive` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `-p, --project=<pattern>` | Filter by project name pattern |
| `-i, --include=<pattern>` | Include only matching projects |
| `-o, --exclude=<pattern>` | Exclude matching projects |
| `-l, --list` | List projects that would be processed |

These options apply to the eight traversal commands: `:scan`, `:testing`, `:verify`, `:show`, `:promote`, `:validate`, `:sync` and `:aggregate`. They visit the projects testkit runs tests in — Dart and Flutter, Go, Rust, Python, Java and Kotlin (Maven or Gradle), Scala, JavaScript, TypeScript, C and C++ — and no other folder.

Issue management commands (`:new`, `:edit`, `:list`, etc.) operate via the GitHub API and don't need project traversal.

---

## Related Documentation

- [Test Tracking — Concept and Workflow](../../tom_test_kit/doc/test_tracking.md) — Testkit workflow and commands
- [CLI Tools Navigation Guide](../../../basics/tom_build_base/doc/cli_tools_navigation.md) — Standard navigation options
- [Build Base User Guide](../../../basics/tom_build_base/doc/build_base_user_guide.md) — Configuration and project discovery
