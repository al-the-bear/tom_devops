# Changelog

## 3.5.0

### Fixed

- `:validate`'s quest phase finishes in seconds: the project listing the
  incoming repositories need (tom_build_base 2.77.0) no longer follows
  directory symlinks — a DMG staging folder's `Applications` link took it
  through the machine's applications for 25 minutes without output.
  Tests IK-VQP-1, 2 (a fixture quest tree with such a link and a loop,
  bounded).

### Added

- `:validate --no-quests`: checks only the projects scanned (their test
  ids, their issue-linked tests resolving), not the quests' issue files,
  keys and incoming repositories; without issue-linked tests it reads
  nothing of `_ai` (IK-VQP-3).

## 3.4.0

### Added — `:forward`, a report forwarded to another quest

- `issuekit :forward <owner>/<repo>#<n> --quest <q> [--analysis <file>]`
  labels the report `tom-quest:<q>` (replacing an earlier one) and comments
  it, the analysis attached. `:incoming` leaves a report forwarded away out
  of its quest's list and lists one forwarded to the quest, also from a
  repository the quest does not take in; `:accept` takes a forwarded report
  into the quest it was forwarded to (IK-RPT-13).

### Changed

- Takes tom_build_base 2.74.0, and tom_github_api hosted (`^1.7.0`) instead
  of by path.

## 3.3.0

### Changed — `:validate` warns about lower-case letters anywhere in a test ID

- A test name whose ID part has a lower-case letter in any segment is a near
  ID, not only a letter after a number at the end (`WONEQR52-S1a`,
  `WONEQR51-7b-script`, `WONEQR56-1-Ua`, `WONEQR58-2a1`; an issue ID's date
  code excepted). The warning names the ID it means; `--fix` renames it
  (`S1-A`, `7-B-SCRIPT`, `1-U-A`, `2-A1`) unless the form is ambiguous
  (`14ab`) or the project has the ID already (build_tom aft_ids,
  IK-SCN-NEAR-3..5, IK-INT-VAL-12..13).

## 3.2.1

### Fixed

- `:sync`, `:promote` and `:migrate-issues` read their own `--dry-run` in
  either position (`CliArgs.flagFor`). On tom_build_base 2.63.0 a command's
  own option written after it is the command's, so `:sync --auto --dry-run`
  would otherwise have applied the changes (build_tom optcoll1, IK-OPTS-9).

## 3.2.0

### Changed — issuekit accepts exactly the options its help lists

- On tom_build_base 2.61.0 (build_tom unkopt1) an option issuekit does not
  support stops the run with a usage error naming the closest option. A
  transition takes only what its command declares: `:resolve --fix`,
  `:duplicate --of`; `--fix` on `:close` and `--root-cause` on a transition
  (only `:analyze` has it) are refused (IK-OPTS-8).

## 3.1.0

### Added

- `:validate` warns about a test name that is an ID but for a lower-case
  letter after a number (`GEN-055a`, `I-BUG-14a`): no test ID to issuekit, so
  it was never checked for duplicates or linked to an issue. The warning names
  the file and line and the ID it means (`GEN-055-A`); a project whose only
  names are such is no longer passed as having no tests.
- `:validate --fix` renames such a name in its source to the ID it means,
  also one the formatter put on the line after its call, unless the project
  has that ID already; `--dry-run` reports the renames.

## 3.0.1

### Fixed

- `:validate` prints its findings as written: on tom_build_base 2.59.0 the
  runner writes item errors literally, so `src/utils/__tests__/x.ts:81` no
  longer comes out as `src/utils/tests/x.ts:81` (underlined on a terminal,
  the underscores gone in a pipe). The same for every command's messages
  and the migration report's paths.

## 3.0.0

### Fixed — a test name wrapped onto the next line

- The test scanner reads a name the formatter put on the line after the call
  (`test(` and then `'ID: ...'`): `:validate` reports its duplicates,
  `:link` / `:scan` find it, and a rename rewrites the line that spells it.

### Changed — no command reads the old GitHub issue repositories

- **`:export`** writes the quests' issue items (`--quest`, `--product`,
  `--state`, `--severity`, `--tags`, `--project` by test entry, `--all`,
  `--archived`; `--output` csv, json, md, plain), one record per issue with
  its flow status, reporter, report and test entries; no token.
- **`:snapshot`** writes every quest's issue items, archived ones included, as
  stored into one JSON file per run (`issues_<yyyymmdd>_<hhmm>.json`, format
  `tom-issue-snapshot` 1) in the tests clone's `snapshots/` or `--output`; no
  token. `--issues-only` and `--tests-only` are gone.
- **`:init`** creates the labels the intake and the mirror write
  (`tom-rejected`, `tom-status:<status>` per flow status) in the quests'
  incoming repositories (`--quest`, `--force`, which is read as the global
  option too); `--repo` is gone.
- **`:import` is retired**: issues are created with `:new` and `:accept`, the
  issue items are restored from `_ai`'s git history, the old issues are moved
  by `:migrate-issues`.
- `IssueService` is `TestWorkflowService`: only the tests repository's
  workflow (`:run-tests --github`) is left of it. Only `:run-tests --github`
  needs `issue_tracking:`.

## 2.0.0

### Changed — issues are kept in the quests

- **Issue items.** An accepted issue is an item of `tom_todo_model` (7.1.0,
  now a dependency) with the stored type `issue`, in the owning quest's
  `_ai/quests/<quest>/issues.<quest>.todo.yaml` or a product's
  `issues.<product>.<quest>.todo.yaml`, with `-archived` siblings.
  `QuestIssueService` reads and writes them (build_tom
  `issues_in_quests.md`).
- **Issue ids** `<quest key>-<date code>[<clash letter>]` (`TC-alfkqd`): the
  quest's `key:` and six characters of the UTC creation time (year, month,
  day `a`–`z` `ß` `ä` `ñ` `ö` `ü`, hour, minute and second from a
  60-character alphabet), every position in code-point order; a clash letter
  on a clash ignoring case. An id resolves through the live and archived
  files, and a retired quest's descriptor in `_ai/quest_repos/`.
- **The issue flow** `_ai/processes/issue/issue.flow.yaml` (bundled for a
  workspace without it): every move is checked against it and its actor
  (`--by user|agent|tool`), written into the item's `processes` entry with
  its history; the core status follows (`in-progress`, `completed` at
  `closed`, `cancelled` at `duplicate` and `wontfix`). A reopen moves an
  archived issue back to its live file.
- **The commands on issue items** need no GitHub token: `:new` (`--quest`,
  `--product`), `:edit`, `:analyze`, `:assign` (test entries in
  `issue.tests`), `:testing`, `:verify`, `:resolve`, `:close`, `:reopen`,
  and the new `:block`, `:duplicate --of`, `:wontfix`, `:status`, `:archive`,
  `:move-issue`, `:rename-issue`; `:link` records the candidate todo and
  change items; `:list`, `:show`, `:search` and `:summary` read the issue
  items (`--quest`, `--product`, `--archived`).
- **`:validate`** also checks the issue files after its traversal: files and
  items well formed, keys and products right, the flow entry, ids unique
  ignoring case, quest keys apart from the visited projects' ids. It no
  longer looks issue numbers up on GitHub.
- **The intake from GitHub and the status mirror.** A quest's incoming
  repositories are the repositories (by `repos.yaml`) holding its products'
  projects, plus `issue_intake.add`, minus `issue_intake.exclude` of its
  `quest.yaml`. `:incoming` lists their open reports not yet taken in;
  `:accept <owner>/<repo>#<n>` creates the issue item in the owning quest
  and product (`issue.report`, `reporter.login`, the report quoted) and
  marks the report (`tom-issue:<id>`, a body line, a comment), a second
  accept changing nothing; `:reject` comments, labels `tom-rejected` and
  closes. With a token every flow move mirrors the report
  (`tom-status:<status>`, closed at an end or when archived, reopened on a
  reopen, `issue.mirror` recorded); `:mirror` brings every report level.
  `:rename-issue` moves the report's label. `:validate` refuses a repository
  two quests take in and, with a token, lists unowned repositories with open
  reports.
- **The test-id grammar** `<issue id>[-<module part>]` (`TC-alfkqd-PAR-7`;
  the issue id alone is the stub) in the scanners of every language: an id is
  issue-linked when its second segment is a date code with an optional clash
  letter, read with the letters `äñößü`, `ÄÖÜ`, `Œœ`; the old form
  `<PROJECT_ID>-<number>-<part>` is a regular id. `TestIdMatch` carries
  `prefix`, `issueId` and `part`; `parseTestId` reads an id. A test source
  holding the comment `issuekit: fixture-ids` (test ids as data) is not
  scanned.
- **Test entries** are the issue items' `issue.tests`: `:scan --update`
  writes each scanned project's `ids` and `scanned` and adds an entry for a
  project whose tests name the issue; `:scan --missing-tests` lists the
  entries without a full test; `:scan <issue id>` and `:scan --state` read
  the issue items (no token). `:assign --spec-sections` records the
  specification sections a project's tests are derived from; `:show` prints
  them with the ids and the scan time.
- **`:promote <test-id> --issue <issue id> [--as <part>]`** renames a regular
  test to `<issue id>-<part>`, refuses a part the issue already has in any
  project, and records the new id in the issue's entry.
- **`:testing` and `:verify`** read the tests of the issue's entries'
  projects: `:testing` needs a full test, `:verify` every test passing in the
  latest baselines; the move is the tool's where the flow allows it.
- **`:sync`** moves the issue items (no token): `assigned` with a full test
  to `testing`, `testing` all passing to `verifying`, `verifying` with a
  failure back to `testing`, a failing `resolved` or `closed` issue reopened
  (an archived one moved back to its live file); `--auto` makes the moves by
  the tool.
- **`:aggregate`** writes the issue id into the `Issue` column and the
  project whose sources hold the test into `Project`.
- **`:validate`** resolves every issue-linked test id (an archived issue's and
  a retired quest's resolve), reports a module part in two projects of one
  issue, checks duplicates by the full id, and takes only the project's own
  regular ids for a conflict with a promoted test.
- **`:rename-issue`** rewrites the issue's tests' ids in the sources of its
  entries' projects and in the entries.
- **The migration of the old issues** (`:migrate-issues`, `IssueMigration`):
  the issues of `issue_tracking: issues_repo` with a test entry in
  `tests_repo` become issue items of the quest owning their projects (by
  product, else by `repositories`), with `issue.migrated_from`; their tests'
  ids in code take the new ids (a part two projects share keeps the project's
  name); the old issues are marked `tom-issue:<id>` and their test entries
  closed. The first command that works on issues runs it once while
  `issue_tracking:` has no `migrated:` (needs a token), then writes
  `migrated: <date>`; the report goes to `_ai/workspaces/<workspace>.issues_migration.<yyyymmdd>.md`.
  `:show` finds a migrated issue by its old name (`D4-42`, `tom_issues#42`).
  `QuestRecord.repositories`; `ReposMap` reads `repos.yaml` for the intake and
  the migration; `rewriteTestId` lives in `test_scanner.dart`.
- `:show` no longer visits projects; `:list --repo`,
  `:edit --project/--module/--assignee` and `:link --test-id` are gone.

## 1.8.0

### Added — the options that did nothing work; `--project` takes a name

- `--output` of `:list`, `:search`, `:summary` and `:scan`: `plain`, `csv`,
  `json` or `md`, to stdout or with `<format>:<file>` to the file, through
  the formatter `:export` uses. `:scan --output` writes every project's tests
  as one table after the traversal; `:summary` gives the dashboard as
  `plain`, the counts as `json`, rows of group, name and count as `csv` /
  `md`. Without `--output` the commands print as before.
- `:list --repo issues|tests`, as `:search --repo`.
- `:scan --state <state>` keeps the tests of the issues in that state; the
  issues are listed once from tom_issues, so it needs the GitHub token (plain
  `:scan` still does not).
- `:edit --module` sets the module on the issue's test entry in tom_tests,
  where `:analyze` and `:assign` put it; `:edit --project` also moves the test
  entry (`project:` label, title prefix, body). An issue without a test entry
  is refused before anything changes. `IssueService.updateTestEntry`.
- `--project` of `:new`, `:edit`, `:analyze`, `:assign`, `:list` and `:export`
  takes a project's `project_id`, its name or its folder name and stores the
  `project_id`; a value naming no project, several, or one without a
  `project_id` is refused (`ProjectIdResolver`).

## 1.7.0

### Added — `:sync` writes the Sync Report; `:aggregate` writes the consolidated baseline

- **`:sync`** reads each linked issue's state after the traversal and prints
  the Sync Report (Issue, Current, Suggested, Reason): a RESOLVED or CLOSED
  issue whose linked test fails is a regression (→ NEW, reopened with a
  comment); a NEW, ANALYZED or ASSIGNED issue with a full test → TESTING; an
  issue in TESTING whose tests all pass → VERIFYING. `--auto` applies them,
  `--auto -n` applies nothing.
- **`:aggregate`** merges the projects' baselines into the consolidated
  baseline: one row per linked test (Project, Test ID, Description, Issue),
  one column per run (`MMDD_HHMM`). It prints it (`--output`: plain, csv,
  json, md, or `<format>:<file>`) with the changes between each test's last
  two results (regression, fix, new failure). With the new setting
  `issuekit: tests_clone:` it writes `baselines/consolidated_<MMDD_HHMM>.csv`
  and `reports/regression_report.md` into that clone, without committing.
- **`:snapshot`** writes what it fetches: `issues/snapshot_<YYYYMMDD>.json`
  and `tests/snapshot_<YYYYMMDD>.json` (export time, repository, each issue's
  number, title, state, labels, body and dates) into `--output` or the tests
  clone's `snapshots/`. It wrote nothing before. `:import` reads a snapshot
  file.
- **`:show`** shows the issue itself (title, state, labels, assignee, dates,
  description) after the linked tests: its detail view was reachable only in
  nested mode.

### Fixed

- `:sync --auto` reset every issue with a failing linked test to NEW,
  reproduction tests of issues in TESTING included, and read testkit's `X/OK`
  (failing, expected to pass) as a regression.
- `:aggregate` printed the raw source line as an unquoted CSV field and called
  every failing test a regression.
- `:verify` moved an issue to VERIFYING as soon as one project's tests passed,
  although another project's still failed; it now decides after every project.
  A failing project printed only `failed`; it names the failing tests.
- `:testing` and `:verify` set the state as a tag: the old state label stayed
  beside the new one and the issue's other tags were dropped.
  `IssueService.updateIssue` takes a `state`.
- `:validate` printed only the number of errors; it prints them. `:promote`
  and `:validate` give paths relative to the project.
- The scanner skipped `build`, `out`, `dist`, ... at any depth (so
  `test/build/` was never read); they are skipped directly under the project
  only. A stub (`D4-120`) is read as the issue's test still to be written, so
  `:scan --missing-tests` and `:testing`'s stub check find it.
- `--project` never reached `:new`, `:edit`, `:analyze`, `:assign`, `:list` and
  `:export`: tom_build_base's parser files it as the project filter. They read
  it from there. The `--project` options of `:scan`, `:validate` and `:sync`
  could never be given (it is the filter) and are gone.
- `github_auth: token_file:` expands a leading `~`.

## 1.6.1

### Changed — the workspace-only commands need no GitHub token

`:scan`, `:promote` and `:aggregate` read and write only the workspace; like
`:run-tests` without `--github`, they now run without a GitHub token and
without the `issuekit: issue_tracking:` section.

## 1.6.0

### Added — issuekit links tests in every language testkit runs

The traversal commands (`:scan`, `:testing`, `:verify`, `:show`, `:promote`,
`:validate`, `:sync`, `:aggregate`) visit every project testkit runs tests in:
Dart and Flutter, Go, Rust, Python, Java and Kotlin, Scala, JavaScript,
TypeScript, C and C++. They found Dart tests only.

- **Test IDs in every language.** The ID starts a test's name where the
  framework takes free text (`test('D4-42-PAR-7: ...')`, `it(...)`,
  `@DisplayName`, Kotlin backtick names, ScalaTest, Catch2), else it stands in
  a marker comment above the test's declaration (`// test-id: D4-42-PAR-7`
  above `func TestParse`, `# test-id: ...` in Python). The scan walks the whole
  project, not into dependencies, build output, hidden folders or nested
  projects.
- **`:verify` reads testkit's baselines where testkit writes them**,
  `testlog/baseline_*.csv`, else `doc/`. A test's rows are found by its ID, or,
  for a test with a marker, by the name its runner reports (Go subtests, Rust
  module paths, pytest parameters, JUnit `()`, Google Test suites); several
  rows pass only when all pass. `:show`, `:sync` and `:aggregate` read them the
  same way.
- **Project IDs follow the shared rule** of tom_build_base (`projectIdError`):
  2 to 8 upper-case letters and digits, starting with a letter, instead of 2
  to 4.

### Fixed — `:promote`

- `:promote <id> --issue <n>` failed on every call from the command line: the
  option came in as text and was cast to a number.
- It replaced the ID everywhere in the file, so promoting `D4-PAR-1` also
  rewrote `D4-PAR-15`. It now rewrites the ID only on the lines that spell it
  and only as a whole ID.
- `:validate --fix` comments out a line with the language's comment prefix
  (`#` in Python).

## 1.5.1

### Fixed — `:export` writes the format it is asked for

`:export` ignored `--output`: it printed `#n: title` lines in every case, and
nothing for an empty tracker, so `--output=csv:issues.csv` wrote no file. It
now writes CSV, JSON, Markdown or a plain table (number, title, state, labels,
assignee, created, updated, url) to stdout, or with `<format>:<file>` to the
file and says how many entries it wrote. A missing or unknown `--output` is
refused before anything is fetched; `-n` names what it would write.

## 1.5.0

### Changed — `:run-tests` runs the tests locally; `--github` dispatches the workflow

`:run-tests` dispatched `nightly_tests.yml` on the tests repository, where
GitHub Actions is off (the fleet keeps it off on its repositories, with a few
exceptions), so it could only fail. It now runs `testkit :test` over the
workspace (`testkit -R <workspace-root> :test`), as a person starts it, and
needs no GitHub token. `--github` dispatches the workflow (`--workflow`,
default `nightly_tests.yml`; `--ref`, default `main`) after checking the
repository's Actions permission, and refuses with a clear message when Actions
is off. `--wait` now waits: it finds the run the dispatch started, polls it,
and reports its conclusion (a failed run fails the command).

### Fixed — a failing command that visits no projects says why

A command's failure without item results (its message is all it has) ended
the run with exit 1 and no output: the run summary lists items only. It now
prints `Error: <message>`.

## 1.4.6

### Fixed — the commands print what they report

The commands that visit no projects (`:list`, `:show`, `:search`, `:summary`,
`:init`, ...) put their output into the messages of their results, and the
shared run summary prints only skips, failures and a footer: `issuekit :list`
printed "Done. No errors." over a repository with issues. Every executor now
prints the messages of its successful results, in order; an empty `:list` or
`:search` prints `No issues match.`

## 1.4.5

### Fixed — `issuekit help <command>` for a wired nested command

On tom_build_base 2.38.1: `issuekit help <nested command>` prints the help
of a wired nested command, taken from its nested tool, instead of
`Unknown help topic`.

## 1.4.4

### Fixed — `issuekit help <command>` prints the command's help

On tom_build_base 2.38.0: `issuekit help <command>` (also `help :<command>`, an
alias or an unambiguous prefix) prints the same help as
`issuekit :<command> --help` instead of `Unknown help topic`.

## 1.4.3

### Changed — no escape codes in piped output

On tom_build_base 2.37.0: issuekit styles its output only on a terminal. Piped or
redirected output, and any output under `NO_COLOR`, is plain text with the
markdown markers removed; `FORCE_COLOR=1` styles a pipe.

## 1.4.2

### Changed — a one-value option given twice is refused

On tom_build_base 2.36.0: `issuekit -s a -s b` (and any other option that takes
one value, given twice) stops with an error naming the option and both values,
instead of keeping the last value without a word. Several scan roots are
written once, comma-separated: `issuekit -s a,b`.

## 1.4.1

### Fixed — `navigation: exclude` on Windows

On tom_build_base 2.35.2: on Windows issuekit walked the projects
`buildkit_master.yaml` excludes (the forks under `xternal/`, `ai_build/`, ...),
because the path filters compared Windows paths with `/` patterns.

## 1.4.0

### Changed — the project id comes from `buildkit.yaml`

`IssueKitConfig.loadProject` reads `project_id` and `name` from the project's
`buildkit.yaml` (tom_build_base ^2.25.0, the one project file); `tom_project.yaml`
is not read any more. The hand-written YAML parser it used is gone (package:yaml
reads the file). IK-CFG-18, IK-CFG-22.

## 1.3.0

### Changed — configuration in `buildkit_master.yaml`, workspace by its marker

- The workspace is `TOM_WORKSPACE_ROOT` when set, else the nearest directory
  holding `buildkit_master.yaml` (tom_build_base `>=2.23.0`), else the current
  directory (`IssueKitConfig.workspaceRootFor`); before, it was the current
  directory unless the variable was set.
- The workspace settings are read from the `issuekit:` section of
  `buildkit_master.yaml` (`issue_tracking:`, `github_auth:`), with package:yaml.
  `tom_workspace.yaml` is no longer read; it never held an `issue_tracking`
  section, so nothing moves. Tests IK-CFG-17, IK-CFG-20, IK-CFG-21 (renumbered
  in 1.4.0; they were released as IK-CFG-19 and -20, which collided).

## 1.2.0

### Fixed — options written after the command name were ignored (scf13)

tom_build_base's parser routes an option by position: before the command name
into `CliArgs.extraOptions`, after it into that command's own options. Every
executor read only `extraOptions`, so all 27 issuekit options were silently
dropped in the TRAILING position — the form the help and the workspace docs
use. `issuekit :list --state closed` listed every state, and
`issuekit :new "Title" --severity high` filed at the default severity.

All 18 read sites now go through `CliArgs.optionsFor(<command>)`
(tom_build_base >= 2.13.0), which merges both positions with the per-command
value winning, as testkit and buildkit already do.

## 1.1.0

### Fixed — issuekit declared it had no dry-run mode, while implementing one

`NavigationFeatures.dryRun` was false, but every executor checks `args.dryRun`
and returns a preview instead of writing -- seventeen call sites, covered by
tests such as `IK-INT-VAL-5: --fix --dry-run does not modify files`. The
declaration was simply wrong.

That became load-bearing in tom_build_base 2.12.0, which refuses `-n` for a
tool declaring `dryRun: false` and stops advertising the flag in its help. With
the old declaration, issuekit's working dry-run would have been rejected.

Requires tom_build_base >=2.12.0.

## 1.0.0

- Initial version.
