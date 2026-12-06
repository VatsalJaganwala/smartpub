import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('Group CLI Integration (Offline Client ML)', () {
    final fixture = TestFixture();
    late String smartpubBin;

    setUp(() async {
      await fixture.init();
      smartpubBin = p.join(Directory.current.path, 'bin', 'smartpub.dart');
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('smartpub group previews offline without FlutterGems credit',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'dio': '^5.4.0',
          'http': '^1.2.0',
          'provider': '^6.1.0',
        },
        devDependencies: <String, String>{
          'test': '^1.24.0',
        },
      );
      fixture.createFile('lib/main.dart', '''
import 'package:dio/dio.dart';
import 'package:http/http.dart';
import 'package:provider/provider.dart';
void main() {}
''');
      fixture.createFile(
          'test/app_test.dart', "import 'package:test/test.dart';\n");

      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'group', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      final String stdoutStr = result.stdout.toString();
      expect(result.exitCode, equals(0), reason: result.stderr.toString());
      expect(stdoutStr, contains('dependencies:'));
      expect(stdoutStr, contains('dio: ^5.4.0'));
      expect(stdoutStr, isNot(contains('FlutterGems')));
      expect(stdoutStr, isNot(contains('KPI')));
    });

    test(
        'smartpub group --apply creates backup and writes grouped pubspec.yaml',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'dio': '^5.4.0',
          'http': '^1.2.0',
        },
      );
      fixture.createFile('lib/main.dart', '''
import 'package:dio/dio.dart';
import 'package:http/http.dart';
void main() {}
''');

      final ProcessResult result = await Process.run(
        'dart',
        <String>[smartpubBin, 'group', '--apply', '--no-color'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0), reason: result.stderr.toString());
      expect(
        File(p.join(fixture.tempDir.path, 'pubspec.yaml.bak')).existsSync(),
        isTrue,
      );
      final String updatedPubspec =
          File(p.join(fixture.tempDir.path, 'pubspec.yaml')).readAsStringSync();
      expect(updatedPubspec, contains('# Networking & Data'));
      expect(updatedPubspec, contains('dio: ^5.4.0'));
    });
  });
}
