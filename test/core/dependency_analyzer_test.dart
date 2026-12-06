import 'dart:io';
import 'package:smartpub/core/analyzer.dart';
import 'package:smartpub/core/models/dependency_info.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('DependencyAnalyzer', () {
    final fixture = TestFixture();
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

    test('detects unused dependencies in dependencies section', () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'http': '^1.1.2',
          'path': '^1.8.3',
        },
      );

      // Only import 'path' in lib/main.dart
      fixture.createFile('lib/main.dart',
          "import 'package:path/path.dart';\nvoid main() {}\n");

      final analyzer = DependencyAnalyzer();
      final result = await analyzer.analyze();

      expect(result.dependencies.length, equals(2));

      final httpDep = result.dependencies
          .firstWhere((DependencyInfo d) => d.name == 'http');
      expect(httpDep.status, equals(DependencyStatus.unused));
      expect(httpDep.needsAction, isTrue);

      final pathDep = result.dependencies
          .firstWhere((DependencyInfo d) => d.name == 'path');
      expect(pathDep.status, equals(DependencyStatus.used));
      expect(pathDep.needsAction, isFalse);
    });

    test('detects dependency used only in tests as misplaced (testOnly)',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'test_helper': '^1.0.0',
        },
      );

      fixture.createFile('test/some_test.dart',
          "import 'package:test_helper/test_helper.dart';\nvoid main() {}\n");

      final analyzer = DependencyAnalyzer();
      final result = await analyzer.analyze();

      final dep = result.dependencies
          .firstWhere((DependencyInfo d) => d.name == 'test_helper');
      expect(dep.status, equals(DependencyStatus.testOnly));
      expect(dep.section, equals(DependencySection.dependencies));
      expect(dep.recommendation, equals('Move to dev_dependencies'));
    });

    test('detects duplicate dependencies in both sections', () async {
      fixture.createFile('pubspec.yaml', '''
name: duplicate_test
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  shared_pkg: ^1.0.0
dev_dependencies:
  shared_pkg: ^2.0.0
''');

      final analyzer = DependencyAnalyzer();
      final result = await analyzer.analyze();

      expect(result.duplicates.map((DuplicateDependency d) => d.name),
          contains('shared_pkg'));
    });

    test('detects packages used via conditional export and import stubs',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'google_mlkit_text_recognition': '^0.13.0',
          'ml_kit_web': '^1.0.0',
          'unused_pkg': '^1.0.0',
        },
      );

      fixture.createFile('lib/ml_kit_stub.dart', 'class MlKitStub {}\n');
      fixture.createFile('lib/ml_kit.dart', '''
export 'ml_kit_stub.dart'
    if (dart.library.io) 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart'
    if (dart.library.js_interop) 'package:ml_kit_web/ml_kit_web.dart';
''');

      final analyzer = DependencyAnalyzer();
      final result = await analyzer.analyze();

      final mlKitDep = result.dependencies.firstWhere(
          (DependencyInfo d) => d.name == 'google_mlkit_text_recognition');
      expect(mlKitDep.status, equals(DependencyStatus.used));
      expect(mlKitDep.needsAction, isFalse);

      final webDep = result.dependencies
          .firstWhere((DependencyInfo d) => d.name == 'ml_kit_web');
      expect(webDep.status, equals(DependencyStatus.used));
      expect(webDep.needsAction, isFalse);

      final unusedDep = result.dependencies
          .firstWhere((DependencyInfo d) => d.name == 'unused_pkg');
      expect(unusedDep.status, equals(DependencyStatus.unused));
    });
  });
}
