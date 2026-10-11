import 'dart:io';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('Workspace CLI Integration', () {
    final TestFixture fixture = TestFixture();
    late Directory originalDir;
    late String smartpubBin;

    setUp(() async {
      await fixture.init();
      originalDir = Directory.current;
      smartpubBin = '${originalDir.path}/bin/smartpub.dart';
      Directory.current = fixture.tempDir;

      // Create workspace root
      fixture.createFile('pubspec.yaml', '''
name: monorepo_root
environment:
  sdk: '>=3.5.0 <4.0.0'
workspace:
  - pkgs/clean_pkg
  - pkgs/dirty_pkg
''');

      // Create clean sub-package
      fixture.createFile('pkgs/clean_pkg/pubspec.yaml', '''
name: clean_pkg
environment:
  sdk: '>=3.5.0 <4.0.0'
resolution: workspace
dependencies:
  path: ^1.8.0
''');
      fixture.createFile('pkgs/clean_pkg/lib/clean.dart', '''
import 'package:path/path.dart';
void main() {}
''');

      // Create dirty sub-package (unused dependency: http)
      fixture.createFile('pkgs/dirty_pkg/pubspec.yaml', '''
name: dirty_pkg
environment:
  sdk: '>=3.5.0 <4.0.0'
resolution: workspace
dependencies:
  http: ^1.1.0
''');
      fixture.createFile('pkgs/dirty_pkg/lib/dirty.dart', '''
void main() {}
''');
    });

    tearDown(() async {
      Directory.current = originalDir;
      await fixture.dispose();
    });

    test('analyzes all workspace packages from root and exits 1 on violations',
        () async {
      final ProcessResult result = await Process.run(
        'dart',
        <String>['run', smartpubBin, 'check', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout, contains('Package: monorepo_root'));
      expect(result.stdout, contains('Package: clean_pkg'));
      expect(result.stdout, contains('Package: dirty_pkg'));
      expect(result.stdout, contains('Unused Dependencies'));
      expect(result.stdout, contains('http'));
    });

    test(
        'exits 0 on workspace root with violations when --no-fail-on-violations is set',
        () async {
      final ProcessResult result = await Process.run(
        'dart',
        <String>[
          'run',
          smartpubBin,
          'check',
          '--no-fail-on-violations',
          '--no-color',
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout, contains('Package: dirty_pkg'));
      expect(result.stdout, contains('Unused Dependencies'));
      expect(result.stdout, contains('--no-fail-on-violations is set'));
    });

    test('analyzes only targeted sub-package with -C flag', () async {
      // Clean sub-package should exit 0
      final ProcessResult cleanResult = await Process.run(
        'dart',
        <String>[
          'run',
          smartpubBin,
          'check',
          '-C',
          'pkgs/clean_pkg',
          '--no-color',
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(cleanResult.exitCode, equals(0));
      expect(cleanResult.stdout, contains('clean_pkg'));
      expect(cleanResult.stdout, isNot(contains('dirty_pkg')));

      // Dirty sub-package should exit 1
      final ProcessResult dirtyResult = await Process.run(
        'dart',
        <String>[
          'run',
          smartpubBin,
          'check',
          '-C',
          'pkgs/dirty_pkg',
          '--no-color',
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(dirtyResult.exitCode, equals(1));
      expect(dirtyResult.stdout, contains('dirty_pkg'));
      expect(dirtyResult.stdout, isNot(contains('clean_pkg')));
    });

    test('exits 2 when -C specifies a nonexistent directory', () async {
      final ProcessResult result = await Process.run(
        'dart',
        <String>[
          'run',
          smartpubBin,
          'check',
          '-C',
          'non_existent_sub_dir',
          '--no-color',
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(2));
      expect(result.stdout, contains('Directory not found'));
    });

    test('exits 2 when pubspec.yaml has malformed YAML syntax', () async {
      fixture.createFile(
          'pkgs/corrupt/pubspec.yaml', 'name: corrupt: [bad yaml');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[
          'run',
          smartpubBin,
          'check',
          '-C',
          'pkgs/corrupt',
          '--no-color',
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(2));
      expect(result.stdout, isNot(contains('USAGE:')));
    });
  });
}
