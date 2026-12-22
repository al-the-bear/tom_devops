# Tom Issue Kit

> Tom Issue Kit is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in this package's license — see
> [LICENSE](LICENSE).

Issue tracking CLI for the Tom Framework.

`issuekit` bridges the gap between **discovering a problem** and **confirming it
is fixed**. It keeps each accepted issue as an **issue item** in the quest that
owns it (`_ai/quests/<quest>/issues[.<product>].<quest>.todo.yaml`, an id such as
`TC-alfkqd` that never depends on a package or a repository), moves it through the
issue flow, links issues to reproduction tests by an ID convention, and
synchronises issue state with real test results — so an issue cannot be called
*resolved* until the test that reproduces it actually passes.

It is one of the Tom CLI kits, built on [`tom_build_base`](../../basics/tom_build_base/)
(the v2 CLI framework) and [`tom_github_api`](../../basics/tom_github_api/) (the GitHub
REST client).

---

## Overview

`testkit` tells you *what* failed. `issuekit` tells you *why* it matters, *where*
it belongs, *what* to do about it, and — critically — **whether the fix actually
resolved the original problem**. It fills the space that neither `testkit` nor
`buildkit` covers:

| Tool | Scope |
| --- | --- |
| [`testkit`](../tom_test_kit/) | Runs the tests of Dart, Flutter, Go, Rust, Python, Java, Kotlin, Scala, JavaScript, TypeScript, C and C++ projects, tracks results over time, detects regressions. |
| [`buildkit`](../../basics/tom_build_kit/) | Builds, analyzes, and manages projects. |
| **`issuekit`** | Records discovered problems as issue items in the quests, tracks the projects and tests they concern, moves them through the issue flow, and synchronises states with the test results. |

### Where issues live

| Layer | Where | Purpose |
| --- | --- | --- |
| **Issue items** | `_ai/quests/<quest>/issues.<quest>.todo.yaml` (the quest's own issues), `issues.<product>.<quest>.todo.yaml` (a product's), with `-archived` siblings | Every accepted issue: its text, severity, reporter, the projects it concerns (test entries), its candidate and change items, and its lifecycle — the state-only process `issue` ([`_ai/processes/issue/issue.flow.yaml`](../../../_ai/processes/issue/issue.flow.yaml)) in its `processes` entry. |
| **GitHub** | each quest's incoming repositories (`tom_issues`, its products' repositories), `tom_tests` (private) | Reports from outside, taken in with `:accept` and kept level with their issue items by the mirror; the consolidated baselines, regression report and snapshots in `tom_tests`. |
| **Code** | project repos | The actual code and the tests, in any language testkit runs, that exercise the reported behaviour. |

An issue id is the quest's key (`key:` in `_ai/quests/<quest>/quest.yaml`) and a
six-character date code of its creation time in UTC — year, month, day, hour,
minute, second — with a clash letter when needed: `TC-alfkqd`. An archived
issue's id still resolves, through the archive file. The design is
`_ai/quests/build_tom/issues_in_quests.md`; the details are in
[issue_tracking.md](doc/issue_tracking.md#issues-kept-in-the-quests).

A **convention-based link** ties issues to tests: a test whose ID encodes an
issue is discovered by `issuekit :scan`, so traceability comes from naming, not
from a brittle external mapping. The ID starts the test's name where the
framework takes free text (`test('TC-alfkqd-PAR-7: ...')`), else it stands in
a marker comment above the test (`// test-id: TC-alfkqd-PAR-7` above
`func TestParse`, `#` in Python); the forms per language are in
[Test IDs in Every Language](doc/issue_tracking.md#test-ids-in-every-language).
An issue-linked test id is `<issue id>[-<module part>]`, the issue id alone a
stub; the module part is unique within the issue. `:scan --update` records the
ids found in the issue's test entries (`issue.tests`).

---

## Installation

`issuekit` is a **workspace-internal CLI** (`publish_to: none`). It is not
published to pub.dev; it is built in place from this package and run as the
`issuekit` executable. Build it with `buildkit` (or `dart compile exe
bin/issuekit.dart`) and put the result on your `PATH`.

```bash
issuekit --help            # command list and global options
issuekit version           # full version string
```

A short shell alias keeps day-to-day use terse:

```bash
alias ik=issuekit
```

**SDK requirement:** Dart `^3.10.4`. **Dependencies:** `tom_build_base: ^2.55.0`
(hosted, the v2 CLI framework), `tom_todo_model: ^7.1.0` (the issue item and the
todo files) and `tom_github_api` (the GitHub REST client).

### Configuration

`issuekit` reads its configuration from the quest records and two files; no
flags are needed once they are in place. The workspace is `-R <root>`, else
`TOM_WORKSPACE_ROOT` when set, else the nearest directory holding
`buildkit_master.yaml`; its issues are in the `_ai` folder at or above it.

```yaml
# _ai/quests/<quest>/quest.yaml (each quest)
key: TC            # the issue key: 2-6 upper-case letters and digits
products:          # optional: each product gets its own issue file
  - id: tom_uam
    name: Tom UAM
```

```yaml
# buildkit_master.yaml (workspace root)
issuekit:
  issue_tracking:
    issues_repo: al-the-bear/tom_issues   # @issues intake
    tests_repo:  al-the-bear/tom_tests    # @tests tracking
  github_auth:
    token_file: ~/.tom/github_token       # or rely on GITHUB_TOKEN
  tests_clone: ../tom_tests               # optional: where :aggregate writes
```

```yaml
# buildkit.yaml (each project root)
project_id: D4
```

The GitHub token comes from `github_auth`: a `token` written there, else the
environment variable `env_variable` names (default `GITHUB_TOKEN`), else the
file `token_file` names (`~` is the home folder). `tests_clone` is a local
clone of the tests repository: `:aggregate` writes the consolidated baseline
and the regression report into it. Help and version run without a token, and
so do the commands that touch only the workspace: the commands on issue items
(`:new` … `:link`, `:list`, `:show`, `:search`, `:summary`), `:scan`,
`:promote`, `:validate`, `:sync`, `:aggregate` and `:run-tests` without
`--github`. With a token the commands on issue items also mirror every move to
the item's GitHub report. `:incoming`, `:accept`, `:reject`, `:forward`, `:mirror` and
`:migrate-issues`, and every other command, require one and a valid
`issue_tracking` block.

The issues of the old layout (GitHub issues in `issues_repo`, test entries in
`tests_repo`) move into the quests once: the first command that works on
issues runs the migration while `issue_tracking:` has no `migrated:`, and
`:migrate-issues` runs it on demand (`--dry-run`; `--issue <n> --quest <q>`
places an issue whose quest is not unique). It rewrites the migrated issues'
test ids in code, writes `_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md` and
`migrated: <date>`; `:show D4-42` and `:show tom_issues#42` find a migrated
issue by its old name ([The migration of the old
issues](doc/issue_tracking.md#the-migration-of-the-old-issues)).

---

## Quick start

```bash
# File a problem in its quest — an issue item, its flow at new.
issuekit :new "Parser crashes on empty input" --quest tom_d4rt --severity high --tags "parser,crash"
# -> Created issue D4R-alixqd: Parser crashes on empty input

# Record analysis and the target project — new → analyzed → assigned.
issuekit :analyze D4R-alixqd --root-cause "Missing null check" --project tom_d4rt --module parser

# Move it through the flow as the work goes on.
issuekit :testing D4R-alixqd
issuekit :verify D4R-alixqd
issuekit :resolve D4R-alixqd --fix "Added the empty check"
issuekit :close D4R-alixqd

# Archive the ended issues of the quest.
issuekit :archive --quest tom_d4rt
```

Every command prints a shared end-of-run summary (from `tom_build_base`) so
errors and skips are reported consistently across the kits.

---

## Example projects

| Location | What it shows |
| --- | --- |
| [`bin/issuekit.dart`](bin/issuekit.dart) | The CLI entry point — config load, token/issue-tracking validation, v2 `ToolRunner` wiring. |
| [`test/`](test/) | 385 tests across config / services / v2 executors / output formatting, run against a fake filesystem and a mock GitHub client, and a fixture project per language (`test/integration/language_fixtures_test.dart`). |
| `../tom_devops_samples/tom_issue_kit_sample/` | A worked issue-lifecycle walkthrough — see the [samples learning path](../README.md). *(forward reference — added later in this quest.)* |

---

## Usage

The CLI is **multi-command**: every operation is a `:command` (built on the
`tom_build_base` v2 framework). Run `issuekit help <command>` for per-command
detail. Commands fall into four groups.

### Global options

```text
issuekit --help            # show all commands
issuekit --version         # version string
issuekit help <command>    # detailed help for one command
issuekit help pipelines    # framework help topics
```

Most query/export commands accept `--output <format>` where `<format>` is
`plain` (default), `csv`, `json`, `md`, or `<format>:<filename>` to write a file.

### 1. Issue management — the issue flow

These commands work on the issue items of the quests. Each move is checked
against the issue flow (`_ai/processes/issue/issue.flow.yaml`) and the actor
who makes it (`--by user|agent|tool`, default `user`); a move the flow does not
allow is refused with the reason. `--note` writes a line into the issue's notes.

```text
NEW ──analyze──▶ ANALYZED ──assign──▶ ASSIGNED ──testing──▶ TESTING ──verify──▶ VERIFYING
 │                   │                   ▲    │                ▲    ▲                │
 │                   │                   └─block─▶ BLOCKED ────┘    └───────────────┤ (test fails)
 ├──duplicate / wontfix (ended)          │                                          resolve (user)
 ▼                                       │                                          ▼
DUPLICATE, WONTFIX ──reopen (user)──▶ NEW    CLOSED ◀──close── RESOLVED ──(regression)──▶ NEW
                                                │
                                             reopen (a regression; an archived issue moves back)
```

While the flow is not at an end the issue item's core status is `in-progress`;
`closed` makes it `completed`, `duplicate` and `wontfix` `cancelled`.

`--project` takes a project's `project_id`, its name or its folder name (`tom_d4rt`) and stores the `project_id`; a value naming no project with a `project_id` is refused.

| Command | Effect |
| --- | --- |
| `:new "<title>" --quest <q>` | Create an issue item → NEW, in the product's file with `--product <p>`, else in the quest's own issues. Options: `--severity`, `--context`, `--expected`, `--symptom` (its text), `--tags`, `--labels`, `--reporter`, `--by`. |
| `:edit <id>` | Edit its fields: `--title`, `--severity`, `--context`, `--expected`, `--symptom`, `--tags`, `--labels`. |
| `:analyze <id>` | → ANALYZED (`--root-cause`, `--note`); with `--project` (and `--module`) also its test entry → ASSIGNED. |
| `:assign <id> --project <p>` | Add the project's test entry (`--module`, `--spec-sections`); a NEW or ANALYZED issue → ASSIGNED. |
| `:testing <id>`, `:verify <id>` | → TESTING once a full test of the issue exists in its entries' projects, → VERIFYING once every one passes in the latest baselines; the move is the tool's. |
| `:resolve <id>` | → RESOLVED (`--fix`, its resolution; the user only). |
| `:close <id>` | → CLOSED. |
| `:reopen <id>` | → NEW from CLOSED, DUPLICATE or WONTFIX (a reopen); an archived issue moves back to its live file. |
| `:block <id>` | → BLOCKED (from ASSIGNED or TESTING). |
| `:duplicate <id> --of <other>` | → DUPLICATE of another issue. |
| `:wontfix <id>` | → WONTFIX. |
| `:status <id> <status>` | Any transition the flow allows, by name (`--of` with `duplicate`). |
| `:archive [<id>...]` | Move ended issues (CLOSED, DUPLICATE, WONTFIX) to the `-archived` file (`--quest`). |
| `:move-issue <id>` | Move it to another product's file of its quest (`--product <p>`) or to the quest's own issues (`--own`); the id stays. |
| `:rename-issue <id> <new id>` | Rename it (after an id clash between machines), keeping the old id in its notes and following every `duplicate_of`; its tests' ids in code and in its entries follow. |
| `:link <id>` | Record its candidate todo (`--candidate <quest>/<todo>`) or a change item (`--change-item <product>@<version>#<item>`). |

```bash
issuekit :new "Memory leak in server" --quest tom_core --severity critical
issuekit :analyze TC-alfkqd --root-cause "Unclosed stream" --project tom_core_server
issuekit :verify TC-alfkqd --by agent
issuekit :resolve TC-alfkqd --fix "Close the stream on dispose"
```

### Reports from outside — the intake and the mirror

Each quest takes in the reports of its **incoming repositories**: the
repositories (by `repos.yaml`) holding its products' projects, plus
`issue_intake.add`, minus `issue_intake.exclude` in its `quest.yaml`; a
repository belongs to one quest at most. These commands need a GitHub token.

| Command | Effect |
| --- | --- |
| `:incoming` | The open reports not yet taken in (`--quest`, `--output`), with those forwarded to the quest (`tom-quest:<quest>`) and without those forwarded away. |
| `:accept <owner>/<repo>#<n>` | The issue item in the owning quest and product (`--quest`, `--product`, `--severity`, `--by`); the report labelled `tom-issue:<id>`, its body line and an *Accepted as* comment. Accepting it again changes nothing. |
| `:reject <owner>/<repo>#<n> --reason <text>` | The reason commented, `tom-rejected`, the report closed. |
| `:forward <owner>/<repo>#<n> --quest <q>` | A report in the wrong quest forwarded: labelled `tom-quest:<q>` and commented (`--analysis <file>` attached); it leaves its quest's `:incoming` and appears in `<q>`'s, also from a repository `<q>` does not take in, and `:accept` takes it into `<q>`. |
| `:mirror` | Every accepted report level with its item: `tom-status:<status>`, closed at `closed`, `duplicate`, `wontfix` or when archived, reopened on a reopen (`--quest`). |
| `:migrate-issues` | The old issue repository's issues with a test entry into their quests, their tests' ids rewritten (`--dry-run`, `--issue <n> --quest <q>`); also run by the first issue command until `migrated:` is written. |

```bash
issuekit :incoming --quest tom_uam
issuekit :accept al-the-bear/tom_uam#17 --severity high
issuekit :mirror
```

### 2. Discovery and querying

| Command | Effect |
| --- | --- |
| `:list` | List the quests' issues (`--quest`, `--product`, `--state`, `--severity`, `--tags`, `--all` adds ended issues, `--archived` the archive, `--sort id\|severity\|status\|title`, `--output`). |
| `:show <id>` | Show everything the issue item holds, an archived one too; names a retired quest's id. |
| `:search "<text>"` | Search title, text, notes and context (`--quest`, `--archived`, `--output`). |
| `:scan [<id>]` | Scan the workspace for tests of issues by ID convention (`-p`/`--project` project filter, `--state`, `--update` writes the test entries, `--missing-tests` lists the entries without a full test, `--output`). |
| `:summary` | Dashboard of counts by status, severity, quest and product (`--quest`, `--archived`, `--output`). |

```bash
issuekit :list --quest tom_core --state new
issuekit :list --all --archived --output md:issues.md
issuekit :scan --missing-tests
issuekit :summary --output=md:summary.md
```

### 3. Test management

| Command | Effect |
| --- | --- |
| `:promote <test-id> --issue <id>` | Promote a regular test to a test of the issue, `<issue id>-<part>` (`--as <part>`, `--dry-run`); a part the issue already has is refused. |
| `:validate` | Check the test ids (`--project`, `--fix`): unique, no regular test beside its promoted one, every issue-linked id resolving, a module part in one project of its issue only; then the quests' issue files: every file reads, holds issue items only, each issue carries its quest's key and its file's product, has its issue flow, ids are unique ignoring case, no quest key is held twice or equals a visited project's `project_id`. |

```bash
issuekit :promote D4-PAR-15 --issue TC-alfkqd --dry-run
issuekit :validate --project tom_d4rt
```

### 4. Workflow integration

| Command | Effect |
| --- | --- |
| `:sync` | Move the issue items by their tests' results — testing, verifying, regressions reopened, an archived issue included (`--auto` makes the moves, `--project`, `--dry-run`). |
| `:aggregate` | Aggregate `testkit` baselines into the `tom_tests` consolidated view, the issue id in its `Issue` column (`--output`). |
| `:export` | The quests' issue items as CSV/JSON/Markdown/text, one record per issue with its test entries (`--output` required; `--quest`, `--product`, `--state`, `--severity`, `--project`, `--tags`, `--all`, `--archived`). |
| `:snapshot` | Every quest's issue items, archived ones included, into one JSON file per run (`issues_<yyyymmdd>_<hhmm>.json` in the tests clone's `snapshots/`, or `--output`). |
| `:init` | The labels the intake and the mirror write (`tom-rejected`, `tom-status:<status>`) in the quests' incoming repositories (`--quest`, `--force`; needs a token). |
| `:run-tests` | Run the tests: `testkit :test` over the workspace, or with `--github` the test workflow on the tests repository (refused when GitHub Actions is off there; `--workflow`, `--ref`, `--wait`). |

```bash
issuekit :sync --auto
issuekit :export --state testing --output=json:testing.json
issuekit :snapshot
issuekit :init --quest tom_uam
```

### Project traversal

Commands that work against code — `:scan`, `:promote`, `:validate`, `:sync`,
`:aggregate` — support project traversal
(`worksWithNatures: testedNatures`, the natures testkit runs tests in): point
`issuekit` at the workspace and it walks the Dart, Flutter, Go, Rust, Python,
Java, Kotlin, Scala, JavaScript, TypeScript, C and C++ projects, applying the
command per project. The remaining
commands act on the quests' issue files or on the GitHub repositories and do
not traverse.

### Library use

The same operations are available programmatically — `bin/issuekit.dart` is a
thin wrapper over `QuestIssueService` (the issue items), `ReportDesk` (the
reports on GitHub) and `TestWorkflowService` (the tests repository's workflow):

```dart
import 'package:tom_issue_kit/tom_issue_kit.dart';

final ai = QuestRecords.findAiRoot(Directory.current.path)!;
final issues = QuestIssueService(aiRoot: ai);
final issue = await issues.create(quest: 'tom_core', title: 'Leak in server');
await issues.transition(issue.id, 'analyzed', by: FlowActor.agent);
for (final i in issues.issues(quest: 'tom_core')) {
  print('${i.id} ${i.status} ${i.item.headline}');
}
```

---

## Architecture

```text
        bin/issuekit.dart
              │ loads IssueKitConfig, resolves the token where a command needs GitHub
              ▼
        ToolRunner  (tom_build_base v2)
              │ dispatches issuekitTool's :commands to …
              ▼
        createIssuekitExecutors(service, issues)   ← CommandExecutor per command
              │ calls
              ├──────────────────────────────┐
              ▼                              ▼
        QuestIssueService                ReportDesk, TestWorkflowService
        issue items in _ai/quests/       reports, labels, the test workflow
              │ tom_todo_model                │ tom_github_api
              ▼                              ▼
        issues[.<product>].<quest>.todo.yaml   GitHub REST API v3
```

The CLI shell, argument parsing, help and traversal come from
`tom_build_base`'s v2 framework; the item format and the todo files from
`tom_todo_model`; the GitHub transport from `tom_github_api`; everything
issue-specific lives in `QuestIssueService`, `ReportDesk` and the per-command
executors.

### Key types

| Type | Role |
| --- | --- |
| `issuekitTool` | The `ToolDefinition` — declares all 35 `:commands`, their options and help topics. |
| `createIssuekitExecutors` | Builds the `CommandExecutor` map (one per command) bound to a `TestWorkflowService` and the workspace's `QuestIssueService`. |
| `QuestIssueService` | The issue items of the quests: create, move by the issue flow, assign, edit, link, archive, move between products, rename, resolve ids (live, archived, retired quests) and validate. |
| `FlowFacet`, `coreStatusFor` | The issue flow (`_ai/processes/issue/issue.flow.yaml`, bundled as `bundledIssueFlowYaml`): transitions and who makes them, and the core status an item's processes give. |
| `allocateIssueId`, `issueDateCode`, `parseIssueId` | Issue ids: the quest key and the date code, a clash letter on a clash ignoring case. |
| `QuestRecords` | The quests' keys, products and `issue_intake` (`quest.yaml`) and the keys retired quests reserve (`_ai/quest_repos/`). |
| `IssueIntake` | The quests' incoming repositories (from `repos.yaml`, the products' projects and `issue_intake`) and the claims on them. |
| `ReportDesk`, `GitHubReportMirror` | The reports: `:incoming`, `:accept`, `:reject`, `:forward`, unowned repositories, the labels `:init` creates; the mirror every flow move calls. |
| `IssueMigration` | The one-time migration of the old layout's GitHub issues into the quests (`:migrate-issues`). |
| `TestWorkflowService` | The tests repository's workflow, dispatched and followed by `:run-tests --github`. |
| `IssueKitConfig` | Workspace configuration loaded from the `issuekit:` section of `buildkit_master.yaml` (`workspaceRootFor` finds the workspace); exposes `token`, `issueTracking`, `isValid`. |
| `IssueTrackingConfig` | The `issues_repo` / `tests_repo` slugs. |
| `ProjectConfig` | Per-project `project_id` from the project's `buildkit.yaml`. |
| `GitHubAuthConfig` | Token resolution (explicit / `GITHUB_TOKEN` / `~/.tom/github_token`). |
| `OutputFormatter` | Renders results as plain / csv / json / md (or to a file). |

---

## Ecosystem

```text
                       issuekit  (this package)
                    ┌──────┴───────┐
                    ▼              ▼
            tom_build_base    tom_github_api
            (v2 CLI fw)       (GitHub REST v3)
                                   │
                                   ▼
                         GitHub: the incoming repositories'
                         reports, the tests repository

        sibling kits:  testkit (results)   buildkit (build)
```

`issuekit` sits alongside `testkit` and `buildkit` as a peer CLI kit; all three
share the `tom_build_base` framework, and `issuekit` additionally drives the
GitHub trackers through `tom_github_api`.

---

## Further documentation

| Document | What it covers |
| --- | --- |
| [`doc/issue_tracking.md`](doc/issue_tracking.md) | The concept and workflow — three-repository architecture, ID scheme, full issue lifecycle, convention-based test linking, regression detection. |
| [`doc/issuekit_command_reference.md`](doc/issuekit_command_reference.md) | The complete command reference — every `:command`, its options and examples. |
| [`doc/issuekit_implementation_todos.md`](doc/issuekit_implementation_todos.md) | Implementation status and remaining work for the CLI. |

### Related packages

| Package | Relationship |
| --- | --- |
| [`tom_github_api`](../../basics/tom_github_api/) | The GitHub REST client `issuekit` uses for all tracker operations. |
| [`tom_build_base`](../../basics/tom_build_base/) | The shared v2 CLI framework (arg parsing, help, traversal, run summary). |
| [`tom_test_kit`](../tom_test_kit/) | The `testkit` CLI — produces the test results `issuekit :sync` consumes. |
| [`tom_build_kit`](../../basics/tom_build_kit/) | The `buildkit` orchestrator — the sibling build kit. |
| [Tom DevOps map](../README.md) | The repository-level index for the whole devops toolchain. |

---

## Status

- **Version:** 3.4.0 (`publish_to: none` — workspace-internal)
- **SDK:** Dart `^3.10.4`
- **Dependencies:** `tom_build_base: ^2.74.0`, `tom_github_api: ^1.7.0` and
  `tom_todo_model: ^7.1.0` (hosted), `path`, `yaml`.
- **Binary:** `issuekit`.
- **Commands:** 24 (`:new … :run-tests`) across issue management, discovery,
  test management and workflow integration.
- **Tests:** 385.

---

## License

See [LICENSE](LICENSE); each package in this repository carries its own license
terms.
