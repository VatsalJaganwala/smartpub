/// Apply Service
///
/// Handles automatic application of dependency fixes including removing unused
/// dependencies and moving misplaced ones while creating safety backups.
library;

import '../core/analyzer.dart';
import '../core/config.dart';
import '../core/models/dependency_info.dart';
import '../services/backup_service.dart';
import '../services/pubspec_manager.dart';

/// Service for applying dependency fixes
class ApplyService {
  /// Apply all recommended fixes automatically
  static Future<ApplyResult> applyFixes(
    AnalysisResult analysisResult, {
    String projectPath = '.',
  }) async {
    final changes = <DependencyChange>[];
    final appliedChanges = <String>[];

    try {
      // Create backup before making changes
      final backupCreated = await BackupService.createBackup(projectPath);
      if (!backupCreated) {
        return ApplyResult(
          success: false,
          error: 'Failed to create backup',
          changes: <String>[],
        );
      }

      // Generate changes for unused dependencies
      for (final dep in analysisResult.unusedDependencies) {
        changes.add(DependencyChange(
          packageName: dep.name,
          action: ChangeAction.remove,
        ));
        appliedChanges.add('Removed unused dependency: ${dep.name}');
      }

      // Generate changes for misplaced dependencies (over-promoted)
      final misplacedDeps = analysisResult.testOnlyDependencies
          .where((DependencyInfo dep) =>
              dep.section == DependencySection.dependencies)
          .toList();

      for (final dep in misplacedDeps) {
        changes.add(DependencyChange(
          packageName: dep.name,
          action: ChangeAction.moveToDevDependencies,
        ));
        appliedChanges.add('Moved to dev_dependencies: ${dep.name}');
      }

      // Generate changes for under-promoted dependencies
      final underPromotedDeps = analysisResult.testOnlyDependencies
          .where((DependencyInfo dep) =>
              dep.section == DependencySection.devDependencies)
          .toList();

      for (final dep in underPromotedDeps) {
        changes.add(DependencyChange(
          packageName: dep.name,
          action: ChangeAction.moveToDependencies,
        ));
        appliedChanges.add('Moved to dependencies: ${dep.name}');
      }

      // Generate changes for duplicate dependencies
      for (final duplicate in analysisResult.duplicates) {
        if (duplicate.recommendedSection == DependencySection.dependencies) {
          // Remove from dev_dependencies, keep in dependencies
          changes.add(DependencyChange(
            packageName: duplicate.name,
            action: ChangeAction.removeFromDevDependencies,
          ));
          appliedChanges.add(
              'Removed duplicate from dev_dependencies: ${duplicate.name}');
        } else {
          // Remove from dependencies, keep in dev_dependencies
          changes.add(DependencyChange(
            packageName: duplicate.name,
            action: ChangeAction.removeFromDependencies,
          ));
          appliedChanges
              .add('Removed duplicate from dependencies: ${duplicate.name}');
        }
      }

      // Apply changes if any
      if (changes.isNotEmpty) {
        final success = await PubspecManager.applyChanges(changes, projectPath);
        if (!success) {
          // Restore backup if apply failed
          await BackupService.restoreFromBackup(projectPath);
          return ApplyResult(
            success: false,
            error: 'Failed to apply changes - backup restored',
            changes: <String>[],
          );
        }
      }

      return ApplyResult(
        success: true,
        changes: appliedChanges,
        backupCreated: backupCreated,
      );
    } catch (e) {
      // Restore backup on error
      await BackupService.restoreFromBackup(projectPath);
      return ApplyResult(
        success: false,
        error: 'Error applying changes: $e',
        changes: <String>[],
      );
    }
  }

  /// Apply specific changes interactively
  static Future<ApplyResult> applyInteractive(
    AnalysisResult analysisResult,
    Future<bool> Function(String message) promptUser, {
    String projectPath = '.',
  }) async {
    final changes = <DependencyChange>[];
    final appliedChanges = <String>[];

    try {
      // Create backup before making changes
      final backupCreated = await BackupService.createBackup(projectPath);
      if (!backupCreated) {
        return ApplyResult(
          success: false,
          error: 'Failed to create backup',
          changes: <String>[],
        );
      }

      // Prompt for unused dependencies
      for (final dep in analysisResult.unusedDependencies) {
        final shouldRemove = await promptUser(
            '${OutputConfig.unusedIndicator} ${dep.name} — unused dependency. Remove it? [Y/n]');

        if (shouldRemove) {
          changes.add(DependencyChange(
            packageName: dep.name,
            action: ChangeAction.remove,
          ));
          appliedChanges.add('Removed unused dependency: ${dep.name}');
        }
      }

      // Prompt for misplaced dependencies (over-promoted)
      final misplacedDeps = analysisResult.testOnlyDependencies
          .where((DependencyInfo dep) =>
              dep.section == DependencySection.dependencies)
          .toList();

      for (final dep in misplacedDeps) {
        final shouldMove = await promptUser(
            '${OutputConfig.testOnlyIndicator} ${dep.name} — ${dep.usageDescription}. Move to dev_dependencies? [Y/n]');

        if (shouldMove) {
          changes.add(DependencyChange(
            packageName: dep.name,
            action: ChangeAction.moveToDevDependencies,
          ));
          appliedChanges.add('Moved to dev_dependencies: ${dep.name}');
        }
      }

      // Prompt for under-promoted dependencies
      final underPromotedDeps = analysisResult.testOnlyDependencies
          .where((DependencyInfo dep) =>
              dep.section == DependencySection.devDependencies)
          .toList();

      for (final dep in underPromotedDeps) {
        final shouldMove = await promptUser(
            '${OutputConfig.testOnlyIndicator} ${dep.name} — ${dep.usageDescription}. Move to dependencies? [Y/n]');

        if (shouldMove) {
          changes.add(DependencyChange(
            packageName: dep.name,
            action: ChangeAction.moveToDependencies,
          ));
          appliedChanges.add('Moved to dependencies: ${dep.name}');
        }
      }

      // Prompt for duplicate dependencies
      for (final duplicate in analysisResult.duplicates) {
        final versionInfo = duplicate.hasVersionConflict
            ? ' (versions: ${duplicate.dependenciesVersion} vs ${duplicate.devDependenciesVersion})'
            : '';

        final shouldFix = await promptUser(
            '${OutputConfig.warningEmoji} ${duplicate.name}$versionInfo — duplicate. ${duplicate.recommendationMessage}? [Y/n]');

        if (shouldFix) {
          if (duplicate.recommendedSection == DependencySection.dependencies) {
            changes.add(DependencyChange(
              packageName: duplicate.name,
              action: ChangeAction.removeFromDevDependencies,
            ));
            appliedChanges.add(
                'Removed duplicate from dev_dependencies: ${duplicate.name}');
          } else {
            changes.add(DependencyChange(
              packageName: duplicate.name,
              action: ChangeAction.removeFromDependencies,
            ));
            appliedChanges
                .add('Removed duplicate from dependencies: ${duplicate.name}');
          }
        }
      }

      // Apply changes if any
      if (changes.isNotEmpty) {
        final success = await PubspecManager.applyChanges(changes, projectPath);
        if (!success) {
          // Restore backup if apply failed
          await BackupService.restoreFromBackup(projectPath);
          return ApplyResult(
            success: false,
            error: 'Failed to apply changes - backup restored',
            changes: <String>[],
          );
        }
      }

      return ApplyResult(
        success: true,
        changes: appliedChanges,
        backupCreated: backupCreated,
      );
    } catch (e) {
      // Restore backup on error
      await BackupService.restoreFromBackup(projectPath);
      return ApplyResult(
        success: false,
        error: 'Error applying changes: $e',
        changes: <String>[],
      );
    }
  }

  /// Preview changes without applying them
  static List<String> previewChanges(AnalysisResult analysisResult) {
    final changes = <String>[];

    // Preview unused dependency removals
    for (final dep in analysisResult.unusedDependencies) {
      changes.add('Would remove unused dependency: ${dep.name}');
    }

    // Preview misplaced dependency moves (over-promoted)
    final misplacedDeps = analysisResult.testOnlyDependencies
        .where((DependencyInfo dep) =>
            dep.section == DependencySection.dependencies)
        .toList();

    for (final dep in misplacedDeps) {
      changes.add(
          'Would move to dev_dependencies: ${dep.name} (${dep.usageDescription})');
    }

    // Preview under-promoted dependency moves
    final underPromotedDeps = analysisResult.testOnlyDependencies
        .where((DependencyInfo dep) =>
            dep.section == DependencySection.devDependencies)
        .toList();

    for (final dep in underPromotedDeps) {
      changes.add(
          'Would move to dependencies: ${dep.name} (${dep.usageDescription})');
    }

    // Preview duplicate dependency fixes
    for (final duplicate in analysisResult.duplicates) {
      if (duplicate.recommendedSection == DependencySection.dependencies) {
        changes.add(
            'Would remove duplicate from dev_dependencies: ${duplicate.name} (${duplicate.recommendationMessage})');
      } else {
        changes.add(
            'Would remove duplicate from dependencies: ${duplicate.name} (${duplicate.recommendationMessage})');
      }
    }

    return changes;
  }
}

/// Result of applying dependency changes
class ApplyResult {
  ApplyResult({
    required this.success,
    required this.changes,
    this.error,
    this.backupCreated = false,
  });
  final bool success;
  final String? error;
  final List<String> changes;
  final bool backupCreated;

  /// Whether any changes were made
  bool get hasChanges => changes.isNotEmpty;

  /// Number of changes applied
  int get changeCount => changes.length;
}
