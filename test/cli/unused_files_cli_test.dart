import 'dart:io';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('Unused Files CLI Integration', () {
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

    test('exits 1 on unused files by default and prints them', () async {
      fixture.createPubspec(name: 'test_app');

      fixture.createFile('lib/main.dart', 'void main() {}');
      fixture.createFile(
          'lib/dead_view.dart', '// Unused dead code\nclass DeadView {}');

      final result = await Process.run(
        'dart',
        [smartpubBin, 'files'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout.toString(), contains('lib/dead_view.dart'));
      expect(result.stdout.toString(), contains('Found 1 unused'));
    });

    test('exits 0 with --no-fail-on-violations even when unused files exist',
        () async {
      fixture.createPubspec(name: 'test_app');

      fixture.createFile('lib/main.dart', 'void main() {}');
      fixture.createFile('lib/dead_view.dart', 'class DeadView {}');

      final result = await Process.run(
        'dart',
        [smartpubBin, 'files', '--no-fail-on-violations'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(), contains('lib/dead_view.dart'));
      expect(result.stdout.toString(), contains('--no-fail-on-violations'));
    });

    test('exits 0 when all files are reachable and clean', () async {
      fixture.createPubspec(name: 'test_app');

      fixture.createFile('lib/main.dart', '''
import 'service.dart';
void main() {}
''');
      fixture.createFile('lib/service.dart', 'class Service {}');

      final result = await Process.run(
        'dart',
        [smartpubBin, 'files'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(), contains('No unused files found'));
    });

    test('--delete removes unused files from disk', () async {
      fixture.createPubspec(name: 'test_app');

      fixture.createFile('lib/main.dart', 'void main() {}');
      final deadFile =
          fixture.createFile('lib/dead_view.dart', 'class DeadView {}');

      expect(deadFile.existsSync(), isTrue);

      final result = await Process.run(
        'dart',
        [smartpubBin, 'files', '--delete'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(deadFile.existsSync(), isFalse);
      expect(result.stdout.toString(), contains('Deleted 1 unused file'));
    });
  });
}
