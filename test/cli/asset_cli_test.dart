import 'dart:io';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('Asset Hygiene CLI Integration', () {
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

    test('exits 0 when no asset violations exist', () async {
      fixture.createFile('pubspec.yaml', '''
name: clean_app
environment:
  sdk: ">=3.0.0 <4.0.0"
''');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'assets'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(), contains('Asset Analysis'));
      expect(result.stdout.toString(),
          contains('All assets are properly declared'));
    });

    test('exits 1 on unused assets by default and prints potential savings',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/images/
''');

      fixture.createFile('assets/images/unused_banner.png', 'fake_data_123');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'assets'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(1));
      expect(result.stdout.toString(),
          contains('assets/images/unused_banner.png'));
      expect(result.stdout.toString(), contains('Unused Assets'));
      expect(result.stdout.toString(), contains('Potential bundle savings:'));
    });

    test('exits 0 with --no-fail-on-violations even when unused assets exist',
        () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/images/
''');

      fixture.createFile('assets/images/unused_banner.png', 'fake_data_123');
      fixture.createFile('lib/main.dart', 'void main() {}');

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'assets', '--no-fail-on-violations'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(result.stdout.toString(),
          contains('assets/images/unused_banner.png'));
      expect(result.stdout.toString(), contains('--no-fail-on-violations'));
    });

    test('deletes unused assets when passed --delete flag', () async {
      fixture.createFile('pubspec.yaml', '''
name: flutter_app
environment:
  sdk: ">=3.0.0 <4.0.0"
flutter:
  assets:
    - assets/icons/
''');

      final baseFile =
          fixture.createFile('assets/icons/trash.png', 'trash_data');
      final variantFile =
          fixture.createFile('assets/icons/2.0x/trash.png', 'trash_2x_data');
      fixture.createFile('lib/main.dart', 'void main() {}');

      expect(baseFile.existsSync(), isTrue);
      expect(variantFile.existsSync(), isTrue);

      final result = await Process.run(
        'dart',
        <String>[smartpubBin, 'assets', '--delete'],
        workingDirectory: fixture.tempDir.path,
      );

      expect(result.exitCode, equals(0));
      expect(
          result.stdout.toString(), contains('Deleted 2 unused asset file(s)'));
      expect(baseFile.existsSync(), isFalse);
      expect(variantFile.existsSync(), isFalse);
    });
  });
}
