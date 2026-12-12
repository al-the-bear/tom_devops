# Tom Test Kit — Testing Guidelines

## Overview

Tom Test Kit uses standard `dart test` tests. Most validate the parsing, formatting, and model logic that underpins the tracking workflow in-process. The `:test` / `:baseline` suite (`test/tracking/test_command_test.dart`, `TK-TST`) is the exception: it builds real throwaway packages in a temporary directory and runs `dart test` on them, because what it pins — how the commands react to what the runner actually does — cannot be faked faithfully.

## Test Strategy

- **In-process by default** — model, parser, util and command tests run with no external dependencies
- **No file-system access** in model/parser/util tests — use string fixtures
- **File-system tests** (file_helpers) use temporary directories
- **A pre-flight is tested by pointing only IT at a broken world** — TK-TST-17
  resolves its fixture for real, so `dart test` would pass, and passes the
  pre-flight an empty `pubCachePath`. A fixture broken for the runner too would
  have gone green with the pre-flight removed, which is how the first version of
  that test was found to prove nothing
- **Runner behaviour is tested against the real runner** — a case about exit codes, load failures or filters builds a package in `Directory.systemTemp` (never inside the workspace tree, where an ancestor package config hijacks resolution) and runs `BaselineCommand` / `TestCommand` on it. A test file importing a package that does not exist is the way to make a file fail to load. Pin the parsing half of the same behaviour with a `TK-DTP` case over hand-written JSON events, so a failure points at the layer that broke
- **Arrange-Act-Assert** structure in every test
- **One concept per test** — each test validates a single behavior

## Test File Location

Test files mirror the source structure under `test/`:

| Test File | Source File | What It Tests |
| ----------- | ------------ | --------------- |
| `test/model/test_entry_test.dart` | `lib/src/model/test_entry.dart` | TestEntry construction, displayLabel, sortDate |
| `test/model/test_run_test.dart` | `lib/src/model/test_run.dart` | TestRun, TestResult, resultSortPriority, formatResultCell, SortableTestEntry |
| `test/model/tracking_file_test.dart` | `lib/src/model/tracking_file.dart` | TrackingFile round-trip (write → load), addRun, sortedEntries |
| `test/parser/test_description_parser_test.dart` | `lib/src/parser/test_description_parser.dart` | Parsing IDs, dates, expectations from descriptions |
| `test/parser/dart_test_parser_test.dart` | `lib/src/parser/dart_test_parser.dart` | Parsing JSON output from dart test; load failures, `runProblem`, `describeRunnerExit` |
| `test/tracking/test_command_test.dart` | `lib/src/tracking/{test,baseline}_command.dart` | `:test` / `:baseline` against real temporary packages, incl. runs that must not be recorded and the pub-cache pre-flight |
| `test/tui/tui_command_test.dart` | `lib/src/tui/tui_command.dart` | TuiCommandSink event delivery, TuiCommandResult |
| `test/tui/tui_command_registry_test.dart` | `lib/src/tui/tui_command_registry.dart` | Command/module registration, lookup, menu labels |
| `test/tui/tui_output_parser_test.dart` | `lib/src/tui/tui_output_parser.dart` | Protocol and passthrough line parsing |
| `test/util/format_helpers_test.dart` | `lib/src/util/format_helpers.dart` | padTwo, escapeMarkdownCell, baselineTimestamp |
| `test/util/markdown_table_test.dart` | `lib/src/util/markdown_table.dart` | splitTableRow, parseColumnTimestamp, parseResultCell, parseEntryFromLabel |
| `test/util/file_helpers_test.dart` | `lib/src/util/file_helpers.dart` | defaultBaselinePath, findLatestTrackingFile |

## Test ID Convention

Test IDs use the format: `TK-<CATEGORY>-<number>`

- **TK** — Tom Test Kit project prefix
- **CATEGORY** — 2–3 letter category code (see table below)
- **number** — Sequential number; a variant takes a letter segment (`TK-ENT-1-A`, `TK-ENT-1-B`): issuekit reads `TK-ENT-1a` as no test id, and `issuekit :validate` warns about it

Every id is unique in the project, across all test files: `issuekit :validate` reports a second use as `Duplicate <id>`, and an issue linked to the id would match both tests. A category's numbers run on across files; a new file in a category continues after the highest number in use.

- **A group gets its own id**, `TK-<CATEGORY>-G<n>` (`group('TK-PTR-G1: language defaults', ...)`), never the id of a test inside it.
- **A test package a test writes at run time** (its `test('P-1: ...')` in a string) is scanned too; give each such fixture test its own id.

### Categories

| Category | Code | Description |
| ---------- | ------ | ------------- |
| Format helpers | `FMT` | `padTwo`, `escapeMarkdownCell`, `baselineTimestamp` |
| Markdown table | `MDT` | `splitTableRow`, `parseColumnTimestamp`, `parseResultCell`, `parseEntryFromLabel` |
| File helpers | `FIL` | `defaultBaselinePath`, `findLatestTrackingFile` |
| Test entry model | `ENT` | `TestEntry` construction, display, sorting |
| Test run model | `RUN` | `TestRun`, `TestResult`, sort priority, formatting |
| Tracking file | `TRK` | `TrackingFile` round-trip, merge, sort |
| Description parser | `TDP` | `TestDescriptionParser.parse` |
| Dart test parser | `DTP` | `DartTestParser.parseJsonOutput`, `runProblem`, `describeRunnerExit` |
| Test / baseline commands | `TST` | `TestCommand.run`, `BaselineCommand.run` against real packages |
| Test runner | `TRN` | `TestRunner`: `flutter test` / `dart test`, Windows launcher; real Flutter runs |
| TUI command | `TCD` | `TuiCommand`, `TuiCommandSink`, `TuiCommandEvent`, `TuiCommandResult` |
| TUI registry | `TRG` | `TuiCommandRegistry` registration, lookup, menu labels |
| TUI output parser | `TOP` | `TuiProtocolParser`, `PassthroughParser` line parsing |
| TUI adapter | `TAD` | `ExternalToolAdapter` process wrapping |
| TUI app | `TAP` | `TestKitTuiApp` keyboard handling, layout, focus |
| TUI panels | `TPN` | `TuiOutputPanel`, `TuiMenuPanel` state, rendering |

> **Note:** Add new categories as new commands and modules are added to the tool.

### Example Test Names

```dart
test('TK-FMT-1: padTwo should zero-pad single digit', () { ... });
test('TK-MDT-3: parseResultCell should return fail for X/OK cell', () { ... });
test('TK-TDP-2: parse should extract creation date [2026-02-10 08:00]', () { ... });
test('TK-TRK-1: fromBaseline should create tracking file with one run (FAIL)', () { ... });
```

## Running Tests

```bash
# Run all tests
cd tom_test_kit
dart test

# Run a specific test file
dart test test/util/format_helpers_test.dart

# Run tests matching a name pattern
dart test --name "TK-FMT"

# Run with verbose output
dart test -r expanded
```

## Writing New Tests

1. Create the test file mirroring the source path under `test/`
2. Use the `TK-<CATEGORY>-<number>` naming convention
3. Group tests by class or function name
4. Add `(FAIL)` to tests for known limitations
5. Run `dart test` to verify
6. Update this document if adding a new category

### Template

```dart
import 'package:test/test.dart';
import 'package:tom_test_kit/tom_test_kit.dart';

/// Test IDs: TK-XXX-1, TK-XXX-2, ...
void main() {
  group('ClassName', () {
    group('methodName', () {
      test('TK-XXX-1: should do the expected thing', () {
        // Arrange
        final input = ...;

        // Act
        final result = method(input);

        // Assert
        expect(result, equals(expected));
      });
    });
  });
}
```

## Related Documentation

- [Global Unit Test Guidelines](../../../../_agent_guidelines/dart/unit_tests.md) — Unit test structure and patterns
- [Test Tracking Concept](../doc/test_tracking.md) — The tracking workflow this tool implements
