/// Mocks for tom_issue_kit tests. The issues themselves come from the quest
/// fixture (`quest_fixture.dart`) and GitHub from tom_github_api's
/// FakeGitHubServer.
library;

import 'package:mocktail/mocktail.dart';
import 'package:tom_github_api/tom_github_api.dart';
import 'package:tom_issue_kit/src/services/test_scanner.dart';
import 'package:tom_issue_kit/src/services/test_workflow_service.dart';

/// Mock GitHubApiClient for unit testing.
class MockGitHubApiClient extends Mock implements GitHubApiClient {}

/// Mock TestWorkflowService for executor unit testing.
class MockTestWorkflowService extends Mock implements TestWorkflowService {}

/// Mock TestScanner for traversal executor unit testing.
class MockTestScanner extends Mock implements TestScanner {}
