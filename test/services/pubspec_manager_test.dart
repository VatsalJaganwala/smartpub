import 'dart:io';
import 'package:smartpub/services/pubspec_manager.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('PubspecManager', () {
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

    test('reads pubspec.yaml data correctly', () async {
      fixture.createPubspec(
        name: 'test_pkg',
        dependencies: <String, String>{'path': '^1.8.0'},
      );

      final data = await PubspecManager.readPubspec();
      expect(data.originalContent, contains('test_pkg'));
      expect(data.yaml['name'], equals('test_pkg'));
    });

    test('removes dependency cleanly from pubspec.yaml', () async {
      fixture.createPubspec(
        name: 'test_pkg',
        dependencies: <String, String>{
          'unused_dep': '^1.0.0',
          'keep_dep': '^2.0.0',
        },
      );

      final changes = <DependencyChange>[
        DependencyChange(
          packageName: 'unused_dep',
          action: ChangeAction.remove,
        ),
      ];

      final success = await PubspecManager.applyChanges(changes);
      expect(success, isTrue);

      final updatedContent = await File('pubspec.yaml').readAsString();
      expect(updatedContent, isNot(contains('unused_dep')));
      expect(updatedContent, contains('keep_dep'));
    });

    test('moves dependency from dependencies to dev_dependencies', () async {
      fixture.createPubspec(
        name: 'test_pkg',
        dependencies: <String, String>{
          'test_tool': '^1.0.0',
        },
        devDependencies: <String, String>{
          'flutter_lints': '^3.0.0',
        },
      );

      final changes = <DependencyChange>[
        DependencyChange(
          packageName: 'test_tool',
          action: ChangeAction.moveToDevDependencies,
        ),
      ];

      final success = await PubspecManager.applyChanges(changes);
      expect(success, isTrue);

      final updatedContent = await File('pubspec.yaml').readAsString();
      final devDepIdx = updatedContent.indexOf('dev_dependencies:');
      final toolIdx = updatedContent.indexOf('test_tool:');

      expect(toolIdx, greaterThan(devDepIdx));
    });
  });
}
