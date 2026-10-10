import 'dart:io';
import 'package:smartpub/services/backup_service.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

void main() {
  group('BackupService', () {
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

    test('creates backup and appends to .gitignore', () async {
      fixture.createPubspec(name: 'backup_test_app');
      fixture.createFile('.gitignore', 'build/\n.dart_tool/\n');

      final success = await BackupService.createBackup();
      expect(success, isTrue);
      expect(BackupService.backupExists(), isTrue);

      final gitignoreContent = await File('.gitignore').readAsString();
      expect(gitignoreContent, contains('*.bak'));
    });

    test('restores original pubspec from backup', () async {
      fixture.createPubspec(name: 'original_app');
      await BackupService.createBackup();

      // Mutate pubspec
      fixture.createPubspec(name: 'mutated_app');
      final mutatedContent = await File('pubspec.yaml').readAsString();
      expect(mutatedContent, contains('mutated_app'));

      // Restore
      final restoreResult = await BackupService.restoreFromBackup();
      expect(restoreResult.status, equals(RestoreStatus.success));

      final restoredContent = await File('pubspec.yaml').readAsString();
      expect(restoredContent, contains('original_app'));
    });

    test('returns noBackup status when no backup file exists', () async {
      final restoreResult = await BackupService.restoreFromBackup();
      expect(restoreResult.status, equals(RestoreStatus.noBackup));
      expect(restoreResult.message, contains('No backup file found'));
    });
  });
}
