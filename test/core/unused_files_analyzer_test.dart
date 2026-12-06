import 'package:smartpub/core/models/smartpub_config.dart';
import 'package:smartpub/core/unused_files_analyzer.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('UnusedFilesAnalyzer', () {
    late TestFixture fixture;

    setUp(() async {
      fixture = TestFixture();
      await fixture.init();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('detects unused file in lib/ when not imported from main.dart',
        () async {
      fixture.createPubspec(name: 'sample_app');

      // Entrypoint
      fixture.createFile('lib/main.dart', '''
import 'used_service.dart';

void main() {
  UsedService().run();
}
''');

      // Used file
      fixture.createFile('lib/used_service.dart', '''
class UsedService {
  void run() {}
}
''');

      // Dead / Unused file
      fixture.createFile('lib/dead_screen.dart', '''
class DeadScreen {
  void render() {}
}
''');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasUnusedFiles, isTrue);
      expect(result.unusedFiles.length, equals(1));
      expect(result.unusedFiles.first.path, equals('lib/dead_screen.dart'));
      expect(result.unusedFiles.first.lineCount, greaterThan(0));
      expect(result.unusedFiles.first.byteSize, greaterThan(0));
    });

    test('marks file as reachable via relative nested and package self-imports',
        () async {
      fixture.createPubspec(name: 'my_pkg');

      fixture.createFile('lib/main.dart', '''
import 'services/auth_service.dart';
void main() {}
''');

      // Relative import to helper
      fixture.createFile('lib/services/auth_service.dart', '''
import '../utils/crypto_helper.dart';
import 'package:my_pkg/models/user.dart';
class AuthService {}
''');

      fixture.createFile('lib/utils/crypto_helper.dart', '''
class CryptoHelper {}
''');

      fixture.createFile('lib/models/user.dart', '''
class User {}
''');

      // Unused file
      fixture.createFile('lib/services/old_auth.dart', '''
class OldAuth {}
''');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedFiles.length, equals(1));
      expect(
          result.unusedFiles.first.path, equals('lib/services/old_auth.dart'));
      expect(result.scannedFiles, contains('lib/utils/crypto_helper.dart'));
      expect(result.scannedFiles, contains('lib/models/user.dart'));
    });

    test('treats files imported in test/ or bin/ as reachable', () async {
      fixture.createPubspec(name: 'my_app');

      fixture.createFile('lib/main.dart', 'void main() {}');

      // Used only in bin/
      fixture.createFile('bin/tool.dart', '''
import 'package:my_app/cli_helper.dart';
void main() {}
''');
      fixture.createFile('lib/cli_helper.dart', 'class CliHelper {}');

      // Used only in test/
      fixture.createFile('test/unit_test.dart', '''
import 'package:my_app/mock_service.dart';
void main() {}
''');
      fixture.createFile('lib/mock_service.dart', 'class MockService {}');

      // Truly unused
      fixture.createFile('lib/forgotten.dart', 'class Forgotten {}');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedFiles.length, equals(1));
      expect(result.unusedFiles.first.path, equals('lib/forgotten.dart'));
    });

    test(
        'recognizes library barrel file (lib/<packageName>.dart) as entrypoint',
        () async {
      fixture.createPubspec(name: 'my_library');

      fixture.createFile('lib/my_library.dart', '''
export 'src/core.dart';
export 'src/utils.dart';
''');
      fixture.createFile('lib/src/core.dart', 'class Core {}');
      fixture.createFile('lib/src/utils.dart', 'class Utils {}');
      fixture.createFile('lib/src/orphaned.dart', 'class Orphaned {}');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedFiles.length, equals(1));
      expect(result.unusedFiles.first.path, equals('lib/src/orphaned.dart'));
    });

    test('handles part and part-of files properly', () async {
      fixture.createPubspec(name: 'my_app');

      fixture.createFile('lib/main.dart', '''
import 'model.dart';
void main() {}
''');

      fixture.createFile('lib/model.dart', '''
part 'model_extension.dart';
class Model {}
''');

      fixture.createFile('lib/model_extension.dart', '''
part of 'model.dart';
extension ModelExt on Model {}
''');

      // Unused file
      fixture.createFile('lib/unused_part.dart', '''
part of 'unreachable.dart';
''');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedFiles.length, equals(1));
      expect(result.unusedFiles.first.path, equals('lib/unused_part.dart'));
    });

    test('ignores generated files (*.g.dart, *.freezed.dart)', () async {
      fixture.createPubspec(name: 'my_app');

      fixture.createFile('lib/main.dart', 'void main() {}');
      fixture.createFile('lib/models/user.g.dart', '// generated code');
      fixture.createFile('lib/models/user.freezed.dart', '// generated code');
      fixture.createFile('lib/models/user.mocks.dart', '// generated code');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedFiles, isEmpty);
    });

    test('respects config exclusions and custom entrypoints', () async {
      fixture.createPubspec(name: 'my_app');

      fixture.createFile('lib/custom_entry.dart', '''
import 'secret_helper.dart';
void main() {}
''');
      fixture.createFile('lib/secret_helper.dart', 'class Secret {}');
      fixture.createFile('lib/legacy/old_view.dart', 'class OldView {}');
      fixture.createFile('lib/dead.dart', 'class Dead {}');

      final config = SmartpubConfig(
        exclude: const ['lib/legacy/**'],
        entrypoints: const ['lib/custom_entry.dart'],
      );

      final analyzer = UnusedFilesAnalyzer(
        projectPath: fixture.tempDir.path,
        config: config,
      );
      final result = await analyzer.analyze();

      // dead.dart is unused; old_view.dart is excluded; secret_helper is reached from custom_entry
      expect(result.unusedFiles.length, equals(1));
      expect(result.unusedFiles.first.path, equals('lib/dead.dart'));
    });

    test('handles circular imports without infinite loop', () async {
      fixture.createPubspec(name: 'my_app');

      fixture.createFile('lib/main.dart', '''
import 'a.dart';
void main() {}
''');
      fixture.createFile('lib/a.dart', '''
import 'b.dart';
class A {}
''');
      fixture.createFile('lib/b.dart', '''
import 'a.dart';
class B {}
''');

      // Unused cycle
      fixture.createFile('lib/c.dart', '''
import 'd.dart';
class C {}
''');
      fixture.createFile('lib/d.dart', '''
import 'c.dart';
class D {}
''');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      final paths = result.unusedFiles.map((f) => f.path).toSet();
      expect(paths, contains('lib/c.dart'));
      expect(paths, contains('lib/d.dart'));
      expect(paths, isNot(contains('lib/a.dart')));
      expect(paths, isNot(contains('lib/b.dart')));
    });

    test('treats files in conditional export or import as reachable', () async {
      fixture.createPubspec(name: 'my_pkg');
      fixture.createFile('lib/my_pkg.dart', '''
export 'src/default.dart'
    if (dart.library.io) 'src/io_impl.dart'
    if (dart.library.html) 'src/web_impl.dart';
''');
      fixture.createFile('lib/src/default.dart', 'class DefaultImpl {}');
      fixture.createFile('lib/src/io_impl.dart', 'class IoImpl {}');
      fixture.createFile('lib/src/web_impl.dart', 'class WebImpl {}');
      fixture.createFile('lib/src/unrelated.dart', 'class Unrelated {}');

      final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      final paths = result.unusedFiles.map((f) => f.path).toSet();
      expect(paths, contains('lib/src/unrelated.dart'));
      expect(paths, isNot(contains('lib/src/default.dart')));
      expect(paths, isNot(contains('lib/src/io_impl.dart')));
      expect(paths, isNot(contains('lib/src/web_impl.dart')));
    });

    group('False Positive 1: Federated Flutter Plugin Metadata Entrypoints',
        () {
      test(
          'recognizes platform implementation declared via fileName in pubspec.yaml',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: battery_plus
environment:
  sdk: '>=3.0.0 <4.0.0'
flutter:
  plugin:
    platforms:
      web:
        pluginClass: BatteryPlusWebPlugin
        fileName: src/battery_plus_web.dart
''');
        fixture.createFile('lib/battery_plus.dart', '''
export 'src/battery_plus_common.dart';
''');
        fixture.createFile(
            'lib/src/battery_plus_common.dart', 'class BatteryPlusCommon {}');
        fixture.createFile('lib/src/battery_plus_web.dart', '''
class BatteryPlusWebPlugin {
  static void registerWith(dynamic registrar) {}
}
''');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles, isEmpty);
        expect(result.entrypoints, contains('lib/src/battery_plus_web.dart'));
      });

      test(
          'recognizes platform implementation declared via dartPluginClass in pubspec.yaml',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: custom_plugin
environment:
  sdk: '>=3.0.0 <4.0.0'
flutter:
  plugin:
    platforms:
      linux:
        dartPluginClass: CustomLinuxPlugin
''');
        fixture.createFile('lib/custom_plugin.dart', 'class CustomPlugin {}');
        fixture.createFile('lib/src/linux_impl.dart', '''
class CustomLinuxPlugin {
  static void registerWith() {}
}
''');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles, isEmpty);
        expect(result.entrypoints, contains('lib/src/linux_impl.dart'));
      });

      test(
          'still detects unregistered platform implementation file in lib/src/ as unused',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: battery_plus
environment:
  sdk: '>=3.0.0 <4.0.0'
flutter:
  plugin:
    platforms:
      web:
        fileName: src/battery_plus_web.dart
''');
        fixture.createFile('lib/battery_plus.dart', 'class BatteryPlus {}');
        fixture.createFile(
            'lib/src/battery_plus_web.dart', 'class BatteryPlusWebPlugin {}');
        fixture.createFile('lib/src/unregistered_windows.dart',
            'class UnregisteredWindowsPlugin {}');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles.length, equals(1));
        expect(result.unusedFiles.first.path,
            equals('lib/src/unregistered_windows.dart'));
      });

      test('handles malformed or incomplete plugin metadata gracefully',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: broken_plugin
environment:
  sdk: '>=3.0.0 <4.0.0'
flutter:
  plugin:
    platforms: "not_a_map_value"
''');
        fixture.createFile('lib/broken_plugin.dart', 'class BrokenPlugin {}');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles, isEmpty);
      });
    });

    group('False Positive 2: Public Dart Subdirectory Entrypoints', () {
      test(
          'recognizes lib/experimental/persist.dart with export as public entrypoint without top-level re-export',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: riverpod
environment:
  sdk: '>=3.0.0 <4.0.0'
''');
        fixture.createFile('lib/riverpod.dart', '''
export 'src/core.dart';
''');
        fixture.createFile('lib/src/core.dart', 'class Core {}');
        fixture.createFile('lib/src/internals.dart', '''
class StorageOptions {}
class PersistedData {}
''');
        fixture.createFile('lib/experimental/persist.dart', '''
export '../src/internals.dart'
    show
        StorageOptions,
        PersistedData;
''');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles, isEmpty);
        expect(result.entrypoints, contains('lib/experimental/persist.dart'));
      });

      test(
          'still detects genuinely dead file in lib/src/ when subpath entrypoint exists',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: riverpod
environment:
  sdk: '>=3.0.0 <4.0.0'
''');
        fixture.createFile('lib/riverpod.dart', "export 'src/core.dart';");
        fixture.createFile('lib/src/core.dart', 'class Core {}');
        fixture.createFile('lib/src/internals.dart', 'class Internals {}');
        fixture.createFile(
            'lib/experimental/persist.dart', "export '../src/internals.dart';");
        fixture.createFile(
            'lib/src/dead_abandoned.dart', 'class DeadAbandoned {}');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles.length, equals(1));
        expect(result.unusedFiles.first.path,
            equals('lib/src/dead_abandoned.dart'));
      });

      test(
          'recognizes explicit library directive in public subpath as entrypoint',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: complex_pkg
environment:
  sdk: '>=3.0.0 <4.0.0'
''');
        fixture.createFile('lib/complex_pkg.dart', 'class ComplexPkg {}');
        fixture.createFile('lib/src/internal.dart', 'class Internal {}');
        fixture.createFile('lib/testing/fixtures.dart', '''
library complex_pkg.testing.fixtures;

class FixtureHelper {}
''');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.entrypoints, contains('lib/testing/fixtures.dart'));
        expect(result.unusedFiles.map((f) => f.path),
            isNot(contains('lib/testing/fixtures.dart')));
        // Unimported internal file in src/ is correctly reported as dead
        expect(result.unusedFiles.length, equals(1));
        expect(result.unusedFiles.first.path, equals('lib/src/internal.dart'));
      });

      test(
          'flags unreachable files in application subdirectories that lack export/library directives',
          () async {
        fixture.createFile('pubspec.yaml', '''
name: my_app
environment:
  sdk: '>=3.0.0 <4.0.0'
''');
        fixture.createFile('lib/main.dart', '''
import 'screens/home_screen.dart';
void main() {}
''');
        fixture.createFile(
            'lib/screens/home_screen.dart', 'class HomeScreen {}');
        fixture.createFile(
            'lib/screens/dead_screen.dart', 'class DeadScreen {}');

        final analyzer = UnusedFilesAnalyzer(projectPath: fixture.tempDir.path);
        final result = await analyzer.analyze();

        expect(result.unusedFiles.length, equals(1));
        expect(result.unusedFiles.first.path,
            equals('lib/screens/dead_screen.dart'));
      });
    });
  });
}
