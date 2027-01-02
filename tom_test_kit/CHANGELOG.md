# Changelog

## 1.40.0

### Added

- Test profiles: `process:` services. A process runs in the background
  beside the tests (stopped after them: SIGTERM to it and its children,
  SIGKILL after 5 s) or, with `background: false`, to completion before
  the next service, its non-zero exit failing the run; its `COMPOSE_PROJECT_NAME`
  is the profile's Compose project. Readiness takes `port:` (a port that
  accepts) and `log:` (a line the process printed) beside `http:` and
  `eval:`; a process that exits before it is ready fails with its last
  output (TK-TPF-11, TK-TPF-12).
- Test profiles: `write:` files, written before the services and removed
  after the run, never over an existing file; `tests-in:` runs the tests of
  another folder (TK-TPF-13, TK-TPF-14).
- `examples:` entries: `check: exit`, `timeout:`, `files:` (one item per
  matched file, `{file}` in the command) and `zones:` (one item per time
  zone) (TK-FAM-20).
- `platform:` profiles: `setup:` commands before the command, `reporter:
  json` (each test of the dart test JSON report recorded), a Dockerfile
  given as a file (built with its folder as the context), and `{project}`
  (the project's folder in the container) in `setup:` and `command:`
  (TK-FAM-22).

### Changed

- The services of a profile are started one by one, each waited for before
  the next starts (the readiness of all of them was awaited after all had
  started).
- `all-skipped: fail` also fails each test file whose every test skipped
  while others ran (`every test of <file> skipped`), and each driven file of
  a companion-app run whose every test skipped (TK-TPF-15, TK-FAM-21).
- A profile needs Docker only for an image, a Compose file or a platform:
  processes alone run on a host without it. The profile's `env:` reaches
  docker too (a Compose file's `${SERVER_IMAGE:-...}` reads it).

## 1.39.0

### Changed

- A `platform:` test profile with `closure: true` mounts nothing from this
  machine. The closure is archived here: in each folder the files git does
  not ignore (`git ls-files --cached --others --exclude-standard`, so
  committed build output stays), plus each repository's
  `tom_repository.yaml` and the workspace's `buildkit_master.yaml`. The
  container is created, given the archive as `/packages.tar`, the run's
  folder as `/check` and the `mounts:` with `docker cp`, and started with
  the archive unpacked at `/src` before the command; `/check` is copied
  back after the run and the container removed, passed or failed. On
  Docker for Mac a read through a bind mount costs a round trip per file:
  webwork's Workspace browser check read its 6,712 closure files at about
  two a second, and a container killed while reading the mount could
  wedge Docker's file sharing (TK-FAM-19; build_tom platfcopy1).
  `/check/closure.txt` lists the folders relative to `/src`. A profile
  without `closure` mounts as before.

## 1.38.1

### Changed

- A `platform:` test profile removes the image it built from its
  `dockerfile:` (`testkit-<project>-<profile>`) by its name after the run,
  passed or failed, with `docker rmi` (never `-f`, never a prune; an image a
  container still uses stays). The images no longer pile up between runs
  (0.8-1.7 GB each on mbp); their layers stay in the build cache. An
  `image:` the profile names is not removed (al_the_bear diskcare11).

## 1.38.0

### Added

- A `platform:` test profile fills `{flutter-version}`, this host's Flutter
  version as `flutter --version` reports it, in its `prepare` commands and
  `build-args`, as it fills `{dart-version}`: a Flutter project's image can
  build from the Flutter release the checkout builds with
  (`build-args: {FLUTTER_VERSION: "{flutter-version}"}`). It is read only
  when the profile uses it; without flutter on the PATH such a profile is
  skipped with the reason. TK-FAM-17 (build_tom flutterver1).

## 1.37.2

### Changed

- On tom_aibuild_base ^0.53.0: the lock repair before `:test` and
  `:baseline` also refreshes a lock that records a package taken by path at
  a version its pubspec no longer declares (`pub get`, listed as
  `<name> <old> -> <new> (path)`), so `pub get --enforce-lockfile` keeps
  passing after a release of the path package (build_tom pathlocks2).

## 1.37.1

### Changed

- On tom_aibuild_base ^0.52.0 (was ^0.49.0, which a 0.x caret ends below
  0.50.0): testkit now resolves the same tom_aibuild_base as buildkit; the
  lock repair before `:test` and `:baseline` is unchanged (build_tom
  aib039).

## 1.37.0

### Changed

- On tom_aibuild_base 0.49.0: the lock repair before `:test` and `:baseline`
  also moves a stale `tom_*` resolution whose newer version needs a
  third-party dependency newer than the lock resolves, when nothing outside
  what `pub upgrade --unlock-transitive` frees keeps that dependency (it was
  reported held and left).

## 1.36.0

### Added

- `:test` and `:baseline` repair the tested project's repository's stale
  library locks before they run (tom_aibuild_base's lock repair,
  `pub upgrade --unlock-transitive <the stale tom_* packages>`), once per
  repository and run, with one summary line
  `locks: <n> moved, <m> held in <repository>`. A tracked lock is never moved,
  a stale one is reported with its repair command; offline the step is
  skipped and says so; `--no-lock-repair` turns it off. Requires
  tom_aibuild_base 0.38.0. TK-LRS-1..6.

## 1.35.2

### Added

- `testkit :parity --runner <name>` (repeatable, comma-separated) names the
  runners that must fail in place of the ones the parity table names, for a
  case of a corpus file that more runners read than the table names (the
  DocSpecs-side cases of a file only some runners replay in full); a name the
  `conformance:` section does not declare is refused. Test TK-FAM-16.

## 1.35.1

### Fixed

- A Dart or Flutter project without a `test/` folder no longer runs
  `dart test` / `flutter test`, which failed before reporting anything and
  failed the whole run: the project has no runner of its own, so its families
  (`examples:`, `conformance:`, `golden:`) and testers run alone; with
  neither, testkit says the project has no `test/` folder. Test TK-PTR-15.

## 1.35.0

### Added

- The per-file runner `testkit: each:` (EachFileRunner), for a project whose
  tests are programs run one by one: after `build:`, each entry runs its
  `command:` once for every file its `files:` globs match, or once without
  `files:`, and records one test per run, passed when it exits 0, named by
  `name:` (default `{file}`; `{file}` and `{file-name}` in the command and
  the name). `env:` applies to every run; a glob that matches no file fails
  the run like a failing build. It wins over the `test:` step and the
  language default; beside `runner:`, `command:`, `report:`,
  `report-path:`, `filter:` or `binaries:` it is refused. The schema key is
  tom_aibuild_base 0.37.0's. TK-EF-1..4.
- A custom tester may run programs one by one: `each:` (with `build:` and
  `env:`) instead of `tool:` or `command:`, each run one test after the
  project's own runner, e.g. a package's samples beside its `dart test`.
  TK-EF-5.

## 1.34.0

### Fixed

- `:test --no-update` runs in a project without a tracking file (it records
  nothing, so it needs none; the run is compared with no expectations);
  `--failed` and `--mismatched` still need one. A profile run such as
  `testkit :test --profile guards --no-update` over several packages no longer
  fails in the ones never baselined. TK-TST-22.

## 1.33.0

### Changed

- Each driven file of a companion app runs with a temp folder of its own
  (`TMPDIR`; `TEMP` and `TMP` on Windows), removed when its command ends,
  also when the watchdog stops it: `flutter test` leaves a `flutter_tools`
  folder of some 600 MB in the temp folder per run. TK-FAM-15.

## 1.32.0

### Changed

- A companion-app stage's output is shown on the console as the stage ends
  (it is still kept in `stage_<name>.log`): a header a stage prints, naming
  what the run measures, is seen while the run goes on. TK-FAM-14.

## 1.31.0

### Added

- Companion-app profiles read `drive-report:` (tom_aibuild_base 0.34.0): the
  results of a driven file come from the report file its drive command
  writes (`--file-reporter json:<file>`), so its log keeps the readable
  reporter's output. TK-FAM-14.

## 1.30.0

### Added

- Test profiles take `files:` (the test files, globs expanded, sorted; a
  pattern matching nothing fails the run) and `concurrency:`
  (`--concurrency=<n>`), from tom_aibuild_base 0.33.0.
- Companion-app profiles: `run-id:` and `logs:` place each run's folder;
  `--run-id` sets the id from the command line, so two runs can share one
  folder; `--drive` narrows a run to some of the driven files; the drive
  command may name `{base}`; a file a watchdog stops gets a kill line at the
  end of its log; `drives.json` records every driven file (exit code, kill
  reason, seconds, counts).

### Changed

- On tom_aibuild_base 0.33.0 (was `^0.30.0`).

## 1.29.2

### Changed

- On tom_aibuild_base 0.30 (was `^0.29.0`); SDK minimum ^3.14.0, what its
  lock needs (the rule `locks.sdk`), with the initializing formal the new
  language version asks for (`TuiCommandSink`).

## 1.29.1

### Changed

- On tom_aibuild_base 0.29.0 (was `^0.27.0`, which held it at 0.27.1): its
  lock no longer stays behind the published model, which the frozen-lock
  guard of tom_ai/devops (FL-2) reported.

## 1.29.0

### Added

- The test families (build_tom 04_wst9): `conformance:`, `golden:` and
  `examples:` of `buildkit.yaml` join `:test` and `:baseline` as tests
  (`conformance > <language>`: the runner over the corpus; `golden >
  <language>`: the log byte-identical to the reference writer's or to its
  committed version; `example > <name>`: exit code and expected output,
  placeholders matched); `--family <name>` runs only those (`none`: no
  family). `:parity --file --from --to` flips one expectation of a corpus
  file and requires every runner the parity table names to fail (a skipped
  runner proves nothing); the corpus is restored.
- Test profiles with `memcheck:` (the sanitizer build clean with the same
  output, then `leaks --atExit`, valgrind or LeakSanitizer),
  `companion-app:` (build, start until ready, stages before and after with
  D4rt `skip:` callbacks on the process's one interpreter, each driven file
  under an idle watchdog and a wall-clock limit, every reported test
  recorded) and `platform:` (a Linux container or Windows under Wine: the
  image built, `prepare:` here, the workspace at `/src`, the run's folder at
  `/check`, the path closure in `closure.txt`) run that family instead of
  the project's tests. Family logs in `testlog/families/`. TK-FAM-1..12.

### Changed

- Takes tom_aibuild_base 0.27.0 (the family sections).

## 1.28.0

### Changed

- Takes tom_aibuild_base 0.21.0 (was held on 0.8.x by its `^0.8.2`
  constraint) and tom_build_base 2.77.0: the project walk no longer follows
  directory symlinks. The SDK floor is 3.11.4, as tom_aibuild_base's.

## 1.27.2

### Changed

- Takes tom_aibuild_base 0.8.2 (on tom_todo_model 8).

## 1.27.1

### Changed

- Takes tom_build_base 2.74.0 and tom_aibuild_base 0.8.1.

## 1.27.0

### Added — test profiles with services

- `testkit :test --profile <name>` (and `:baseline`; repeatable) runs a test
  profile of the `test-profiles:` section of `buildkit.yaml` (typed in
  tom_aibuild_base 0.8.0): services from a Docker image (args, ports,
  environment) or a Docker Compose file, each waited for (an HTTP URL, a
  D4rt eval callback, the Compose health checks) within its timeout and
  removed after the tests, also on Ctrl-C or SIGTERM; leftovers of a crashed
  run are removed by the next run of the profile. `env:`, `tags:`,
  `exclude-tags:`, `zones:` (the suite once per time zone, each test
  recorded per zone), `path:` (a narrowed PATH), `needs-token:`,
  `all-skipped: fail` and a `when:` callback (TK-TPF-1..9).
- `--services-keep` leaves the services up and prints how to remove them.
- A profile that cannot run here (no Docker, a missing token, a false
  `when:`) is a named skip: said, recorded as an item `profile:<name>`
  skipped as cannot-run, counted apart from pass and fail, never a failure.
- Docker is found on the PATH or where Docker Desktop and Homebrew install
  it.
- The runners take an environment for the tests (`ProjectTestRunner.run`
  `environment:`).
- Eval callbacks run in the process's one D4rt interpreter
  (`package:tom_aibuild_base/d4rt.dart`).

## 1.26.0

### Added — testkit owns every project's test run

- `buildkit :test` is gone; testkit runs the tests of every language it ran.
  Two built-in fallback templates cover what no other runner reads:
  `npm-test` (`npm test`, installing `node_modules` first when missing) for
  a TypeScript or JavaScript project whose `test` script runs another
  runner, and `make-test` (`make test`) for a C or C++ project whose
  `Makefile` has a `test` target (TK-RT-14, TK-RT-15).
- The report format `exit-code`: the command's exit code is one result,
  named after the command.
- `:test` and `:baseline` write their run in the build tools' one result
  format (tom_build_base's run record, one `test` item per test) to
  `testlog/results/` (`TestRunRecording`, TK-RRC-1..2); testkit's runs are
  recorded with the run recorder like every other tool's.
- A project testkit cannot run says that it has no tests testkit can run,
  naming what it looked for.

## 1.25.0

### Added — custom testers

- `testkit: testers:` in `buildkit.yaml`: external test programs run after
  the project's runner, their tests recorded in the same run and format.
  A tester names a program of the project's `tools:` (compiled AOT by the
  build tools' cache, tom_aibuild_base 0.7.0) or a shell command, and its
  report format (default testkit's line protocol). `CompositeRunner`,
  `TesterSpec`, `mergeTesterResults` (TK-CT-1..4).

## 1.24.0

### Added — the coverage gate

- `:coverage` measures a Dart or Flutter package's line coverage: it runs
  `dart test` / `flutter test` with coverage into `coverage/lcov.info` (or
  reads it with `--no-run`), counts the `lib/` files, leaves out generated
  ones (`*.g.dart`, `*.reflection.dart`, `*.reflection_segment.dart`,
  `*.b.dart`, `*.versioner.dart` by default; more with
  `testkit: coverage: exclude:` in `buildkit.yaml` or `--exclude`), and prints
  the figure per file, lowest first, and for the package.
- A threshold per package (`testkit: coverage: threshold:`, `--threshold`,
  80 % by default): below it the command exits 1 and lists the files below
  it, the most uncovered lines first. Failing tests exit 1 too.
- The last run is recorded in `testlog/coverage.json`: time, figure,
  threshold, verdict, patterns and per-file figures.
- `CoverageSettings`, `CoverageReport`, `parseLcovFiles`, `CoverageCommand`
  in the library.

## 1.23.0

### Added — tests a change is expected to make fail

- A test whose description ends with `(FAIL <change-id>)` (several ids
  comma-separated; tag `expected-fail`) is expected to fail because of that
  change: `:test` and `:baseline` count its failure as green and its pass as
  red, print `Expected to fail by a change: N failing as expected, M passing`
  and name every marked test that passed. The tracking file keeps the change
  ids in the Description column. A plain `(FAIL)` is unchanged.
- `:expected-fail` (alias `:xfail`) lists the marked tests per change and the
  archived changes (`test/archived/<change-id>/`), and reports a marked test
  without the tag, an undeclared tag and a marked archived test;
  `--archived <id>` checks a change's inversion: no test marked with it, its
  archive holds tests, and they pass.

## 1.22.1

### Fixed

- `:mutations --list` lists the mutations instead of starting the
  framework's list mode, and `:trim` / `:reset` read their `--force` in
  either position (`CliArgs.flagFor`) (tom_build_base 2.63.0, build_tom
  optcoll1; TK-CLI-3, 5).

## 1.22.0

### Changed — testkit accepts exactly the options its help lists

- On tom_build_base 2.61.0 (build_tom unkopt1) an option testkit does not
  support stops the run with a usage error naming the closest option.
  `:trim` declares the `--force` it reads (skip the confirmation), and
  `--tui` written after a command (`testkit :test --tui`) now opens the TUI:
  a tool's own global option after a command is the tool's (TK-CLI-3, 4).

## 1.21.2

### Fixed

- Paths, command lines and the test run's own output lines are printed as
  written (tom_build_base 2.59.0, `consoleLiteral`): `__tests__`, `*` and
  `~` in them were read as console markdown and changed. testkit's tables
  go to stdout unrendered, as before.

## 1.21.1

### Fixed

- The test-id parser reads the letters of an issue id's date code
  (`äñößü`, `ÄÖÜ`, `Œœ`): `TC-alßkŒœ-PAR-7: ...` gives the id
  `TC-alßkŒœ-PAR-7`; before, Dart's ASCII-only `\w` left such a name without
  an id.

## 1.21.0

### Changed

- Takes tom_build_base 2.46.0: a folder holding `tom_skip.yaml` is left out
  even when it holds a `buildkit_master.yaml`, so a traversal from above no
  longer reaches the build tools' workspace clone.

## 1.20.0

### Changed

- Takes tom_build_base 2.45.0 (`-w` with direct commands; testkit declares
  no `-w`, so nothing changes in its runs).

## 1.19.0

### Changed

- Takes tom_build_base 2.44.0: a project built by Ceedling alone
  (`project.yml`, `src/`, `test/`) is a C project, so the `ceedling`
  template runs it without a make or CMake file beside it.

## 1.18.0

### Added — the common C and C++ test runners

- Build systems that run the tests: `bazel` (`bazel-testlogs/**/test.xml`),
  `meson` (`testlog.junit.xml`), `ceedling` (its JUnit plugin), `ctest`
  (`--output-junit`, `-R` filter) and `ctest-gtest` (every GoogleTest
  program under CTest writes its own report).
- The test programs of a make project, by framework: `gtest`
  (`--gtest_filter`), `catch2`, `doctest` (both selecting test cases),
  `boost-test`, `cppunit`, `cmocka`, `check`, `unity` and `libtap`.
- Template keys `binaries:` (the command runs once per test program, with
  `{binary}`, `{binary-name}` and a report of its own), `build:` (run first;
  a failing build runs no test) and `env:`; the `testkit:` section takes
  them too.
- `{report-dir}`: an empty folder for the run's reports.
- Reports `cppunit` (CppUnit's `XmlOutputter`, from the file or the output),
  `check` (Check's XML log) and `unity` (Unity's output).
- Takes tom_build_base 2.43.0: Meson and Bazel projects are C / C++
  projects.

### Changed

- A JUnit test case whose classname repeats its name (CTest) is not grouped
  by it.

## 1.17.0

### Added — the other Go and Rust runners

- New built-in templates:
  - `ginkgo`: every suite into one JUnit report (`--keep-going`); it selects
    no single specs, as ginkgo reports the specs `--focus` leaves out as
    skipped.
  - `gotestsum`: its JUnit report, with go test's `-run` filter.
  - `cargo-nextest`: a JUnit report through the `testkit` profile of a
    bundled tool config (`{script:nextest-testkit}`), `-- --exact` filter.
  - `cargo-test-json`: libtest's JSON events on a nightly toolchain.
- `report: libtest-json` reads libtest's JSON events, also nextest's
  `--message-format libtest-json`.
- `{go-tool:<name>}`: `go tool <name>` when `go.mod` declares the tool, else
  `<name>`. `{cargo-workspace}`: `--workspace` for a Cargo workspace.

### Changed

- `cargo-test` runs every member of a Cargo workspace whose root is a
  package (`--workspace`).
- In a Cargo workspace, binaries of several crates that cargo names alike
  (`unittests src/lib.rs`) are grouped apart: `unittests src/lib.rs
  (alpha)`. A single crate keeps its groups.

## 1.16.0

### Added — the common JVM runners

- Multi-module builds record every module's tests: the report paths are
  globs over the whole tree, and a failing test no longer stops the build.
- New built-in templates:
  - `maven-verify`: `mvn verify` for a project that uses the failsafe
    plugin, reading surefire's and failsafe's reports.
  - `sbt2` and `sbt`: Scala (sbt 2 runs `testFull`).
  - `junit-console` and `testng`: a project javac builds, with the JUnit
    Platform Console Standalone or TestNG in `lib/`.
- `report: testng` reads TestNG's own `testng-results.xml`.
- `{gradle}` in a command is the nearest Gradle wrapper, else `gradle`.
- `{script:gradle-testkit}`: an init script that runs every `Test` task of
  every subproject (`test`, `integrationTest`, ...).
- The `scala` nature (tom_build_base 2.42.0): testkit visits sbt projects.

### Changed

- `maven` runs `mvn -B test -Dmaven.test.failure.ignore=true` and selects
  tests with `-Dtest=Class#method`.
- `gradle` runs every test task through the init script and selects tests
  with `-Ptestkit.tests`; it applies to a Java or Kotlin project with a
  Gradle build or settings file and replaces `gradle-wrapper`.

## 1.15.0

### Added — the common Python runners, in the project's environment

- `{python}` in a runner command is the project's own Python: `uv run python`
  (`uv.lock`), `poetry run python` (`poetry.lock`), `pipenv run python`
  (`Pipfile.lock`), a virtual environment in `.venv` / `venv` / `env`, else
  `python3`. A dry run shows it filled in.
- New built-in templates:
  - `unittest`: a Python project without pytest records every test case
    through testkit's own unittest runner (standard library only), with
    `-k` per test.
  - `nose2`: its JUnit plugin, selecting tests by dotted name.
  - `tox` and `nox`: they hand `--junitxml` to the inner pytest.
  - `pytest-doctest` and `unittest-doctest`: picked by name.
- `{script:<name>}` hands a command a script testkit bundles: `unittest`, and
  `jasmine-junit` (the jasmine template no longer writes its module with
  `printf`).
- Template keys:
  - `applies: any:` (one of several condition sets);
  - `contains:` takes a glob as the file;
  - `filter: qualify:` (the name with its group, for runners that select by
    qualified name).

### Changed

- `pytest` runs `{python} -m pytest -q --continue-on-collection-errors` and
  applies only to a project pytest marks (`conftest.py`, `pytest.ini`,
  pytest in `pyproject.toml` / `Pipfile` / `requirements*.txt`, ...). Any
  other Python project runs `unittest`. A test module that does not import
  no longer stops the session.

## 1.14.0

### Added — the common JavaScript / TypeScript runners

Built-in runner templates, each picked from the project's `package.json`, in
this order:

| Template | Picked by | Selects by name |
| --- | --- | --- |
| `npm-test-jest` | the `test` script runs jest | `-t` |
| `jest` | jest, for TypeScript through ts-jest or babel too | `-t` |
| `vitest` | vitest; JUnit report | `-t`, by the title after `math >` and a space |
| `mocha` | mocha; read with the new `mocha-json` report | `--grep` |
| `ava` | ava; TAP on its output | `--match` per test |
| `jasmine` | jasmine-reporters; JUnit through jasmine's `--reporter`, no helper file needed | no |
| `node-tsx` | a TypeScript project with tsx; node's runner | `--test-name-pattern` |
| `node-ts-node` | a TypeScript project with ts-node; node's runner | `--test-name-pattern` |

- **jasmine selects no single tests:** jasmine-reporters writes the specs
  `--filter` excludes as passing testcases.
- **Template keys:** a `filter:` takes `each:` (arguments repeated per name)
  and `tail:` (keep the part after a separator); `applies:` takes `scripts:`
  (a `package.json` script matching a pattern).
- **New API:** `ReportFormat.mochaJson`, `parseMochaJson`,
  `packageJsonScripts`.
- **Checked live:** every template ran on mbp against the runner's current
  release, `:baseline` and `:test --failed`.

## 1.13.0

### Added — TAP reports

`report: tap` reads TAP (Test Anything Protocol, versions 12 to 14):
`node --test --test-reporter=tap`, bats, ava, prove, tape, libtap.

- Read from the report file when the command wrote one, else from its output.
- Each test point is one result.
- `# SKIP` skips, also on `not ok`; a failing `# TODO` is an expected failure,
  recorded as skipped.
- Subtests are grouped by the suite that closes them.
- YAML blocks are skipped.
- `Bail out!` and a plan that does not match its test points make the run
  incomplete.
- New API: `ReportFormat.tap`, `parseTapOutput`.

### Fixed

- `testkit --help` described the runners as language defaults; it names the
  runner templates (1.12.0) and the `tap` report.

## 1.12.0

### Added — test-runner templates

A runner is a named template: its command (with `{report}`), its report
format and path, how it selects tests by name (`filter:`) and when it applies
(`applies:` by nature, files, file contents or a `package.json` dependency).

- The language defaults are built-in templates: `jest`, `node-test`,
  `pytest`, `maven`, `gradle-wrapper`, `gradle`, `go-test`, `cargo-test`,
  tried in that order.
- The workspace adds or changes templates under `testkit: runners:` in
  `buildkit_master.yaml`, a project under `testkit: runners:` in its
  `buildkit.yaml`; they are tried before the built-ins, and a template named
  like one further down replaces it in its place and keeps the keys it leaves
  out.
- A project picks one with `testkit: runner: <name>`; the section's
  `command:`, `report:`, `report-path:` and `filter:` change it.
- `--failed` / `--mismatched` select tests by name with every template that
  declares a `filter:` (the built-ins jest, node-test, pytest, go-test and
  cargo-test do), no longer only with `dart test`.
- `--dry-run` names the template and where it is defined
  (`[runner pytest-uv, buildkit_master.yaml]`).
- New API: `RunnerTemplate`, `NameFilter`, `AppliesWhen`, `RunnerTemplates`,
  `builtInRunnerTemplates`; `ProjectTestRunner.selectionName` /
  `selectArgs`.

### Changed

- Maven is detected by a `pom.xml` in the project (the `maven` template),
  Gradle with a wrapper by a `gradlew`, as the nature detector itself does.
- A TypeScript project without jest that also has another language now gets
  that language's template instead of the TypeScript message.

## 1.11.6

### Fixed — a `testkit:` section of only defines

testkit reads its section of `buildkit.yaml` through tom_build_base 2.39.1's
`TomBuildConfig.readToolSection`, which leaves the section's `defines:` /
`<MODE>-defines:` out: a section holding only defines no longer stops the tests
with `needs a command:`, and defines beside `command:` are ignored by testkit.

## 1.11.5

### Fixed — `testkit help <command>` for a wired nested command

On tom_build_base 2.38.1: `testkit help <nested command>` prints the help
of a wired nested command, taken from its nested tool, instead of
`Unknown help topic`.

## 1.11.4

### Fixed — `testkit help <command>` prints the command's help

On tom_build_base 2.38.0: `testkit help <command>` (also `help :<command>`, an
alias or an unambiguous prefix) prints the same help as
`testkit :<command> --help` instead of `Unknown help topic`.

## 1.11.3

### Changed — no escape codes in piped output

On tom_build_base 2.37.0: testkit styles its output only on a terminal. Piped or
redirected output, and any output under `NO_COLOR`, is plain text with the
markdown markers removed; `FORCE_COLOR=1` styles a pipe.

## 1.11.2

### Changed — a one-value option given twice is refused

On tom_build_base 2.36.0: `testkit -s a -s b` (and any other option that takes
one value, given twice) stops with an error naming the option and both values,
instead of keeping the last value without a word. Several scan roots are
written once, comma-separated: `testkit -s a,b`.

## 1.11.1

### Fixed — `navigation: exclude` on Windows

On tom_build_base 2.35.2: on Windows testkit walked the projects
`buildkit_master.yaml` excludes (the forks under `xternal/`, `ai_build/`, ...),
because the path filters compared Windows paths with `/` patterns.

## 1.11.0

### Added — `:report`, one table over every project

`testkit -s . -r :report` reads each visited project's `testlog/` and prints
one table: project, state (green / failing / regressed / not measured), last
run, passed / failed / skipped, regressions against the baseline, flaky tests
and line coverage, with a line counting the projects per state. A project
without tracking data is listed as not measured, never as clean. `--output
<file>.md|.json` (or `md:` / `json:`) also writes it; a file inside a `doc/`
folder is refused. Nothing runs and nothing is written into the projects.
Needs tom_build_base 2.31.0 (`CommandExecutor.afterTraversal`). TK-REP-1..6;
doc/test_tracking.md, :report.

## 1.10.0

### Added — `--coverage` on `:baseline` and `:test`

The run's line coverage: `dart test --coverage-path=coverage/lcov.info`
(package:test 1.27.0 or later; an older one is named and the tests run without
coverage) or `flutter test --coverage --coverage-path=coverage/lcov.info`.
The lcov report is `coverage/lcov.info` in the project (a note when git would
track it); the covered / coverable lines are printed and kept in the run's
column header as `cov:<covered>/<coverable>` (a testkit before 1.10.0 reads it
as part of the comment). `:status` shows the latest measured coverage and the
baseline's, `:runs` a *Line coverage* column, `:history` a *Line coverage*
row. Per project and in workspace mode. TK-COV-1..6;
doc/test_tracking.md, Line Coverage.

## 1.9.2

### Fixed — a test that writes without a trailing newline no longer loses the next result

A test that writes to stdout without a newline (an ESC `[K` erase, a progress
line rewritten after a `\r`) puts that text in front of `dart test`'s next JSON
event on the same line. testkit skipped every line that was not JSON as a
whole, so that event, often the test's own `testDone`, was lost and the
passing test was recorded as `--`. The line is now read from the first `{"`
from which the rest decodes (`decodeJsonEventLine`), in the parser and in the
TUI's baseline and test commands. TK-DTP-26, and TK-DTP-28 on output recorded
from a fixture package. Same-named tests (in two groups, or in two files
without a group) were already told apart in 1.9.0; TK-DTP-27 covers the files
case.

## 1.9.1

### Changed — on tom_build_base 2.27.0 and utopia_tui 2.0

- `tom_build_base: ^2.27.0`: testkit's output piped into something that stops
  reading (`testkit --version | head -1`) ends quietly instead of with an
  uncaught broken-pipe error.
- `utopia_tui: ^2.0.0`: tom_build_base 2.27.0 depends on `tom_dcli`, whose
  `dart_console` ^5.1 the 1.x TUI library (`dart_console` ^4) could not share;
  2.0 has no dependencies. The output panel paints its progress bar with
  `TuiProgressBar.paintSurface` (`TuiProgressBarView` is gone).

## 1.9.0

### Added — baselines for every language testkit can run

testkit runs and tracks the tests of Go, Rust, Python, Java, JavaScript,
TypeScript, C and C++ projects as well as Dart and Flutter packages. A
project's runner (`ProjectTestRunner`) is, in this order: a `testkit:`
section of its `buildkit.yaml` (`command:`, `report:`, `report-path:`), `dart
test` / `flutter test` for a Dart project, the `buildkit.yaml` `test:` step as
a script writing testkit's line protocol (one JSON object per test) to the
file `$TESTKIT_REPORT` names, or the language's runner: `go test -json ./...`,
`cargo test --no-fail-fast`, pytest `--junitxml`, Maven / Gradle surefire
reports, jest `--json`, `node --test` with the JUnit reporter. Readers for the
line protocol, go-json, libtest text, JUnit XML and jest JSON turn each into
result rows; a name reported in two groups is qualified by its group, a Go
package whose build failed and a jest file that did not run are load
failures. `{report}` in a command is the report file, kept as
`testlog/last_testrun_report.*`; the runner's output is
`testlog/last_testrun.txt`. `:baseline`, `:test`, `:runs`, `:status`,
`:basediff`, `:lastdiff`, `:diff`, `:history`, `:flaky`, `:trim` and `:reset`
work on every such nature; `--failed` / `--mismatched` run every test of a
runner other than `dart test`, which alone selects by name. A run whose
command exits with an error although no reported test failed is incomplete
(no baseline is written). Proven on the 18 SOM runtime packages. Tests
TK-RPT-1..9, TK-RCL-1..4, TK-PTR-1..13 on recorded reports. `glob`, `xml`
added.

### Changed

- `DartTestResults` is `TestRunResults` (`lib/src/model/test_run_results.dart`),
  its `rawJsonLines` `rawOutput` with `rawOutputName`; `saveLastTestRunJson`
  is `saveLastTestRunOutput`.
- `dart test` results go through the same collector: two tests of the same
  name in different groups were one tracking-file row (the key is the name
  without its groups) and overwrote each other; each is now keyed
  `<group> > <name>` (TK-DTP-25). tom_som_dart_runtime: 962 rows, was 941.
  Those tests show once as absent under their old key.
- A test name is read as `ID: description` only when spelled so: `a::b` and
  `case:x` keep their colon in the description (they did not survive a
  tracking file's round trip before).

## 1.8.0

### Added — `:fuzz` measures the coverage of a target's libraries

Each target of a campaign now runs in a process of its own. A target that
names coverage libraries (tom_fuzz 0.2.0, `FuzzCampaignTarget(coverage:
[...])`, read with `--describe`) runs under the VM service, paused on exit;
testkit collects their line coverage with package:coverage, prints it in place
of the campaign's `not measured`, and writes `coveredLines` /
`coverableLines` into the report. Worker-isolate hits count, killed workers
included. `--no-coverage` turns it off; a campaign on an older tom_fuzz runs
whole without coverage; a `--target` no campaign has fails the run; a failed
collection stops the paused campaign instead of waiting on it. Tests
TK-FUZ-5..8. `tom_fuzz: ^0.2.0`, `coverage: ^1.16.0`.

## 1.7.0

### Added — `:mutations`, the catalogued mutation sweep

The tom_core_server mutation sweep, made generic: a package's
`tool/mutations.yaml` (same line grammar; the 199 entries of tom_core_server's
catalogue read identically) is checked for drift before anything runs, the
named tests run once unmutated (a red baseline aborts), and each mutation is
applied, run (`flutter test` for a Flutter package) under a time bound that
kills the whole process tree, and restored whatever happens, signals
included. Verdicts killed, killed (hung), survived, invalid (the mutant does
not compile) and skipped (a `requires:` precondition from
`tool/mutation_requirements.yaml` — tcp, env, file or command — is not met).
Report in `testlog/mutations_<MMDD_HHMM>.json` / `.md`, survivors listed with
their behaviour, `--min-killed <percent>` gate, `--list`, module selection,
and an exit code of surviving + invalid (tom_build_base 2.22's per-item exit
code). Tests TK-MUT-1..9. `tom_build_base: >=2.22.1` (repeated `--module` /
`--target` options now reach the command whole).

## 1.6.0

### Added — `:fuzz`, the long fuzz campaign

Runs a package's fuzz campaigns (`fuzz/*_fuzz.dart`, each calling
[tom_fuzz](https://pub.dev/packages/tom_fuzz)'s `fuzzMain`) by iterations or
wall time, with a seed, target and campaign selection and per-input bounds;
reads each campaign's JSON report through tom_fuzz's `FuzzReport`, prints the
totals, writes the combined report with `--report`, and exits 1 when a target
failed or a campaign ended without a report. A package without a campaign is
skipped by name. Documented in `doc/test_tracking.md`; tests TK-FUZ-1..4.
`tom_fuzz: ^0.1.1`.

## 1.5.0

### Changed — one runner choice for every launch, from tom_build_base

`:baseline` and `:test` already ran `flutter test` for a Flutter package, but
the TUI's Test and Baseline commands still launched `dart test`, which cannot
resolve `package:flutter`. All four now launch through `TestRunner`: `flutter
test` for a Flutter package, `dart test` otherwise, through the shell on
Windows for `flutter.bat` as for `dart.bat`. The TUI's phase and exit
messages name the runner. The Flutter check is tom_build_base's
`isFlutterPackage` (2.20.0), the rule its nature detector uses; testkit's own
copy (`package_detection.dart`, `isFlutterPackage` /
`pubspecDeclaresFlutterSdk` exported from `tom_test_kit`) is removed and so is
`DartTestParser.runInShellForHost`. Tests TK-TRN-1..7, two of them running a
real Flutter package. `tom_build_base: >=2.20.0`.

## 1.4.0

### Changed — `:test` and `:baseline` exit 1 when a test failed

A run with a failing test exited 0 (`Done. No errors.`), so a script could not
tell a red suite from a green one by the exit code; only a run that could not
start exited 1. Both commands now exit 1 when any test failed, the convention
`dart test` follows, and name the count on stderr (`[<project>] 1 test
failed.`). The results are still recorded: `:test` appends its column and
`:baseline` writes its file before failing. A test expected to fail (`(FAIL)`)
counts as failed too. An all-green run exits 0, as does a `--failed` /
`--mismatched` run with nothing to re-run.

The help (`:test` / `:baseline` descriptions, an Exit Code footer) and
`doc/test_tracking.md` state it; TK-TST-19..21 and TK-EXIT-1/2 (the real
executable) pin it. TK-TST-3/4/5/7, which ran suites with failing tests and
expected success, now expect the failure.

## 1.3.0

### Fixed — an option written after the command name is no longer ignored

Every testkit option is declared on its commands, so writing one after the
command name — the form `CLAUDE.md` documents (`testkit :test
--test-args="..."`) and testkit's own help prints (`testkit :baseline
--test-args="--tags e2e"`) — routed it into `commandArgs`, which no executor
read. `testkit :baseline --test-args="--name nomatch"` ran the WHOLE suite and
reported on tests the caller never asked about; `-c label` lost the label.
Placed before the command, both worked. So the documented form was the broken
one, and the regression gate reported a false green.

The four option helpers now take the resolved options rather than `CliArgs`,
and each executor resolves its own command's options once with
`CliArgs.optionsFor` (tom_build_base 2.13.0), which merges both positions with
the per-command value winning.

Verified end to end: `testkit :baseline --test-args="--name zzz_nomatch"` now
launches `dart test --reporter json --name zzz_nomatch` and exits 79 having
selected no test, and `:baseline -c label` reaches the CSV column header.

The same defect made `testkit :test --baseline` refuse with the very message
that recommends it ("No tracking file found. Run :baseline first, or use
--baseline to create one."). It now creates the baseline and reports the run.
`test/v2/test_baseline_flag_test.dart` parses real command lines through the
tool definition and drives the executor, in both option positions — the seam
no earlier test crossed, since each called `TestCommand.run` with
`createBaseline` already set.

Requires tom_build_base >=2.13.0.

## 1.2.0

### Fixed — testkit declared it had no dry-run mode, while implementing one

`NavigationFeatures.dryRun` was false, but the baseline, test, trim and reset
executors each return a `[DRY RUN] Would ...` preview instead of writing. The
declaration was wrong.

That became load-bearing in tom_build_base 2.12.0, which refuses `-n` for a
tool declaring `dryRun: false`. With the old declaration, `testkit -n :test`
would have been rejected instead of reporting what it would do.

Requires tom_build_base >=2.12.0.

## 1.1.2

- **A locked package the pub cache cannot supply now stops the run and names
  it** (scd8_aicx). It is not a resolution error: the lock is satisfiable, so
  `dart pub get` reports success, and the failure arrives later as `Error:
  Undefined name '<Symbol>'` at every use site — which points at the file using
  the symbol and reads as an API renamed upstream. `:test` and `:baseline` now
  stat every hosted lock entry before launching the runner
  (`PubCacheIntegrity`, tom_build_base 2.9.0) and stop with the package, the
  path the cache should hold it at, and the repair.
  - `tom_build_base` floor raised to `>=2.9.0`.
  - `BaselineCommand.run` / `TestCommand.run` take `pubCachePath`, so a test
    can point the pre-flight at its own cache.

## 1.1.1

- **A run that measured nothing is no longer a green run** (scd7_aicx).
  `dart test` reports a test file it cannot load — an import that does not
  resolve, a compile error — as a pseudo-test `loading <file>` with result
  `error`, and exits 1, the same code as a run whose tests merely failed.
  The parser discarded those events, so a package whose every test file failed
  to load produced `Tests: 0 (0 passed, 0 failed)`, `:baseline ok`, exit 0 and
  an empty baseline CSV that the next run then diffed against. A file that
  failed to load alongside others vanished the same way.
  - `DartTestParser.parseJsonOutput` records each failed load as a
    `LoadFailure` (file and error text); `DartTestResults` carries it with the
    runner's `exitCode` and exposes `runProblem`, non-null for a run in which
    no test ran or a file failed to load.
  - `:baseline` writes no CSV for such a run, prints why and fails.
  - `:test` records no column for a run in which no test ran; for a partial
    load failure it records the tests that ran, then fails naming the file.
  - A runner that exits before reporting results (a dependency that does not
    resolve, exit 65; no test selected, exit 79) is reported with its exit code
    and the text it printed on stdout as well as stderr, once per line —
    previously only stderr, where exit 79 prints nothing.
  - Failing tests remain results: they are recorded and do not change the exit
    code.

## 1.1.0

- Add Flutter-package support: `:baseline` / `:test` now detect a Flutter
  package (Flutter SDK dependency in `pubspec.yaml`) and run
  `flutter test --reporter json` instead of `dart test --reporter json`. Both
  runners emit the identical package:test JSON protocol, so tracking is
  unchanged. Non-Flutter packages keep using `dart test`.
- `DartTestParser.buildLaunchError` now takes the executable name so launch
  errors name `flutter` vs `dart` (and `flutter.bat` vs `dart.bat` on Windows).

## 1.0.0

- Initial version.
