import 'dart:io';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('Transitive & Why CLI Integration', () {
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

    test('smartpub why explains a transitive dependency chain', () async {
      fixture.createFile('pubspec.yaml', '''
name: test_project
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  http: ^1.0.0
''');

      fixture.createFile('pubspec.lock', '''
packages:
  http:
    dependency: "direct main"
    version: "1.2.0"
  async:
    dependency: transitive
    version: "2.11.0"
''');

      fixture.createFile('.dart_tool/package_graph.json', '''
{
  "roots": ["test_project"],
  "packages": [
    {
      "name": "test_project",
      "version": "1.0.0",
      "dependencies": ["http"]
    },
    {
      "name": "http",
      "version": "1.2.0",
      "dependencies": ["async"]
    },
    {
      "name": "async",
      "version": "2.11.0",
      "dependencies": []
    }
  ]
}
''');

      fixture.createFile('lib/main.dart', 'void main() {}');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'why', 'async'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(), contains('Dependency Origin: async'));
      expect(result.stdout.toString(),
          contains('transitive (indirect) dependency'));
      expect(result.stdout.toString(), contains('test_project'));
      expect(result.stdout.toString(), contains('http'));
      expect(result.stdout.toString(), contains('async'));
    });

    test('smartpub why flags undeclared direct usage in code with exit code 1',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: test_project
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  http: ^1.0.0
''');

      fixture.createFile('pubspec.lock', '''
packages:
  http:
    dependency: "direct main"
    version: "1.2.0"
  async:
    dependency: transitive
    version: "2.11.0"
''');

      fixture.createFile('.dart_tool/package_graph.json', '''
{
  "roots": ["test_project"],
  "packages": [
    {
      "name": "test_project",
      "version": "1.0.0",
      "dependencies": ["http"]
    },
    {
      "name": "http",
      "version": "1.2.0",
      "dependencies": ["async"]
    },
    {
      "name": "async",
      "version": "2.11.0",
      "dependencies": []
    }
  ]
}
''');

      // Directly importing transitive package
      fixture.createFile('lib/main.dart', '''
import 'package:async/async.dart';
void main() {}
''');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'why', 'async'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout.toString(),
          contains('Undeclared Direct Usage Detected'));
      expect(result.stdout.toString(), contains('lib/main.dart:1'));
    });

    test(
        'smartpub transitives scans project and exits 1 on undeclared transitives',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: test_project
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  http: ^1.0.0
''');

      fixture.createFile('pubspec.lock', '''
packages:
  http:
    dependency: "direct main"
    version: "1.2.0"
  async:
    dependency: transitive
    version: "2.11.0"
''');

      fixture.createFile('.dart_tool/package_graph.json', '''
{
  "roots": ["test_project"],
  "packages": [
    {
      "name": "test_project",
      "version": "1.0.0",
      "dependencies": ["http"]
    },
    {
      "name": "http",
      "version": "1.2.0",
      "dependencies": ["async"]
    },
    {
      "name": "async",
      "version": "2.11.0",
      "dependencies": []
    }
  ]
}
''');

      fixture.createFile('lib/main.dart', '''
import 'package:async/async.dart';
void main() {}
''');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'transitives'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(
          result.stdout.toString(), contains('Transitive Dependencies Scan'));
      expect(result.stdout.toString(),
          contains('undeclared transitive dependenc(ies)'));
      expect(result.stdout.toString(), contains('async'));
    });

    test('smartpub transitives exits 0 when --no-fail-on-violations is passed',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: test_project
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  http: ^1.0.0
''');

      fixture.createFile('pubspec.lock', '''
packages:
  http:
    dependency: "direct main"
    version: "1.2.0"
  async:
    dependency: transitive
    version: "2.11.0"
''');

      fixture.createFile('lib/main.dart', '''
import 'package:async/async.dart';
void main() {}
''');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'transitives', '--no-fail-on-violations'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(), contains('--no-fail-on-violations'));
    });
  });
}
