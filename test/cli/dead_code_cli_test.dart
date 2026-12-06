import 'dart:io';

import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('DeadCode CLI Integration', () {
    late TestFixture fixture;
    late Directory originalDir;
    late String smartpubBin;

    setUp(() async {
      fixture = TestFixture();
      await fixture.init();
      originalDir = Directory.current;
      smartpubBin = '${originalDir.path}/bin/smartpub.dart';
      Directory.current = fixture.tempDir;
    });

    tearDown(() async {
      Directory.current = originalDir;
      await fixture.dispose();
    });

    test('smartpub deadcode on clean project exits 0 with success message',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: clean_project
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
      fixture.createFile('lib/clean.dart', '''
void main() {
  final int x = 10;
  print(x);
}
''');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'deadcode', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(
          result.stdout, contains('No dead code or unused declarations found'));
    });

    test('smartpub deadcode rejects incompatible --apply flag', () async {
      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'deadcode', '--apply', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(3));
      expect(
        result.stdout.toString(),
        contains(
            '--apply, --interactive, or --delete cannot be used with deadcode'),
      );
    });

    test('smartpub deadcode rejects incompatible --delete flag', () async {
      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'deadcode', '--delete', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(3));
      expect(
        result.stdout.toString(),
        contains(
            '--apply, --interactive, or --delete cannot be used with deadcode'),
      );
    });

    test(
        'smartpub deadcode detects unused local variable and exits 1 with violations',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: dirty_project
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
      fixture.createFile('lib/dirty.dart', '''
void main() {
  final int _unusedVariable = 42;
  print('hello');
}
''');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'deadcode', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout, contains('Dead Code & Unused Declarations'));
      expect(result.stdout, contains('lib/dirty.dart'));
      expect(result.stdout, contains('_unusedVariable'));
      expect(result.stdout, contains('unused_local_variable'));
    });

    test(
        'smartpub deadcode with --no-fail-on-violations exits 0 even when dead code is found',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: dirty_project
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
      fixture.createFile('lib/dirty.dart', '''
void main() {
  final int _unusedVariable = 42;
  print('hello');
}
''');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[
          smartpubBin,
          'deadcode',
          '--no-fail-on-violations',
          '--no-color'
        ],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout, contains('lib/dirty.dart'));
      expect(result.stdout, contains('--no-fail-on-violations is set'));
    });

    test('smartpub check --declarations routes to dead code analysis',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: dirty_project
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
      fixture.createFile('lib/dirty.dart', '''
void main() {
  final int _unusedVariable = 42;
  print('hello');
}
''');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'check', '--declarations', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout, contains('Dead Code & Unused Declarations'));
      expect(result.stdout, contains('lib/dirty.dart'));
    });
  });
}
