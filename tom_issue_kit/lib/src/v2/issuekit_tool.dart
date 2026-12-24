/// Tom Issue Kit v2 — Issue tracking tool using tom_build_base v2.
///
/// This file defines the issuekit tool using the v2 CLI framework.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../version.versioner.dart';

/// The natures the traversal commands (`:scan`, `:testing`, `:verify`,
/// `:show`, `:promote`, `:validate`, `:sync`, `:aggregate`) visit: the
/// projects testkit runs tests in (testkit's `testedNatures`). Kotlin builds
/// with Gradle or Maven, so it is a [JavaFolder]; Flutter is a
/// [DartProjectFolder].
const testedNatures = <Type>{
  DartProjectFolder,
  GoFolder,
  RustFolder,
  ScalaFolder,
  PythonFolder,
  JavaFolder,
  JavaScriptFolder,
  TypeScriptFolder,
  CFolder,
  CppFolder,
};

// =============================================================================
// Common Options
// =============================================================================

/// Output format options for commands that support multiple output formats.
const outputOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'Output format: plain (default), csv, json, md, '
        'or <format>:<filename>',
    valueName: 'format',
  ),
];

/// Traversal options for workspace scanning commands.
const traversalOptions = <OptionDefinition>[...outputOptions];

// =============================================================================
// Issue Management Command Options
// =============================================================================

const _byOption = OptionDefinition.option(
  name: 'by',
  description:
      'Who makes the move: user (default), agent or tool; checked against '
      'the issue flow (_ai/processes/issue/issue.flow.yaml)',
  valueName: 'actor',
);

const _noteOption = OptionDefinition.option(
  name: 'note',
  description: 'A note, written as a line into the issue\'s notes',
  valueName: 'text',
);

const _questOption = OptionDefinition.option(
  name: 'quest',
  description: 'The quest (its folder under _ai/quests/)',
  valueName: 'quest',
);

const _issueFieldOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'severity',
    description: 'Severity: critical, high, normal (default), low',
    valueName: 'level',
  ),
  OptionDefinition.option(
    name: 'context',
    description: 'Where/how the problem was discovered',
    valueName: 'text',
  ),
  OptionDefinition.option(
    name: 'expected',
    description: 'Expected behavior',
    valueName: 'text',
  ),
  OptionDefinition.option(
    name: 'symptom',
    description: 'The issue\'s text: what happens (its description)',
    valueName: 'text',
  ),
  OptionDefinition.option(
    name: 'tags',
    description: 'Comma-separated tags',
    valueName: 't1,t2,...',
  ),
  OptionDefinition.option(
    name: 'labels',
    description: 'Comma-separated labels (mirrored to a GitHub report)',
    valueName: 'l1,l2,...',
  ),
];

/// Options for :new command.
const newOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.option(
    name: 'product',
    description:
        'The quest\'s product the issue belongs to (default: the quest\'s '
        'own issues)',
    valueName: 'product',
  ),
  ..._issueFieldOptions,
  OptionDefinition.option(
    name: 'reporter',
    description: 'Reporter name (default: \$USER)',
    valueName: 'name',
  ),
  _byOption,
];

/// Options for :edit command.
const editOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'title',
    description: 'Update issue title',
    valueName: 'text',
  ),
  ..._issueFieldOptions,
];

/// Options for :analyze command.
const analyzeOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'root-cause',
    description: 'Explanation of the root cause',
    valueName: 'text',
  ),
  OptionDefinition.option(
    name: 'project',
    description:
        'Identified target project (its project_id, name or folder name; '
        'adds its test entry and moves on to assigned)',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'module',
    description: 'Identified target module within the project',
    valueName: 'name',
  ),
  _noteOption,
  _byOption,
];

/// Options for :assign command.
const assignOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'project',
    description:
        'Target project (its project_id, name or folder name; required)',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'module',
    description: 'Target module within the project',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'spec-sections',
    description:
        'The specification sections the project\'s tests of the issue are '
        'derived from (added to the entry)',
    valueName: 's1,s2',
  ),
  _noteOption,
  _byOption,
];

/// Options of a flow transition (:testing, :verify, :close, :reopen,
/// :block, :wontfix, :status).
const transitionOptions = <OptionDefinition>[_noteOption, _byOption];

/// Options for :resolve command.
const resolveOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'fix',
    description: 'Short description of the fix applied (its resolution)',
    valueName: 'text',
  ),
  _noteOption,
  _byOption,
];

/// Options for :duplicate command.
const duplicateOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'of',
    description: 'The issue it duplicates (required)',
    valueName: 'issue id',
  ),
  _noteOption,
  _byOption,
];

/// Options for :status command.
const statusOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'of',
    description: 'With duplicate: the issue it duplicates',
    valueName: 'issue id',
  ),
  _noteOption,
  _byOption,
];

/// Options for :archive command.
const archiveOptions = <OptionDefinition>[_questOption];

/// Options for :move-issue command.
const moveIssueOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'product',
    description: 'The product whose file it moves to',
    valueName: 'product',
  ),
  OptionDefinition.flag(
    name: 'own',
    description: 'Move it to the quest\'s own issues',
  ),
];

/// Options for :incoming command.
const incomingOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.option(
    name: 'output',
    description: 'Output format: plain, csv, json, md, or <format>:<file>',
    valueName: 'format',
  ),
];

/// Options for :accept command.
const acceptOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'quest',
    description:
        'The quest that takes it in (default: the quest whose incoming '
        'repositories hold the report\'s repository)',
    valueName: 'quest',
  ),
  OptionDefinition.option(
    name: 'product',
    description:
        'The product it belongs to (needed when the repository holds projects '
        'of several products)',
    valueName: 'product',
  ),
  OptionDefinition.option(
    name: 'severity',
    description: 'Severity: critical, high, normal (default), low',
    valueName: 'level',
  ),
  _byOption,
];

/// Options for :reject command.
const rejectOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'reason',
    description: 'Why it is rejected (required; commented on the report)',
    valueName: 'text',
  ),
];

/// Options for :forward command.
const forwardOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.option(
    name: 'analysis',
    description:
        'A Markdown file attached to the forwarding comment (an evaluation\'s '
        'analysis)',
    valueName: 'file',
  ),
];

/// Options for :mirror command.
const mirrorOptions = <OptionDefinition>[_questOption];

/// Options for :migrate-issues command.
const migrateIssuesOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'issue',
    description:
        'Only this issue of the old issue repository (its number); with '
        '--quest, an issue whose quest is not unique',
    valueName: 'number',
  ),
  OptionDefinition.option(
    name: 'quest',
    description: 'With --issue: the quest the issue goes to',
    valueName: 'quest',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description: 'Show what a run would do, write nothing',
  ),
];

// =============================================================================
// Discovery and Query Command Options
// =============================================================================

/// Options for :list command.
const listOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.option(
    name: 'product',
    description: 'Only the issues of this product',
    valueName: 'product',
  ),
  OptionDefinition.option(
    name: 'state',
    description:
        'Filter by flow status: new, analyzed, assigned, testing, verifying, '
        'resolved, blocked, closed, duplicate, wontfix',
    valueName: 'status',
  ),
  OptionDefinition.option(
    name: 'severity',
    description: 'Filter by severity: critical, high, normal, low',
    valueName: 'level',
  ),
  OptionDefinition.option(
    name: 'tags',
    description: 'Only issues with all these tags',
    valueName: 't1,t2',
  ),
  OptionDefinition.flag(
    name: 'all',
    description: 'Include ended issues (closed, duplicate, wontfix)',
  ),
  OptionDefinition.flag(
    name: 'archived',
    description: 'Include the archived issues',
  ),
  OptionDefinition.option(
    name: 'sort',
    description: 'Sort by: id (default), severity, status, title',
    valueName: 'field',
  ),
  OptionDefinition.option(
    name: 'output',
    description: 'Output format: plain, csv, json, md, or <format>:<file>',
    valueName: 'format',
  ),
];

/// Options for :search command.
const searchOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.flag(
    name: 'archived',
    description: 'Search the archived issues too',
  ),
  OptionDefinition.option(
    name: 'output',
    description: 'Output format: plain, csv, json, md, or <format>:<file>',
    valueName: 'format',
  ),
];

/// Options for :summary command.
const summaryOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.flag(
    name: 'archived',
    description: 'Count the archived issues too',
  ),
  ...outputOptions,
];

/// Options for :scan command.
const scanOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'state',
    description: 'Only tests of issues at this flow status',
    valueName: 'status',
  ),
  OptionDefinition.flag(
    name: 'update',
    description:
        'Write the issues\' test entries: ids and scanned per scanned project; '
        'a project whose tests name an issue gets an entry',
  ),
  OptionDefinition.flag(
    name: 'missing-tests',
    description:
        'List the test entries of the scanned projects without a full test '
        '(a stub or nothing)',
  ),
  OptionDefinition.option(
    name: 'output',
    description: 'Output format: plain, csv, json, md, or <format>:<file>',
    valueName: 'format',
  ),
];

// =============================================================================
// Test Management Command Options
// =============================================================================

/// Options for :promote command.
const promoteOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'issue',
    description: 'The issue the test becomes a test of (required)',
    valueName: 'issue id',
  ),
  OptionDefinition.option(
    name: 'as',
    description:
        'The module part of the new id (default: the regular id\'s '
        'project-specific part)',
    valueName: 'part',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description: 'Show what would change without modifying files',
  ),
];

/// Options for :validate command.
const validateOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'fix',
    description:
        'Fix what can be fixed: comment out a regular id beside its '
        'promoted test, rename a near id (GEN-055a) to the id it means',
  ),
  OptionDefinition.flag(
    name: 'no-quests',
    description:
        'Check only the projects scanned: their test ids, and that their '
        'issue-linked tests resolve; not the quests\' issue files, keys and '
        'incoming repositories',
  ),
];

/// Options for :link command.
const linkOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'candidate',
    description: 'The candidate todo filed for the issue, <quest>/<todo id>',
    valueName: 'ref',
  ),
  OptionDefinition.option(
    name: 'change-item',
    description:
        'A change item that takes the issue, <product>@<version>#<item id>',
    valueName: 'ref',
  ),
];

// =============================================================================
// Workflow Integration Command Options
// =============================================================================

/// Options for :sync command.
const syncOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'auto',
    description: 'Automatically apply state transitions and reopens',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description: 'Show what would change without applying',
  ),
];

/// Options for :aggregate command.
const aggregateOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description: 'Output format: plain, csv, json, md, or <format>:<file>',
    valueName: 'format',
  ),
];

/// Options for :export command.
const exportOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'Output format: csv, json, md, plain, or <format>:<file> (required)',
    valueName: 'format',
  ),
  _questOption,
  OptionDefinition.option(
    name: 'product',
    description: 'Only the issues of this product',
    valueName: 'product',
  ),
  OptionDefinition.option(
    name: 'state',
    description: 'Only the issues at this flow status',
    valueName: 'status',
  ),
  OptionDefinition.option(
    name: 'severity',
    description: 'Only the issues of this severity',
    valueName: 'level',
  ),
  OptionDefinition.option(
    name: 'project',
    description:
        'Only the issues with a test entry for this project (its project_id, '
        'name or folder name)',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'tags',
    description: 'Only the issues with all these tags',
    valueName: 't1,t2',
  ),
  OptionDefinition.flag(name: 'all', description: 'Include ended issues'),
  OptionDefinition.flag(
    name: 'archived',
    description: 'Include the archived issues (and the ended ones)',
  ),
];

/// Options for :init command.
const initOptions = <OptionDefinition>[
  _questOption,
  OptionDefinition.flag(
    name: 'force',
    description: 'Also set the colour and description of the labels there',
  ),
];

/// Options for :snapshot command.
const snapshotOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'The folder the snapshot goes to (default: <tests clone>/snapshots/)',
    valueName: 'dir',
  ),
];

/// Options for :run-tests command.
const runTestsOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'github',
    description:
        'Dispatch the test workflow on the tests repository via GitHub '
        'Actions instead of running the tests locally (refused when Actions '
        'is off there)',
  ),
  OptionDefinition.option(
    name: 'workflow',
    description: 'With --github: the workflow file (default nightly_tests.yml)',
    valueName: 'file',
  ),
  OptionDefinition.option(
    name: 'ref',
    description: 'With --github: the branch or tag to run on (default main)',
    valueName: 'ref',
  ),
  OptionDefinition.flag(
    name: 'wait',
    description:
        'With --github: wait for the run and report its conclusion (polls '
        'its status)',
  ),
];

// =============================================================================
// Command Definitions
// =============================================================================

// Issue Management Commands
const newCommand = CommandDefinition(
  name: 'new',
  description: 'Create an issue in a quest (an issue item, its flow at new)',
  options: newOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :new "Memory leak in server" --quest tom_core',
    'issuekit :new "Parser crash" --quest tom_specs --product tom_uam --severity high',
  ],
);

const editCommand = CommandDefinition(
  name: 'edit',
  description: "Edit an issue's fields",
  options: editOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :edit TC-alfkqd --severity critical',
    'issuekit :edit TC-alfkqd --labels regression',
  ],
);

const analyzeCommand = CommandDefinition(
  name: 'analyze',
  description:
      'Record the analysis (root cause; with --project the assignment)',
  options: analyzeOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :analyze TC-alfkqd --root-cause "Missing null check"',
    'issuekit :analyze TC-alfkqd --project tom_d4rt --module parser',
  ],
);

const assignCommand = CommandDefinition(
  name: 'assign',
  description:
      "Add a project's test entry; a new or analyzed issue moves to assigned",
  options: assignOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :assign TC-alfkqd --project tom_d4rt',
    'issuekit :assign TC-alfkqd --project tom_d4rt --module parser',
    'issuekit :assign TC-alfkqd --project D4SRC --spec-sections CLAR-PARSE-3',
  ],
);

const testingCommand = CommandDefinition(
  name: 'testing',
  description:
      'Move to testing: a full test of the issue exists in its entries\' '
      'projects',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :testing TC-alfkqd'],
);

const verifyCommand = CommandDefinition(
  name: 'verify',
  description:
      'Move to verifying: every test of the issue passes in the latest '
      'baselines',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :verify TC-alfkqd'],
);

const resolveCommand = CommandDefinition(
  name: 'resolve',
  description: 'Move to resolved: the fix is confirmed',
  options: resolveOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :resolve TC-alfkqd --fix "Added null check in parser"'],
);

const closeCommand = CommandDefinition(
  name: 'close',
  description: 'Move to closed (the issue item is completed)',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :close TC-alfkqd'],
);

const reopenCommand = CommandDefinition(
  name: 'reopen',
  description:
      'Reopen an issue (back to new); an archived one moves back to its live file',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :reopen TC-alfkqd --note "Regression detected"'],
);

const blockCommand = CommandDefinition(
  name: 'block',
  description: 'Move to blocked: waiting on something outside',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :block TC-alfkqd --note "Waits for the SDK fix"'],
);

const duplicateCommand = CommandDefinition(
  name: 'duplicate',
  description: 'Move to duplicate of another issue',
  options: duplicateOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :duplicate TC-alfkqd --of TC-alfkqa'],
);

const wontfixCommand = CommandDefinition(
  name: 'wontfix',
  description: 'Move to wontfix: intended behaviour or out of scope',
  options: transitionOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :wontfix TC-alfkqd --note "Works as specified"'],
);

const statusCommand = CommandDefinition(
  name: 'status',
  description:
      'Move an issue to a status by name (any transition the flow allows)',
  options: statusOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :status TC-alfkqd testing',
    'issuekit :status TC-alfkqd new --by tool',
  ],
);

const archiveCommand = CommandDefinition(
  name: 'archive',
  description:
      'Move ended issues (closed, duplicate, wontfix) to the -archived file',
  options: archiveOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :archive --quest tom_core',
    'issuekit :archive TC-alfkqd',
  ],
);

const moveIssueCommand = CommandDefinition(
  name: 'move-issue',
  description:
      "Move an issue to another product's file of its quest (keeps its id)",
  options: moveIssueOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :move-issue TC-alfkqd --product tom_uam',
    'issuekit :move-issue TC-alfkqd --own',
  ],
);

const renameIssueCommand = CommandDefinition(
  name: 'rename-issue',
  description:
      'Rename an issue (after an id clash between machines), its tests\' ids '
      'in code included',
  options: [],
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :rename-issue TC-alfkqd TC-alfkqdb'],
);

const listCommand = CommandDefinition(
  name: 'list',
  description: "List the quests' issues with filtering and sorting",
  options: listOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :list --quest tom_core',
    'issuekit :list --state testing --severity high',
    'issuekit :list --all --archived --output=csv',
  ],
);

const showCommand = CommandDefinition(
  name: 'show',
  description: 'Show everything an issue item holds',
  options: [],
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :show TC-alfkqd'],
);

const searchCommand = CommandDefinition(
  name: 'search',
  description: "Search the issues' title, text, notes and context",
  options: searchOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :search "RangeError"',
    'issuekit :search parser --quest tom_d4rt --archived',
  ],
);

const summaryCommand = CommandDefinition(
  name: 'summary',
  description: 'Dashboard: counts by status, severity, quest and product',
  options: summaryOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :summary',
    'issuekit :summary --quest tom_core --output=md:summary.md',
  ],
);

const linkCommand = CommandDefinition(
  name: 'link',
  description: "Record an issue's candidate todo or a change item",
  options: linkOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :link TC-alfkqd --candidate tom_core/04_cand_alix-empty-arrays',
    'issuekit :link TC-alfkqd --change-item tom_uam@1.2.0#CHI-ITEM-4',
  ],
);

// GitHub reports (the intake and the mirror)
const incomingCommand = CommandDefinition(
  name: 'incoming',
  description:
      'List the open reports of the quests\' incoming repositories that are '
      'not yet taken in',
  options: incomingOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :incoming', 'issuekit :incoming --quest tom_uam'],
);

const acceptCommand = CommandDefinition(
  name: 'accept',
  description:
      'Take a GitHub report in: an issue item in the owning quest, the report '
      'labelled tom-issue:<id>',
  options: acceptOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :accept al-the-bear/tom_uam#17',
    'issuekit :accept al-the-bear/tom_uam#17 --product tom_uam --severity high',
  ],
);

const rejectCommand = CommandDefinition(
  name: 'reject',
  description:
      'Reject a GitHub report: the reason commented, the report closed',
  options: rejectOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :reject al-the-bear/tom_uam#18 --reason "Works as specified"',
  ],
);

const forwardCommand = CommandDefinition(
  name: 'forward',
  description:
      'Forward a GitHub report to another quest: labelled tom-quest:<quest> '
      'and commented, it leaves this quest\'s incoming reports and appears in '
      'the other quest\'s',
  options: forwardOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :forward al-the-bear/tom_uam#18 --quest tom_core',
    'issuekit :forward al-the-bear/tom_uam#18 --quest tom_core --analysis analysis.md',
  ],
);

const mirrorCommand = CommandDefinition(
  name: 'mirror',
  description:
      'Bring every accepted report level with its issue item (status label, '
      'open or closed)',
  options: mirrorOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :mirror', 'issuekit :mirror --quest tom_uam'],
);

const migrateIssuesCommand = CommandDefinition(
  name: 'migrate-issues',
  description:
      'Move the old issue repository\'s issues into the quests (once; the '
      'first issue command runs it)',
  options: migrateIssuesOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :migrate-issues --dry-run',
    'issuekit :migrate-issues',
    'issuekit :migrate-issues --issue 42 --quest tom_d4rt',
  ],
);

// Discovery and Querying Commands

const scanCommand = CommandDefinition(
  name: 'scan',
  description:
      'Scan the projects for issue-linked tests; --update writes the issues\' '
      'test entries',
  options: scanOptions,
  worksWithNatures: testedNatures,
  supportsProjectTraversal: true,
  examples: [
    'issuekit :scan TC-alfkqd',
    'issuekit :scan --update',
    'issuekit :scan --missing-tests',
    'issuekit :scan --project tom_d4rt',
  ],
);

// Test Management Commands
const promoteCommand = CommandDefinition(
  name: 'promote',
  description:
      'Promote a regular test to a test of an issue (<issue id>-<part>)',
  options: promoteOptions,
  worksWithNatures: testedNatures,
  supportsProjectTraversal: true,
  examples: [
    'issuekit :promote D4SRC-PAR-15 --issue TC-alfkqd',
    'issuekit :promote D4SRC-PAR-15 --issue TC-alfkqd --as PAR-15B',
    'issuekit :promote D4SRC-PAR-15 --issue TC-alfkqd --dry-run',
  ],
);

const validateCommand = CommandDefinition(
  name: 'validate',
  description:
      'Check the test ids (unique, issue-linked ones resolving; a warning '
      'for a name that is an id but for a lower-case letter) and the '
      'quests\' issue files, issue ids and keys',
  options: validateOptions,
  worksWithNatures: testedNatures,
  supportsProjectTraversal: true,
  examples: [
    'issuekit :validate',
    'issuekit :validate --project tom_d4rt',
    'issuekit :validate --scan . --no-quests',
  ],
);

// Workflow Integration Commands
const syncCommand = CommandDefinition(
  name: 'sync',
  description:
      'Move the issues by their tests\' results: testing, verifying, '
      'regressions reopened',
  options: syncOptions,
  worksWithNatures: testedNatures,
  supportsProjectTraversal: true,
  examples: [
    'issuekit :sync --dry-run',
    'issuekit :sync --auto',
    'issuekit :sync --project tom_d4rt',
  ],
);

const aggregateCommand = CommandDefinition(
  name: 'aggregate',
  description: 'Aggregate testkit baselines into tom_tests consolidated view',
  options: aggregateOptions,
  worksWithNatures: testedNatures,
  supportsProjectTraversal: true,
  examples: [
    'issuekit :aggregate',
    'issuekit :aggregate --output=json:report.json',
  ],
);

const exportCommand = CommandDefinition(
  name: 'export',
  description: "Export the quests' issue items as CSV, JSON, Markdown or text",
  options: exportOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :export --output=csv:issues.csv',
    'issuekit :export --quest tom_d4rt --state testing --output=json:testing.json',
    'issuekit :export --archived --output=md',
  ],
);

const initCommand = CommandDefinition(
  name: 'init',
  description:
      "Create the intake's and the mirror's labels in the quests' incoming "
      'repositories',
  options: initOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :init',
    'issuekit :init --quest tom_uam',
    'issuekit :init --force',
  ],
);

const snapshotCommand = CommandDefinition(
  name: 'snapshot',
  description:
      "Write every quest's issue items, archived ones included, to a JSON "
      'snapshot',
  options: snapshotOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: ['issuekit :snapshot', 'issuekit :snapshot --output backups/'],
);

const runTestsCommand = CommandDefinition(
  name: 'run-tests',
  description:
      'Run the tests: testkit :test over the workspace, or with --github the '
      'test workflow on the tests repository',
  options: runTestsOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  examples: [
    'issuekit :run-tests',
    'issuekit :run-tests --github --wait',
    'issuekit :run-tests --github --workflow smoke.yml --ref dev',
  ],
);

// =============================================================================
// Tool Definition
// =============================================================================

/// Issuekit tool definition.
final issuekitTool = ToolDefinition(
  name: 'issuekit',
  description: 'Issue tracking CLI for the Tom Framework',
  version: IssueKitVersionInfo.version,
  versionString: 'Tom IssueKit ${IssueKitVersionInfo.versionLong}',
  mode: ToolMode.multiCommand,
  helpTopics: defaultHelpTopics,
  features: const NavigationFeatures(
    projectTraversal: true,
    gitTraversal: false,
    recursiveScan: true,
    interactiveMode: false,
    // Implemented: every executor checks `args.dryRun` and returns a
    // preview instead of writing.
    dryRun: true,
    jsonOutput: false,
    verbose: true,
  ),
  globalOptions: const [],
  commands: const [
    // Issue Management (issues kept in the quests)
    newCommand,
    editCommand,
    analyzeCommand,
    assignCommand,
    testingCommand,
    verifyCommand,
    resolveCommand,
    closeCommand,
    reopenCommand,
    blockCommand,
    duplicateCommand,
    wontfixCommand,
    statusCommand,
    archiveCommand,
    moveIssueCommand,
    renameIssueCommand,
    linkCommand,
    // GitHub reports
    incomingCommand,
    acceptCommand,
    rejectCommand,
    forwardCommand,
    mirrorCommand,
    migrateIssuesCommand,
    // Discovery and Querying
    listCommand,
    showCommand,
    searchCommand,
    scanCommand,
    summaryCommand,
    // Test Management
    promoteCommand,
    validateCommand,
    // Workflow Integration
    syncCommand,
    aggregateCommand,
    exportCommand,
    initCommand,
    snapshotCommand,
    runTestsCommand,
  ],
  helpFooter: '''
Issues:
  _ai/quests/<quest>/issues[.<product>].<quest>.todo.yaml — the issue items, ids <quest key>-<date code>
  _ai/processes/issue/issue.flow.yaml — the issue flow (statuses, transitions, who makes them)

Configuration:
  _ai/quests/<quest>/quest.yaml — key, products
  buildkit_master.yaml (workspace level) — issuekit: issue_tracking: issues_repo, tests_repo
  buildkit.yaml (project level) — project_id

Repositories:
  tom_issues — Public issue intake
  _ai/quests/<quest>/quest.yaml issue_intake: {add, exclude} — a quest's incoming repositories
  tom_tests — Baselines, reports, snapshots

Documentation:
  issue_tracking.md — Concept and workflow
  issuekit_command_reference.md — Full command reference
''',
);
