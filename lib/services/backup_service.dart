/// Safety Backup Service
///
/// Handles creating and restoring backups of pubspec.yaml files to ensure
/// safe dependency modifications with the ability to revert changes.
library;

import 'dart:io';
import 'package:path/path.dart' as path;
import '../core/config.dart';

/// Service for managing pubspec.yaml backups
class BackupService {
  /// Create a backup of the current pubspec.yaml file
  /// Returns true if backup was created successfully
  static Future<bool> createBackup([String projectPath = '.']) async {
    try {
      final String pubspecPath = path.join(projectPath, FileConfig.pubspecFile);
      final String backupPath = path.join(projectPath, FileConfig.backupFile);
      final File pubspecFile = File(pubspecPath);

      // Check if pubspec.yaml exists
      if (!pubspecFile.existsSync()) {
        throw Exception('$pubspecPath not found');
      }

      // Create backup by copying the file
      await pubspecFile.copy(backupPath);

      // Automatically add .bak to .gitignore if it exists
      await _addToGitignore(projectPath);

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Automatically append *.bak to .gitignore if it exists
  static Future<void> _addToGitignore([String projectPath = '.']) async {
    try {
      final File gitignore = File(path.join(projectPath, '.gitignore'));
      final File rootGitignore = File('.gitignore');
      final File targetGitignore =
          gitignore.existsSync() ? gitignore : rootGitignore;
      if (!targetGitignore.existsSync()) return;

      final content = await targetGitignore.readAsString();

      // Check if it already ignores .bak files
      if (content.contains('*.bak') ||
          content.contains(FileConfig.backupFile)) {
        return;
      }

      // Append to the end of the file
      final newline = content.isNotEmpty && !content.endsWith('\n') ? '\n' : '';
      await targetGitignore.writeAsString(
        '$newline\n# SmartPub safety backups\n*.bak\n',
        mode: FileMode.append,
      );
    } catch (_) {
      // Silently fail - this is a convenience feature, shouldn't break backup
    }
  }

  /// Restore pubspec.yaml from backup.
  ///
  /// Returns a [BackupRestoreResult] that distinguishes between:
  /// - [RestoreStatus.success] — restored successfully
  /// - [RestoreStatus.noBackup] — no backup file exists (exit 2 in CLI)
  /// - [RestoreStatus.ioError] — backup exists but copy failed (exit 2 in CLI)
  static Future<BackupRestoreResult> restoreFromBackup([
    String projectPath = '.',
  ]) async {
    final String backupPath = path.join(projectPath, FileConfig.backupFile);
    final String pubspecPath = path.join(projectPath, FileConfig.pubspecFile);
    final File backupFile = File(backupPath);

    if (!backupFile.existsSync()) {
      return BackupRestoreResult(
        RestoreStatus.noBackup,
        'No backup file found ($backupPath). '
        'Run smartpub clean first to create one.',
      );
    }

    try {
      await backupFile.copy(pubspecPath);
      return const BackupRestoreResult(RestoreStatus.success);
    } catch (e) {
      return BackupRestoreResult(RestoreStatus.ioError, 'Restore failed: $e');
    }
  }

  /// Check if a backup file exists
  static bool backupExists([String projectPath = '.']) =>
      File(path.join(projectPath, FileConfig.backupFile)).existsSync();

  /// Delete the backup file
  /// Returns true if deletion was successful
  static Future<bool> deleteBackup([String projectPath = '.']) async {
    try {
      final File backupFile =
          File(path.join(projectPath, FileConfig.backupFile));

      if (backupFile.existsSync()) {
        await backupFile.delete();
      }

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Get backup file information
  static Future<BackupInfo?> getBackupInfo() async {
    try {
      final backupFile = File(FileConfig.backupFile);

      if (!backupFile.existsSync()) {
        return null;
      }

      final stat = await backupFile.stat();
      final size = stat.size;
      final modified = stat.modified;

      return BackupInfo(
        path: FileConfig.backupFile,
        size: size,
        lastModified: modified,
      );
    } catch (e) {
      return null;
    }
  }

  /// Create a timestamped backup (for multiple backups)
  static Future<String?> createTimestampedBackup() async {
    try {
      final pubspecFile = File(FileConfig.pubspecFile);

      if (!pubspecFile.existsSync()) {
        throw Exception('${FileConfig.pubspecFile} not found');
      }

      // Create timestamped backup filename
      final timestamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final timestampedBackupPath =
          '${FileConfig.pubspecFile}.backup.$timestamp';

      // Create backup
      await pubspecFile.copy(timestampedBackupPath);

      return timestampedBackupPath;
    } catch (e) {
      return null;
    }
  }

  /// List all backup files in the current directory
  static List<String> listBackups() {
    final directory = Directory.current;
    final backups = <String>[];

    try {
      final files = directory.listSync();

      for (final file in files) {
        if (file is File) {
          final filename = path.basename(file.path);
          if (filename.startsWith('${FileConfig.pubspecFile}.backup') ||
              filename == FileConfig.backupFile) {
            backups.add(filename);
          }
        }
      }

      // Sort by modification time (newest first)
      backups.sort((String a, String b) {
        final fileA = File(a);
        final fileB = File(b);
        return fileB.lastModifiedSync().compareTo(fileA.lastModifiedSync());
      });
    } catch (e) {
      // Return empty list if error occurs
    }

    return backups;
  }
}

/// Status of a restore operation
enum RestoreStatus {
  /// Restore completed successfully
  success,

  /// No backup file exists — user needs to run `smartpub clean` first
  noBackup,

  /// An IO/filesystem error occurred during the restore
  ioError,
}

/// Result returned by [BackupService.restoreFromBackup]
class BackupRestoreResult {
  const BackupRestoreResult(this.status, [this.message]);

  final RestoreStatus status;

  /// Human-readable description (populated for [RestoreStatus.noBackup] and
  /// [RestoreStatus.ioError]).
  final String? message;

  bool get isSuccess => status == RestoreStatus.success;
}

/// Information about a backup file
class BackupInfo {
  BackupInfo({
    required this.path,
    required this.size,
    required this.lastModified,
  });

  /// Path to the backup file
  final String path;

  /// Size of the backup file in bytes
  final int size;

  /// Last modified timestamp
  final DateTime lastModified;

  /// Get human-readable file size
  String get formattedSize {
    if (size < 1024) return '${size}B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)}KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  /// Get formatted last modified time
  String get formattedLastModified {
    final now = DateTime.now();
    final difference = now.difference(lastModified);

    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    if (difference.inDays < 1) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';

    return '${lastModified.day}/${lastModified.month}/${lastModified.year}';
  }
}
