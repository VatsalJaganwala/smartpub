/// CLI Output Formatter
///
/// Handles colored and structured output for the SmartPub CLI tool.
/// Provides consistent formatting for analysis results and user feedback.
library;

import 'package:ansicolor/ansicolor.dart';
import '../core/analyzer.dart';
import '../core/config.dart';
import '../core/models/asset_info.dart';
import '../core/models/dependency_info.dart';
import '../core/models/unused_file_info.dart';

/// CLI output formatter class
class CLIOutput {
  CLIOutput({this.noColor = false}) {
    if (noColor) {
      ansiColorDisabled = true;
    }
  }

  /// Whether colors are disabled
  final bool noColor;

  /// Print package header for workspace / multi-package runs
  void printPackageHeader(String packageName, {String? packagePath}) {
    final String label = packagePath != null && packagePath != '.'
        ? '📦 Package: $packageName ($packagePath)'
        : '📦 Package: $packageName';

    if (!ansiColorDisabled) {
      final AnsiPen pen = AnsiPen()..cyan(bold: true);
      print(pen('\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━'));
      print(pen(label));
      print(pen('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━'));
    } else {
      print('\n--- $label ---');
    }
  }

  /// Print analysis results in dry-run format
  void printDryRunResults(AnalysisResult result) {
    _printSectionHeader('Analysis Results (Dry Run)');

    if (!result.hasIssues) {
      _printSuccess(
          'No issues found! All dependencies are properly organized.');
      return;
    }

    // Print used dependencies
    if (result.usedDependencies.isNotEmpty) {
      _printSubHeader('${OutputConfig.usedIndicator} Used Dependencies');
      for (final dep in result.usedDependencies) {
        _printDependency(dep, OutputConfig.usedIndicator);
      }
      print('');
    }

    // Print test-only dependencies that need moving to dev_dependencies (over-promoted)
    final overPromoted = result.testOnlyDependencies
        .where((DependencyInfo dep) =>
            dep.section == DependencySection.dependencies)
        .toList();

    if (overPromoted.isNotEmpty) {
      _printSubHeader(
          '${OutputConfig.testOnlyIndicator} Move to dev_dependencies');
      for (final dep in overPromoted) {
        _printDependency(dep, OutputConfig.testOnlyIndicator);
      }
      print('');
    }

    // Print under-promoted dependencies that need moving to dependencies
    final underPromoted = result.testOnlyDependencies
        .where((DependencyInfo dep) =>
            dep.section == DependencySection.devDependencies)
        .toList();

    if (underPromoted.isNotEmpty) {
      _printSubHeader('${OutputConfig.testOnlyIndicator} Move to dependencies');
      for (final dep in underPromoted) {
        _printDependency(dep, OutputConfig.testOnlyIndicator);
      }
      print('');
    }

    // Print unused dependencies
    if (result.unusedDependencies.isNotEmpty) {
      _printSubHeader('${OutputConfig.unusedIndicator} Unused Dependencies');
      for (final dep in result.unusedDependencies) {
        _printDependency(dep, OutputConfig.unusedIndicator);
      }
      print('');
    }

    // Print duplicates
    if (result.duplicates.isNotEmpty) {
      _printSubHeader('${OutputConfig.warningEmoji} Duplicate Dependencies');
      for (final duplicate in result.duplicates) {
        final versionInfo = duplicate.hasVersionConflict
            ? ' (${duplicate.dependenciesVersion} vs ${duplicate.devDependenciesVersion})'
            : '';
        _printWarning(
            '${duplicate.name}$versionInfo - ${duplicate.recommendationMessage}');
      }
      print('');
    }

    // Print missing dependencies
    if (result.missing.isNotEmpty) {
      _printSubHeader(
          '${OutputConfig.errorEmoji} Missing Dependencies (used in code but not declared in pubspec.yaml)');
      for (final dep in result.missing) {
        _printMissingDependency(dep);
      }
      print('');
    }

    // Print summary
    _printSummary(result);
  }

  /// Print a dependency with status indicator
  void _printDependency(DependencyInfo dep, String indicator) {
    final message = '$indicator ${dep.name} - ${dep.usageDescription}';

    if (!ansiColorDisabled) {
      AnsiPen pen;
      switch (dep.status) {
        case DependencyStatus.used:
          pen = AnsiPen()..green();
          break;
        case DependencyStatus.testOnly:
          pen = AnsiPen()..yellow();
          break;
        case DependencyStatus.unused:
          pen = AnsiPen()..red();
          break;
      }
      print(pen(message));
    } else {
      print(message);
    }
  }

  /// Print a missing dependency
  void _printMissingDependency(MissingDependency dep) {
    final message =
        '${OutputConfig.errorEmoji} ${dep.name} - ${dep.usageDescription} (add to pubspec.yaml)';
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..red();
      print(pen(message));
    } else {
      print(message);
    }
  }

  /// Print section header
  void _printSectionHeader(String title) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..blue(bold: true);
      print(pen('\n┌${'─' * (title.length + 2)}┐'));
      print(pen('│ $title │'));
      print(pen('└${'─' * (title.length + 2)}┘\n'));
    } else {
      print('\n=== $title ===\n');
    }
  }

  /// Print sub-header
  void _printSubHeader(String title) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..cyan(bold: true);
      print(pen(title));
    } else {
      print(title);
    }
  }

  /// Print success message
  void _printSuccess(String message) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..green();
      print(pen('${OutputConfig.successEmoji} $message'));
    } else {
      print('SUCCESS: $message');
    }
  }

  /// Print warning message
  void _printWarning(String message) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..yellow();
      print(pen('${OutputConfig.warningEmoji} $message'));
    } else {
      print('${OutputConfig.warningPrefix} $message');
    }
  }

  /// Print error message
  void printError(String message) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..red();
      print(pen('${OutputConfig.errorEmoji} $message'));
    } else {
      print('${OutputConfig.errorPrefix} $message');
    }
  }

  /// Print info message
  void printInfo(String message) {
    if (!ansiColorDisabled) {
      final pen = AnsiPen()..blue();
      print(pen('${OutputConfig.infoEmoji} $message'));
    } else {
      print('${OutputConfig.infoPrefix} $message');
    }
  }

  /// Print analysis summary
  void _printSummary(AnalysisResult result) {
    _printSubHeader('Summary');

    print('Total dependencies scanned: ${result.totalScanned}');
    print('Used dependencies: ${result.usedDependencies.length}');
    print('Test-only dependencies: ${result.testOnlyDependencies.length}');
    print('Unused dependencies: ${result.unusedDependencies.length}');

    if (result.duplicates.isNotEmpty) {
      print('Duplicate dependencies: ${result.duplicates.length}');
    }

    if (result.missing.isNotEmpty) {
      print('Missing dependencies: ${result.missing.length}');
    }

    if (result.hasIssues) {
      final issueCount = result.testOnlyDependencies.length +
          result.unusedDependencies.length +
          result.duplicates.length +
          result.missing.length;

      _printWarning('$issueCount issue(s) found that can be fixed or resolved');
    } else {
      _printSuccess('No issues found!');
    }
  }

  /// Print backup creation success message
  void printBackupCreated() {
    if (!ansiColorDisabled) {
      final green = AnsiPen()..green();
      print(green('💾 Backup created: ${FileConfig.backupFile}'));
    } else {
      print('Backup created: ${FileConfig.backupFile}');
    }
  }

  /// Print backup restoration success message
  void printBackupRestored() {
    if (!ansiColorDisabled) {
      final green = AnsiPen()..green();
      print(green(
          '${OutputConfig.successEmoji} Restored ${FileConfig.pubspecFile} from backup'));
    } else {
      print('SUCCESS: Restored ${FileConfig.pubspecFile} from backup');
    }
  }

  /// Print success message
  void printSuccess(String message) {
    if (!ansiColorDisabled) {
      final green = AnsiPen()..green();
      print(green('${OutputConfig.successEmoji} $message'));
    } else {
      print('SUCCESS: $message');
    }
  }

  /// Print warning message
  void printWarning(String message) {
    if (!ansiColorDisabled) {
      final yellow = AnsiPen()..yellow();
      print(yellow('${OutputConfig.warningEmoji} $message'));
    } else {
      print('WARNING: $message');
    }
  }

  /// Print unused files analysis results
  void printUnusedFiles(UnusedFilesResult result) {
    _printSectionHeader('Unused Files Analysis');

    print('Scanned ${result.totalFilesScanned} Dart file(s) across lib/.');
    print(
        'Identified ${result.entrypoints.length} entrypoint(s) as reachability roots.');
    print('');

    if (!result.hasUnusedFiles) {
      _printSuccess(
          'No unused files found! All files in lib/ are reachable from entrypoints.');
      return;
    }

    _printSubHeader(
        '${OutputConfig.warningEmoji} Found ${result.unusedFiles.length} unused Dart file(s):');
    for (final file in result.unusedFiles) {
      final lineInfo = '${file.lineCount} line(s) · ${file.formattedSize}';
      if (!ansiColorDisabled) {
        final red = AnsiPen()..red();
        final gray = AnsiPen()..gray(level: 0.7);
        print('  ${red(file.path)} ${gray('($lineInfo)')}');
      } else {
        print('  ${file.path} ($lineInfo)');
      }
    }

    print('');
    _printWarning(
        'Total dead code: ${result.totalDeadLines} lines (~${result.formattedDeadSize})');
  }

  /// Print asset hygiene results (unused assets and missing declarations)
  void printAssets(AssetScanResult result) {
    _printSectionHeader('Asset Analysis');

    print(
        'Discovered ${result.totalAssetCount} asset file(s) (${result.formattedTotalSize} total).');
    print('');

    if (result.missingDeclarations.isNotEmpty) {
      if (!ansiColorDisabled) {
        final red = AnsiPen()..red(bold: true);
        print(red('🚨 Missing Asset Declarations in pubspec.yaml:'));
      } else {
        print('ERROR: Missing Asset Declarations in pubspec.yaml:');
      }

      for (final missing in result.missingDeclarations) {
        final refStr = missing.references.isNotEmpty
            ? '  used in ${missing.references.first.filePath}:${missing.references.first.lineNumber}'
            : '';
        final status = missing.existsOnDisk
            ? '(Warning: Present on disk but missing from pubspec.yaml; will throw in release builds!)'
            : '(Error: File not found on disk; broken reference!)';

        if (!ansiColorDisabled) {
          final yellow = AnsiPen()..yellow();
          final gray = AnsiPen()..gray(level: 0.7);
          print('  ${yellow(missing.assetPath)}$refStr');
          print('    ${gray(status)}');
        } else {
          print('  ${missing.assetPath}$refStr');
          print('    $status');
        }
      }
      print('');
    }

    if (result.unusedAssets.isNotEmpty) {
      if (!ansiColorDisabled) {
        final yellow = AnsiPen()..yellow(bold: true);
        print(yellow('⚠️  Unused Assets (never referenced in code):'));
      } else {
        print('WARNING: Unused Assets (never referenced in code):');
      }

      for (final asset in result.unusedAssets) {
        final variantInfo = asset.variants.isNotEmpty
            ? ' [+${asset.variants.length} variant(s)]'
            : '';
        final sizeInfo = '(${asset.formattedSize}$variantInfo)';
        if (!ansiColorDisabled) {
          final gray = AnsiPen()..gray(level: 0.7);
          print('  ${asset.logicalPath.padRight(40)} ${gray(sizeInfo)}');
        } else {
          print('  ${asset.logicalPath.padRight(40)} $sizeInfo');
        }
      }
      print('');
      _printWarning('Potential bundle savings: ~${result.formattedSavings}');
    }

    if (!result.hasViolations) {
      _printSuccess(
          'All assets are properly declared in pubspec.yaml and referenced in code!');
    }
  }
}
