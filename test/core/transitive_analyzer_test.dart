import 'package:smartpub/core/transitive_analyzer.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('TransitiveAnalyzer', () {
    late TestFixture fixture;

    setUp(() async {
      fixture = TestFixture();
      await fixture.init();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('correctly identifies direct and dev dependencies', () async {
      fixture.createFile('pubspec.yaml', '''
name: sample_app
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  http: ^1.0.0
dev_dependencies:
  test: ^1.24.0
''');

      fixture.createFile('pubspec.lock', '''
packages:
  http:
    dependency: "direct main"
    version: "1.2.0"
  test:
    dependency: "direct dev"
    version: "1.24.9"
  async:
    dependency: transitive
    version: "2.11.0"
''');

      fixture.createFile('.dart_tool/package_graph.json', '''
{
  "roots": ["sample_app"],
  "packages": [
    {
      "name": "sample_app",
      "version": "1.0.0",
      "dependencies": ["http"],
      "devDependencies": ["test"]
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
    },
    {
      "name": "test",
      "version": "1.24.9",
      "dependencies": []
    }
  ]
}
''');

      fixture.createFile('lib/main.dart', '''
import 'package:http/http.dart' as http;
void main() {}
''');

      final analyzer = TransitiveAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.allPackages.containsKey('http'), isTrue);
      final httpInfo = result.allPackages['http']!;
      expect(httpInfo.isDirectMain, isTrue);
      expect(httpInfo.isTransitive, isFalse);

      expect(result.allPackages.containsKey('test'), isTrue);
      final testInfo = result.allPackages['test']!;
      expect(testInfo.isDirectDev, isTrue);
      expect(testInfo.isTransitive, isFalse);

      expect(result.allPackages.containsKey('async'), isTrue);
      final asyncInfo = result.allPackages['async']!;
      expect(asyncInfo.isTransitive, isTrue);
      expect(asyncInfo.isDirectMain, isFalse);
      expect(asyncInfo.isDirectDev, isFalse);

      // Verify shortest chain from sample_app -> http -> async
      expect(asyncInfo.chains, isNotEmpty);
      final chain = asyncInfo.chains.first;
      expect(chain.length, equals(3));
      expect(chain[0].name, equals('sample_app'));
      expect(chain[1].name, equals('http'));
      expect(chain[2].name, equals('async'));
    });

    test('detects undeclared direct usage of transitive dependency in code',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: sample_app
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
  "roots": ["sample_app"],
  "packages": [
    {
      "name": "sample_app",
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

      // The code imports `async` directly, but `async` is only transitive!
      fixture.createFile('lib/utils.dart', '''
import 'package:async/async.dart';

class MyUtils {}
''');

      final analyzer = TransitiveAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isTrue);
      expect(result.undeclaredTransitives.length, equals(1));

      final undeclared = result.undeclaredTransitives.first;
      expect(undeclared.packageName, equals('async'));
      expect(undeclared.isUndeclaredDirectUsage, isTrue);
      expect(undeclared.codeImports.length, equals(1));
      expect(undeclared.codeImports.first.filePath, equals('lib/utils.dart'));
      expect(undeclared.codeImports.first.lineNumber, equals(1));
    });

    test('returns clean result when all imported packages are declared',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: sample_app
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
''');

      fixture.createFile('lib/main.dart', '''
import 'package:http/http.dart';
void main() {}
''');

      final analyzer = TransitiveAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isFalse);
      expect(result.undeclaredTransitives, isEmpty);
    });

    test('detects undeclared transitive package used via conditional export',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: sample_app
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
    dependency: "transitive"
    version: "2.11.0"
''');

      fixture.createFile('lib/stub.dart', 'class Stub {}\n');
      fixture.createFile('lib/platform.dart', '''
export 'stub.dart'
    if (dart.library.io) 'package:async/async.dart';
''');

      final analyzer = TransitiveAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isTrue);
      expect(
        result.undeclaredTransitives.map((t) => t.packageName),
        contains('async'),
      );
    });
  });
}
