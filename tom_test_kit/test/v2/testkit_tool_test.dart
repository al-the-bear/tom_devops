/// Unit tests for testkit tool definition.
///
/// Tests that the CLI tool definition is correctly structured,
/// and that gated built-in commands are not statically registered.
@TestOn('vm')
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_kit/src/v2/testkit_tool.dart';

void main() {
  group('TK-CLI-G1: Tool Definition [2026-01-01]', () {
    test('TK-CLI-1: Tool has correct name and mode', () {
      expect(testkitTool.name, 'testkit');
      expect(testkitTool.version, isNotEmpty);
    });

    test('TK-CLI-2: Tool has expected commands', () {
      final commandNames = testkitTool.commands.map((c) => c.name).toSet();
      // Core tracking commands
      expect(commandNames, contains('baseline'));
      expect(commandNames, contains('test'));
    });
  });

  group('TK-CLI-G2: Feature Gating [2026-01-01]', () {
    test('TK-CLI-NEG01: Tool definition does not register macro/define '
        'commands in static commands list', () {
      // :macro, :macros, :unmacro, :define, :defines, :undefine are built-in
      // commands handled exclusively by ToolRunner built-ins and gated behind
      // eligibility checks. They must NOT appear in the static tool definition
      // commands list for any tool that doesn't use pipeline/define features.
      final commandNames = testkitTool.commands.map((c) => c.name).toSet();

      for (final gatedCmd in [
        'macro',
        'macros',
        'unmacro',
        'define',
        'defines',
        'undefine',
      ]) {
        expect(
          commandNames,
          isNot(contains(gatedCmd)),
          reason:
              ':$gatedCmd should not be in the static commands list — '
              'it is a ToolRunner built-in gated by eligibility',
        );
      }
    });
  });
  group('TK-CLI-G3: Declared options (build_tom unkopt1) [2026-12-12]', () {
    CliArgs parse(List<String> args) =>
        CliArgParser(toolDefinition: testkitTool).parse(args);

    test('TK-CLI-3: :trim declares the --force it reads; an unknown option is '
        'refused', () {
      final trim = parse([':trim', '3', '--force']);
      expect(trim.argumentErrors, isEmpty);
      // The command's own --force (tom_build_base 2.63.0), read with flagFor
      // like one written before the command.
      expect(trim.flagFor('trim', 'force'), isTrue);
      expect(parse(['--force', ':trim', '3']).flagFor('trim', 'force'), isTrue);
      expect(parse([':trim', '3', '--forse']).argumentErrors, [
        contains('Did you mean `--force`?'),
      ]);
    });

    test('TK-CLI-5: :mutations --list is the command\'s own listing, not '
        'the framework\'s list mode (build_tom optcoll1)', () {
      final args = parse([':mutations', '--list']);
      expect(args.argumentErrors, isEmpty);
      expect(args.optionsFor('mutations')['list'], isTrue);
      expect(args.listOnly, isFalse);
    });

    test('TK-CLI-4: --tui after a command is the tool\'s option', () {
      final args = parse([':test', '--tui']);
      expect(args.argumentErrors, isEmpty);
      expect(args.extraOptions['tui'], isTrue);
    });
  });
}
