import 'dart:io';
import 'package:smartpub/core/analyzer.dart';
import 'package:smartpub/core/models/dependency_info.dart';
import 'package:smartpub/core/workspace.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('PubWorkspace', () {
    final TestFixture fixture = TestFixture();
    late Directory originalDir;

    setUp(() async {
      await fixture.init();
      originalDir = Directory.current;
      Directory.current = fixture.tempDir;
    });

    tearDown(() async {
      Directory.current = originalDir;
      await fixture.dispose();
    });

    test('isWorkspaceRoot returns true when pubspec.yaml has workspace list',
        () {
      fixture.createFile('pubspec.yaml', '''
name: workspace_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - pkgs/pkg_a
  - pkgs/pkg_b
''');

      expect(isWorkspaceRoot('.'), isTrue);
      expect(PubWorkspace.isWorkspaceRoot('.'), isTrue);
    });

    test('isWorkspaceRoot returns false when pubspec.yaml has no workspace',
        () {
      fixture.createPubspec(name: 'standalone_app');

      expect(isWorkspaceRoot('.'), isFalse);
      expect(PubWorkspace.isWorkspaceRoot('.'), isFalse);
    });

    test('isWorkspaceRoot returns false when directory does not exist', () {
      expect(isWorkspaceRoot('non_existent_dir'), isFalse);
    });

    test('getWorkspacePackages returns normalized member paths', () {
      fixture.createFile('pubspec.yaml', '''
name: workspace_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - pkgs/pkg_a
  - pkgs/pkg_b
''');

      final List<String> members = getWorkspacePackages('.');
      expect(members, hasLength(2));
      expect(members[0].replaceAll(r'\', '/'), endsWith('pkgs/pkg_a'));
      expect(members[1].replaceAll(r'\', '/'), endsWith('pkgs/pkg_b'));
    });

    test('getWorkspacePackages deduplicates member paths and excludes root',
        () {
      fixture.createFile('pubspec.yaml', '''
name: workspace_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - pkgs/pkg_a
  - pkgs/pkg_a
  - .
  - pkgs/pkg_b
''');

      final List<String> members = getWorkspacePackages('.');
      expect(members, hasLength(2));
      expect(members[0].replaceAll(r'\', '/'), endsWith('pkgs/pkg_a'));
      expect(members[1].replaceAll(r'\', '/'), endsWith('pkgs/pkg_b'));
    });

    test(
        'getWorkspacePackages handles empty or missing workspace key gracefully',
        () {
      fixture.createPubspec(name: 'normal_pkg');
      expect(getWorkspacePackages('.'), isEmpty);
    });

    test('resolvePackagesToAnalyze returns root + members for workspace root',
        () {
      fixture.createFile('pubspec.yaml', '''
name: workspace_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - pkgs/pkg_a
  - pkgs/pkg_b
''');

      final List<String> pkgs = PubWorkspace.resolvePackagesToAnalyze('.');
      expect(pkgs, hasLength(3));
      expect(pkgs[0], equals('.'));
      expect(pkgs[1].replaceAll(r'\', '/'), endsWith('pkgs/pkg_a'));
      expect(pkgs[2].replaceAll(r'\', '/'), endsWith('pkgs/pkg_b'));
    });

    test(
        'resolvePackagesToAnalyze returns only target package when not a workspace root',
        () {
      fixture.createPubspec(name: 'normal_pkg');
      final List<String> pkgs = PubWorkspace.resolvePackagesToAnalyze('.');
      expect(pkgs, equals(<String>['.']));
    });

    test('getPackageName extracts name from pubspec.yaml', () {
      fixture.createPubspec(name: 'my_special_package');
      expect(PubWorkspace.getPackageName('.'), equals('my_special_package'));
    });

    test(
        'DependencyAnalyzer with projectPath analyzes sub-package independently',
        () async {
      // Setup workspace root
      fixture.createFile('pubspec.yaml', '''
name: monorepo_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - packages/clean_pkg
  - packages/dirty_pkg
''');

      // Setup clean package
      fixture.createFile('packages/clean_pkg/pubspec.yaml', '''
name: clean_pkg
environment:
  sdk: '>=3.5.0 <4.0.0'
resolution: workspace
dependencies:
  path: ^1.8.0
''');
      fixture.createFile('packages/clean_pkg/lib/clean.dart', '''
import 'package:path/path.dart';
void test() {}
''');

      // Setup dirty package (unused http dep)
      fixture.createFile('packages/dirty_pkg/pubspec.yaml', '''
name: dirty_pkg
environment:
  sdk: '>=3.5.0 <4.0.0'
resolution: workspace
dependencies:
  http: ^1.1.0
''');
      fixture.createFile('packages/dirty_pkg/lib/dirty.dart', '''
void test() {}
''');

      // Analyze clean package with -C equivalent projectPath
      final DependencyAnalyzer cleanAnalyzer = DependencyAnalyzer(
        projectPath: 'packages/clean_pkg',
      );
      final AnalysisResult cleanResult = await cleanAnalyzer.analyze();
      expect(cleanResult.hasIssues, isFalse);

      // Analyze dirty package with -C equivalent projectPath
      final DependencyAnalyzer dirtyAnalyzer = DependencyAnalyzer(
        projectPath: 'packages/dirty_pkg',
      );
      final AnalysisResult dirtyResult = await dirtyAnalyzer.analyze();
      expect(dirtyResult.hasIssues, isTrue);
      expect(
        dirtyResult.unusedDependencies.map((DependencyInfo d) => d.name),
        contains('http'),
      );
    });
  });
}
