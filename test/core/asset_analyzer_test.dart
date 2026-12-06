import 'package:smartpub/core/asset_analyzer.dart';
import 'package:smartpub/core/models/smartpub_config.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('AssetAnalyzer', () {
    late TestFixture fixture;

    setUp(() async {
      fixture = TestFixture();
      await fixture.init();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('returns clean result on pure Dart project without assets', () async {
      fixture.createPubspec(name: 'pure_dart');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isFalse);
      expect(result.allAssets, isEmpty);
      expect(result.unusedAssets, isEmpty);
      expect(result.missingDeclarations, isEmpty);
    });

    test('detects unused asset when file is never referenced in code',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/images/
''');

      fixture.createFile('assets/images/unused_banner.png', 'fake_png_data');
      fixture.createFile('assets/images/used_logo.png', 'fake_logo_data');
      fixture.createFile('lib/main.dart', '''
import 'package:flutter/material.dart';

void main() {
  final image = Image.asset('assets/images/used_logo.png');
}
''');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isTrue);
      expect(result.allAssets.length, equals(2));
      expect(result.unusedAssets.length, equals(1));
      expect(result.unusedAssets.first.logicalPath,
          equals('assets/images/unused_banner.png'));
      expect(result.unusedAssets.first.isUsed, isFalse);
      expect(result.unusedAssets.first.totalSizeBytes, greaterThan(0));
      expect(result.potentialSavingsBytes, greaterThan(0));
    });

    test('handles resolution variants (2.0x, 3.0x) correctly', () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/icons/
''');

      // Base asset + variants for icon (used)
      fixture.createFile('assets/icons/star.png', 'base');
      fixture.createFile('assets/icons/2.0x/star.png', 'variant_2x');
      fixture.createFile('assets/icons/3.0x/star.png', 'variant_3x');

      // Base asset + variant for unreferenced icon (unused)
      fixture.createFile('assets/icons/trash.png', 'trash_base');
      fixture.createFile('assets/icons/2.0x/trash.png', 'trash_2x');

      fixture.createFile('lib/main.dart', '''
void main() {
  const icon = 'assets/icons/star.png';
}
''');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.allAssets.length, equals(2));

      // star.png is used, variants are attached
      final starAsset = result.allAssets
          .firstWhere((a) => a.logicalPath.contains('star.png'));
      expect(starAsset.isUsed, isTrue);
      expect(starAsset.variants.length, equals(2));

      // trash.png is unused
      expect(result.unusedAssets.length, equals(1));
      final trashAsset = result.unusedAssets.first;
      expect(trashAsset.logicalPath, equals('assets/icons/trash.png'));
      expect(trashAsset.variants.length, equals(1));
      expect(trashAsset.variants.first.ratio, equals('2.0x'));
      // Total size includes base + 2.0x variant
      expect(trashAsset.totalSizeBytes,
          equals('trash_base'.length + 'trash_2x'.length));
    });

    test('detects missing asset declaration in pubspec.yaml', () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/images/
''');

      // File exists on disk, but under assets/icons/, not covered by pubspec
      fixture.createFile('assets/icons/alarm.svg', '<svg></svg>');

      // File does not exist on disk at all
      fixture.createFile('lib/main.dart', '''
void main() {
  final a = 'assets/icons/alarm.svg';
  final b = 'assets/images/missing_on_disk.png';
}
''');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.hasViolations, isTrue);
      expect(result.missingDeclarations.length, equals(1));

      final alarmMissing = result.missingDeclarations.first;
      expect(alarmMissing.assetPath, equals('assets/icons/alarm.svg'));
      expect(alarmMissing.existsOnDisk, isTrue);
      expect(alarmMissing.references.length, equals(1));
      expect(alarmMissing.references.first.filePath, equals('lib/main.dart'));
    });

    test(
        'directory declaration in pubspec does not cover nested subdirectories',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/
''');

      // In Flutter, `assets/` only bundles direct files in `assets/`, not `assets/deep/nested.png`
      fixture.createFile('assets/deep/nested.png', 'nested_img');
      fixture.createFile('lib/main.dart', '''
void main() {
  final deep = 'assets/deep/nested.png';
}
''');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.missingDeclarations.length, equals(1));
      expect(result.missingDeclarations.first.assetPath,
          equals('assets/deep/nested.png'));
    });

    test('ignores hidden files and respects excludeAssets config', () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/
''');

      fixture.createFile('assets/.DS_Store', 'junk');
      fixture.createFile('assets/.gitkeep', '');
      fixture.createFile('assets/README.md', '# Assets');
      fixture.createFile('assets/custom_ignored.png', 'data');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final config = SmartpubConfig(
        excludeAssets: const <String>['assets/custom_ignored.png'],
      );

      final analyzer = AssetAnalyzer(
        projectPath: fixture.tempDir.path,
        config: config,
      );
      final result = await analyzer.analyze();

      // Only assets found should be none because .DS_Store, .gitkeep, README.md, and custom_ignored are ignored
      expect(result.allAssets, isEmpty);
      expect(result.unusedAssets, isEmpty);
    });

    test('deleteFromDisk deletes primary asset and variants', () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/icons/
''');

      final baseFile =
          fixture.createFile('assets/icons/trash.png', 'trash_base');
      final variantFile =
          fixture.createFile('assets/icons/2.0x/trash.png', 'trash_2x');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedAssets.length, equals(1));
      final unused = result.unusedAssets.first;

      final count = await unused.deleteFromDisk(fixture.tempDir.path);
      expect(count, equals(2));
      expect(baseFile.existsSync(), isFalse);
      expect(variantFile.existsSync(), isFalse);
    });

    test(
        'recognizes fonts declared in flutter: fonts: referenced by family name',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: font_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  fonts:
    - family: CustomFont
      fonts:
        - asset: assets/fonts/CustomFont-Regular.ttf
        - asset: assets/fonts/CustomFont-Bold.ttf
''');

      fixture.createFile(
          'assets/fonts/CustomFont-Regular.ttf', 'font_data_reg');
      fixture.createFile('assets/fonts/CustomFont-Bold.ttf', 'font_data_bold');
      fixture.createFile('lib/main.dart', '''
import 'package:flutter/material.dart';
const textStyle = TextStyle(fontFamily: 'CustomFont');
''');

      final analyzer = AssetAnalyzer(projectPath: fixture.tempDir.path);
      final result = await analyzer.analyze();

      expect(result.unusedAssets, isEmpty);
      expect(result.allAssets.length, equals(2));
      expect(result.missingDeclarations, isEmpty);
    });
  });
}
