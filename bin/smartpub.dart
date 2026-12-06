#!/usr/bin/env dart

/// SmartPub CLI - Flutter Dependency Analyzer
///
/// Simple command-line interface for dependency management
library;

import 'dart:io';

import 'package:ansicolor/ansicolor.dart';
import 'package:args/args.dart';
import 'package:path/path.dart' as path;
import 'package:smartpub/categorization/gems_integration.dart';
import 'package:smartpub/categorization/grouping_service.dart';
import 'package:smartpub/core/analyzer.dart';
import 'package:smartpub/core/asset_analyzer.dart';
import 'package:smartpub/core/config.dart';
import 'package:smartpub/core/dead_code_analyzer.dart';
import 'package:smartpub/core/models/asset_info.dart';
import 'package:smartpub/core/models/dead_code_info.dart';
import 'package:smartpub/core/models/dependency_info.dart';
import 'package:smartpub/core/models/smartpub_config.dart';
import 'package:smartpub/core/models/transitive_info.dart';
import 'package:smartpub/core/models/unused_file_info.dart';
import 'package:smartpub/core/strings.dart';
import 'package:smartpub/core/transitive_analyzer.dart';
import 'package:smartpub/core/unused_files_analyzer.dart';
import 'package:smartpub/core/workspace.dart';
import 'package:smartpub/services/apply_service.dart';
import 'package:smartpub/services/backup_service.dart';
import 'package:smartpub/services/update_checker.dart';
import 'package:smartpub/ui/cli_output.dart';
import 'package:smartpub/ui/interactive_grouping_service.dart';
import 'package:smartpub/ui/interactive_service.dart';
import 'package:smartpub/ui/loader.dart';

import 'package:smartpub/ui/menu_selector.dart';

void main(List<String> arguments) async {
  await AppConfig.initialize();

  final SmartPubCLI cli = SmartPubCLI();
  await cli.run(arguments);
}

/// Main CLI handler
class SmartPubCLI {
  SmartPubCLI();

  CLIOutput _output = CLIOutput();

  /// Run the CLI with given arguments
  Future<void> run(List<String> arguments) async {
    final ArgParser parser = _buildParser();
    final ArgResults args;

    try {
      args = parser.parse(arguments);
    } on FormatException catch (e) {
      _output.printError('Invalid arguments: ${e.message}');
      print('');
      _printHelp();
      exit(ExitCodes.invalidArguments);
    }

    try {
      // Handle system commands first (these run alone)
      if (args['help'] == true) {
        _printHelp();
        return;
      }

      if (args['version'] == true) {
        _printVersion();
        return;
      }

      // Disable colors if requested
      if (args['no-color'] == true) {
        _output = CLIOutput(noColor: true);
      }

      String command = args.rest.isEmpty ? '' : args.rest.first;
      bool apply = args['apply'] == true;
      bool interactive = args['interactive'] == true;
      bool deleteFiles = args['delete'] == true;

      // If user typed `smartpub` without commands in an interactive terminal,
      // present the arrow-key multi-option selector menu.
      if (command.isEmpty) {
        if (stdin.hasTerminal && !apply && !interactive && !deleteFiles) {
          final MenuItem? selection = await _promptInteractiveMenu();
          if (selection == null || selection.id == 'exit') {
            exit(ExitCodes.success);
          }
          switch (selection.id) {
            case 'check':
              command = 'check';
              break;
            case 'clean':
              command = 'clean';
              break;
            case 'clean_interactive':
              command = 'clean';
              interactive = true;
              break;
            case 'group':
              command = 'group';
              break;
            case 'group_apply':
              command = 'group';
              apply = true;
              break;
            case 'files':
              command = 'files';
              break;
            case 'files_delete':
              command = 'files';
              deleteFiles = true;
              break;
            case 'assets':
              command = 'assets';
              break;
            case 'assets_delete':
              command = 'assets';
              deleteFiles = true;
              break;
            case 'transitives':
              command = 'transitives';
              break;
            case 'deadcode':
              command = 'deadcode';
              break;
            case 'restore':
              command = 'restore';
              break;
            case 'init':
              command = 'init';
              break;
            case 'update':
              command = 'update';
              break;
          }
        } else {
          // Default to 'check' in non-interactive CI or when flags were passed
          command = 'check';
        }
      }

      final String? directoryArg = (args['directory'] as String?)?.trim();
      final String targetDirectory =
          directoryArg != null && directoryArg.isNotEmpty ? directoryArg : '.';

      final Directory targetDir = Directory(targetDirectory);
      if (!targetDir.existsSync()) {
        _output.printError('Directory not found: $targetDirectory');
        exit(ExitCodes.toolError);
      }

      // Handle system commands (these run alone)
      if (command == 'restore') {
        await _restoreBackup(targetDirectory);
        return;
      }

      if (command == 'update') {
        await _updateSmartPub();
        return;
      }

      if (command == 'init') {
        await _handleInit(targetDirectory);
        return;
      }

      final String? configPath = args['config'] as String?;

      // Load config
      final SmartpubConfig config =
          SmartpubConfig.load(targetDirectory, configPath: configPath);

      // CLI flag overrides config file default
      final bool failOnViolations = args['no-fail-on-violations'] == true
          ? false
          : config.failOnViolations;

      if (args['declarations'] == true && command == 'check') {
        command = 'deadcode';
      }

      // Validate command + option combinations
      _validateUsage(command, apply, interactive, deleteFiles: deleteFiles);

      String? targetPackage;
      if (command == 'why') {
        if (args.rest.length > 1) {
          targetPackage = args.rest[1].trim();
        } else {
          _output.printError(
              '❌ Please specify a package to query: smartpub why <package_name>');
          exit(ExitCodes.invalidArguments);
        }
      }

      // Route to appropriate handler
      await _handleCommand(
        command,
        apply,
        interactive,
        config,
        targetDirectory: targetDirectory,
        configPath: configPath,
        failOnViolations: failOnViolations,
        deleteFiles: deleteFiles,
        targetPackage: targetPackage,
      );
    } on Exception catch (e) {
      _output.printError('Error: $e');
      exit(ExitCodes.toolError);
    }
  }

  /// Build argument parser
  ArgParser _buildParser() {
    return ArgParser()
      ..addFlag('help',
          abbr: 'h', help: 'Show help information', negatable: false)
      ..addFlag('version',
          abbr: 'v', help: 'Show version information', negatable: false)
      ..addFlag('apply', help: 'Apply changes automatically', negatable: false)
      ..addFlag('interactive',
          help: 'Review and confirm changes interactively', negatable: false)
      ..addFlag('delete',
          help: 'Safely delete unused files from disk', negatable: false)
      ..addFlag('no-color', help: 'Disable colored output', negatable: false)
      ..addFlag(
        'no-fail-on-violations',
        help:
            'Exit 0 even when violations are found (warn-only mode for CI migration).\n'
            'By default smartpub exits 1 when violations are detected.',
        negatable: false,
      )
      ..addFlag(
        'declarations',
        help: 'Check for unused declarations and dead elements',
        negatable: false,
      )
      ..addOption(
        'config',
        help: 'Path to custom config file (default: smartpub.yaml)',
      )
      ..addOption(
        'directory',
        abbr: 'C',
        help: 'Run in this subdirectory or workspace package',
      );
  }

  /// Validate command and option combinations
  void _validateUsage(String command, bool apply, bool interactive,
      {bool deleteFiles = false}) {
    // --apply and --interactive cannot be used together
    if (apply && interactive) {
      _output.printError('❌ Cannot use --apply and --interactive together');
      print(
          '   Choose one: auto mode (--apply) or interactive mode (--interactive)');
      exit(ExitCodes.invalidArguments);
    }

    // check does not support --apply or --interactive
    if (command == 'check') {
      if (apply) {
        _output.printError('❌ --apply cannot be used with check');
        print('   Use: smartpub clean --apply');
        exit(ExitCodes.invalidArguments);
      }
      if (interactive) {
        _output.printError('❌ --interactive cannot be used with check');
        print('   Use: smartpub clean --interactive');
        exit(ExitCodes.invalidArguments);
      }
    }

    // files does not support --apply or --interactive
    if (command == 'files') {
      if (apply) {
        _output.printError('❌ --apply cannot be used with files');
        print('   Use: smartpub files --delete');
        exit(ExitCodes.invalidArguments);
      }
      if (interactive) {
        _output.printError('❌ --interactive cannot be used with files');
        print('   Use: smartpub files --delete');
        exit(ExitCodes.invalidArguments);
      }
    }

    // assets does not support --apply or --interactive
    if (command == 'assets') {
      if (apply) {
        _output.printError('❌ --apply cannot be used with assets');
        print('   Use: smartpub assets --delete');
        exit(ExitCodes.invalidArguments);
      }
      if (interactive) {
        _output.printError('❌ --interactive cannot be used with assets');
        print('   Use: smartpub assets --delete');
        exit(ExitCodes.invalidArguments);
      }
    }

    // why does not support --apply, --interactive, or --delete
    if (command == 'why') {
      if (apply || interactive || deleteFiles) {
        _output.printError('❌ why does not accept mutation flags');
        print('   Use: smartpub why <package_name>');
        exit(ExitCodes.invalidArguments);
      }
    }

    // transitives does not support --apply or --interactive
    if (command == 'transitives') {
      if (apply || interactive) {
        _output.printError(
            '❌ --apply or --interactive cannot be used with transitives');
        print('   Use: smartpub transitives');
        exit(ExitCodes.invalidArguments);
      }
    }

    if (command == 'deadcode') {
      if (apply || interactive || deleteFiles) {
        _output.printError(
            '❌ --apply, --interactive, or --delete cannot be used with deadcode');
        print('   Use: smartpub deadcode');
        exit(ExitCodes.invalidArguments);
      }
    }

    // Validate command exists
    if (![
      'check',
      'clean',
      'group',
      'restore',
      'update',
      'init',
      'files',
      'assets',
      'why',
      'transitives',
      'deadcode'
    ].contains(command)) {
      _output.printError('❌ Unknown command: $command');
      print(
          '   Valid commands: check, clean, group, init, restore, update, files, assets, why, transitives, deadcode');
      exit(ExitCodes.invalidArguments);
    }
  }

  /// Present interactive arrow-key menu to the user
  Future<MenuItem?> _promptInteractiveMenu() async {
    print(Strings.appTitle);
    print('');

    const List<MenuItem> menuOptions = <MenuItem>[
      MenuItem(
        id: 'check',
        icon: '🔍',
        label: 'Check Dependencies',
        description: 'Preview unused, missing & misplaced packages (safe)',
      ),
      MenuItem(
        id: 'clean',
        icon: '🧹',
        label: 'Clean Dependencies',
        description: 'Auto-remove unused & relocate dev_dependencies',
      ),
      MenuItem(
        id: 'clean_interactive',
        icon: '🤝',
        label: 'Interactive Cleanup',
        description: 'Review and confirm package removals one by one',
      ),
      MenuItem(
        id: 'group',
        icon: '🗂️',
        label: 'Categorize & Group',
        description: 'Preview functional grouping (FlutterGems categories)',
      ),
      MenuItem(
        id: 'group_apply',
        icon: '🚀',
        label: 'Apply Categorization',
        description: 'Reorganize pubspec.yaml into clean categorized sections',
      ),
      MenuItem(
        id: 'files',
        icon: '📄',
        label: 'Unused Files',
        description: 'Detect unreachable dead .dart files in lib/',
      ),
      MenuItem(
        id: 'assets',
        icon: '📦',
        label: 'Asset Hygiene',
        description:
            'Detect unreferenced assets and missing pubspec declarations',
      ),
      MenuItem(
        id: 'transitives',
        icon: '🌳',
        label: 'Transitive Dependencies',
        description:
            'Check for undeclared transitive dependencies imported in code',
      ),
      MenuItem(
        id: 'deadcode',
        icon: '💀',
        label: 'Dead Code & Declarations',
        description:
            'Detect unused functions, dead variables & unreachable code',
      ),
      MenuItem(
        id: 'restore',
        icon: '⏪',
        label: 'Restore Backup',
        description: 'Revert pubspec.yaml from latest backup (.bak)',
      ),
      MenuItem(
        id: 'init',
        icon: '⚙️',
        label: 'Initialize Config',
        description: 'Create default smartpub.yaml configuration file',
      ),
      MenuItem(
        id: 'update',
        icon: '🔄',
        label: 'Check for Updates',
        description: 'Update SmartPub to the latest pub.dev release',
      ),
      MenuItem(
        id: 'exit',
        icon: '🚪',
        label: 'Exit',
        description: 'Exit without making any changes',
      ),
    ];

    return MenuSelector.prompt(
      promptMessage: 'What would you like to do?',
      items: menuOptions,
      noColor: _output.noColor,
    );
  }

  /// Handle the command
  Future<void> _handleCommand(
    String command,
    bool apply,
    bool interactive,
    SmartpubConfig config, {
    required String targetDirectory,
    String? configPath,
    bool failOnViolations = true,
    bool deleteFiles = false,
    String? targetPackage,
  }) async {
    print(Strings.appTitle);
    print('');

    // Check for updates (silently, non-blocking)
    await _checkForUpdatesQuietly();

    // Print intent message
    _printIntent(command, apply, interactive, deleteFiles: deleteFiles);

    // Resolve packages to process
    final List<String> packages =
        PubWorkspace.resolvePackagesToAnalyze(targetDirectory);

    // Workspace mode: multiple packages (workspace root)
    if (packages.length > 1) {
      if (command == 'check') {
        bool hasAnyViolations = false;

        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final DependencyAnalyzer analyzer =
              DependencyAnalyzer(projectPath: pkg, config: pkgConfig);
          final AnalysisResult result = await analyzer.analyze();
          _output.printDryRunResults(result);

          if (result.hasIssues) {
            hasAnyViolations = true;
          }
        }

        print('');
        if (!hasAnyViolations) {
          _output.printInfo(Strings.noIssuesFound);
          exit(ExitCodes.success);
        } else {
          _output.printInfo('💡 To remove unused dependencies: smartpub clean');
          _output.printInfo(
              '💡 To review changes first: smartpub clean --interactive');

          if (failOnViolations) {
            exit(ExitCodes.violationsFound);
          } else {
            _output.printInfo(
                '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
            exit(ExitCodes.success);
          }
        }
      } else if (command == 'clean') {
        bool anyIssuesFound = false;
        bool anyFailed = false;

        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final DependencyAnalyzer analyzer =
              DependencyAnalyzer(projectPath: pkg, config: pkgConfig);
          final AnalysisResult result = await analyzer.analyze();
          _output.printDryRunResults(result);

          if (result.hasIssues) {
            anyIssuesFound = true;
            print('');
            if (interactive) {
              final ApplyResult applyResult =
                  await ApplyService.applyInteractive(
                result,
                InteractiveService.promptYesNo,
                projectPath: pkg,
              );
              if (applyResult.success) {
                _output.printSuccess('✅ $pkgName: pubspec.yaml updated');
              } else {
                anyFailed = true;
                _output
                    .printError(applyResult.error ?? 'Failed to apply changes');
              }
            } else {
              _output.printInfo(Strings.autoApplyingFixes);
              final ApplyResult applyResult = await ApplyService.applyFixes(
                result,
                projectPath: pkg,
              );
              if (applyResult.success) {
                _output.printSuccess('✅ $pkgName: pubspec.yaml updated');
              } else {
                anyFailed = true;
                _output
                    .printError(applyResult.error ?? 'Failed to apply changes');
              }
            }
          }
        }

        if (!anyIssuesFound) {
          _output.printInfo(Strings.noIssuesFound);
          exit(ExitCodes.success);
        }
        if (anyFailed) {
          exit(ExitCodes.violationsFound);
        }
        exit(ExitCodes.success);
      } else if (command == 'files') {
        bool hasAnyUnused = false;

        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final UnusedFilesAnalyzer analyzer =
              UnusedFilesAnalyzer(projectPath: pkg, config: pkgConfig);
          final UnusedFilesResult result = await analyzer.analyze();
          _output.printUnusedFiles(result);

          if (result.hasUnusedFiles) {
            hasAnyUnused = true;
            if (deleteFiles) {
              int deletedCount = 0;
              for (final file in result.unusedFiles) {
                final f = File(path.join(pkg, file.path));
                if (f.existsSync()) {
                  f.deleteSync();
                  _output.printSuccess('Deleted: ${file.path}');
                  deletedCount++;
                }
              }
              _output.printSuccess(
                  'Deleted $deletedCount unused file(s) in $pkgName.');
            }
          }
        }

        print('');
        if (!hasAnyUnused || deleteFiles) {
          exit(ExitCodes.success);
        }

        _output.printInfo(
            '💡 To delete these dead files: smartpub files --delete');
        if (failOnViolations) {
          exit(ExitCodes.violationsFound);
        } else {
          _output.printInfo(
              '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
          exit(ExitCodes.success);
        }
      } else if (command == 'assets') {
        bool hasAnyViolations = false;

        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final AssetAnalyzer analyzer =
              AssetAnalyzer(projectPath: pkg, config: pkgConfig);
          final AssetScanResult result = await analyzer.analyze();
          _output.printAssets(result);

          if (result.hasViolations) {
            hasAnyViolations = true;
            if (deleteFiles) {
              int deletedCount = 0;
              for (final asset in result.unusedAssets) {
                deletedCount += await asset.deleteFromDisk(pkg);
              }
              _output.printSuccess(
                  'Deleted $deletedCount unused asset file(s) in $pkgName.');
            }
          }
        }

        print('');
        if (!hasAnyViolations || deleteFiles) {
          exit(ExitCodes.success);
        }

        _output
            .printInfo('💡 To delete unused assets: smartpub assets --delete');
        if (failOnViolations) {
          exit(ExitCodes.violationsFound);
        } else {
          _output.printInfo(
              '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
          exit(ExitCodes.success);
        }
      } else if (command == 'why') {
        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final TransitiveAnalyzer analyzer =
              TransitiveAnalyzer(projectPath: pkg, config: pkgConfig);
          final TransitiveAnalysisResult result =
              await analyzer.analyze(targetPackage: targetPackage);
          final TransitiveUsageInfo? info = result.allPackages[targetPackage];
          if (info == null) {
            _output.printInfo(
                'Package \'$targetPackage\' is not in the dependency graph of $pkgName.');
          } else {
            _output.printTransitiveExplanation(info);
          }
        }
        exit(ExitCodes.success);
      } else if (command == 'transitives') {
        bool hasAnyViolations = false;
        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final TransitiveAnalyzer analyzer =
              TransitiveAnalyzer(projectPath: pkg, config: pkgConfig);
          final TransitiveAnalysisResult result = await analyzer.analyze();
          _output.printTransitiveAnalysis(result);

          if (result.hasViolations) {
            hasAnyViolations = true;
          }
        }

        print('');
        if (!hasAnyViolations) {
          exit(ExitCodes.success);
        }

        if (failOnViolations) {
          exit(ExitCodes.violationsFound);
        } else {
          _output.printInfo(
              '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
          exit(ExitCodes.success);
        }
      } else if (command == 'deadcode') {
        bool hasAnyViolations = false;
        for (final String pkg in packages) {
          final SmartpubConfig pkgConfig =
              SmartpubConfig.load(pkg, configPath: configPath);
          final String pkgName = PubWorkspace.getPackageName(pkg);
          _output.printPackageHeader(pkgName, packagePath: pkg);

          final DeadCodeAnalyzer analyzer =
              DeadCodeAnalyzer(projectPath: pkg, config: pkgConfig);
          final DeadCodeResult result = await analyzer.analyze();
          _output.printDeadCodeAnalysis(result);

          if (result.hasDeadCode) {
            hasAnyViolations = true;
          }
        }

        print('');
        if (!hasAnyViolations) {
          exit(ExitCodes.success);
        }

        if (failOnViolations) {
          exit(ExitCodes.violationsFound);
        } else {
          _output.printInfo(
              '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
          exit(ExitCodes.success);
        }
      }
    }

    // Single package mode (regular package or -C sub-package)
    final String pkg = packages.first;
    if (pkg != '.') {
      final String pkgName = PubWorkspace.getPackageName(pkg);
      _output.printPackageHeader(pkgName, packagePath: pkg);
    }

    if (command == 'files') {
      await _handleFiles(
        pkg,
        config,
        deleteFiles: deleteFiles,
        failOnViolations: failOnViolations,
      );
      return;
    }

    if (command == 'assets') {
      await _handleAssets(
        pkg,
        config,
        deleteFiles: deleteFiles,
        failOnViolations: failOnViolations,
      );
      return;
    }

    if (command == 'why') {
      await _handleWhy(
        pkg,
        targetPackage!,
        config,
        failOnViolations: failOnViolations,
      );
      return;
    }

    if (command == 'transitives') {
      await _handleTransitives(
        pkg,
        config,
        failOnViolations: failOnViolations,
      );
      return;
    }

    if (command == 'deadcode') {
      await _handleDeadCode(
        pkg,
        config,
        failOnViolations: failOnViolations,
      );
      return;
    }

    _output.printInfo(Strings.scanningDependencies);
    final DependencyAnalyzer analyzer =
        DependencyAnalyzer(projectPath: pkg, config: config);
    final AnalysisResult result = await analyzer.analyze();

    // Route to command handler
    switch (command) {
      case 'check':
        await _handleCheck(result, failOnViolations: failOnViolations);
        break;
      case 'clean':
        await _handleClean(result, interactive, projectPath: pkg);
        break;
      case 'group':
        await _handleGroup(result, apply, interactive, projectPath: pkg);
        break;
    }
  }

  /// Check for updates quietly and notify user if available
  Future<void> _checkForUpdatesQuietly() async {
    try {
      // Only check if globally installed
      final bool isGlobal = await UpdateChecker.isGloballyInstalled();
      if (!isGlobal) return;

      // Check for updates with timeout (use cache for speed)
      final UpdateInfo updateInfo = await UpdateChecker.checkForUpdates()
          .timeout(const Duration(seconds: 2));

      // Show update notification in a green box
      if (updateInfo.hasUpdate) {
        _printUpdateNotification(updateInfo.latestVersion);
      }
    } catch (e) {
      // Silently fail - don't interrupt user's workflow
      // This includes timeout, network errors, or no update available
    }
  }

  /// Print update notification in a green box
  void _printUpdateNotification(String version) {
    final String message = '🆕 Update available: $version';
    final String instruction = 'Run: smartpub update';
    final int maxLength = message.length > instruction.length
        ? message.length
        : instruction.length;
    final String border = '═' * (maxLength + 2);

    if (!_output.noColor) {
      final AnsiPen green = AnsiPen()..green(bold: true);
      print(green('╔$border╗'));
      print(green('║ ${message.padRight(maxLength)} ║'));
      print(green('║ ${instruction.padRight(maxLength)} ║'));
      print(green('╚$border╝'));
    } else {
      print('┌${'─' * (maxLength + 2)}┐');
      print('│ ${message.padRight(maxLength)} │');
      print('│ ${instruction.padRight(maxLength)} │');
      print('└${'─' * (maxLength + 2)}┘');
    }
    print('');
  }

  /// Print what the command will do
  void _printIntent(String command, bool apply, bool interactive,
      {bool deleteFiles = false}) {
    if (command == 'check') {
      _output.printInfo(
          '🔍 Previewing unused dependencies (no changes will be made)');
    } else if (command == 'clean') {
      if (interactive) {
        _output.printInfo('🤝 Interactive cleanup mode');
      } else {
        _output.printInfo('🧹 Removing unused dependencies');
      }
    } else if (command == 'group') {
      if (apply) {
        _output.printInfo('🗂️  Applying dependency categorization');
      } else if (interactive) {
        _output.printInfo('🤝 Interactive categorization mode');
      } else {
        _output.printInfo('🗂️  Previewing dependency categorization');
      }
    } else if (command == 'files') {
      if (deleteFiles) {
        _output
            .printInfo('🗑️  Finding and deleting unused Dart files in lib/');
      } else {
        _output.printInfo(
            '🔍 Previewing unused / unreachable Dart files in lib/ (no changes will be made)');
      }
    } else if (command == 'assets') {
      if (deleteFiles) {
        _output.printInfo('🗑️  Finding and deleting unused assets on disk');
      } else {
        _output.printInfo(
            '📦 Scanning assets and pubspec declarations (no changes will be made)');
      }
    } else if (command == 'why') {
      _output.printInfo('🔍 Tracing dependency origin and resolution chain');
    } else if (command == 'transitives') {
      _output.printInfo(
          '🌳 Scanning for undeclared transitive dependencies in source code');
    }
    print('');
  }

  /// Handle 'files' command - detect or delete unused Dart files.
  Future<void> _handleFiles(
    String projectPath,
    SmartpubConfig config, {
    bool deleteFiles = false,
    bool failOnViolations = true,
  }) async {
    final UnusedFilesAnalyzer analyzer =
        UnusedFilesAnalyzer(projectPath: projectPath, config: config);
    final UnusedFilesResult result = await analyzer.analyze();
    _output.printUnusedFiles(result);

    if (!result.hasUnusedFiles) {
      exit(ExitCodes.success);
    }

    if (deleteFiles) {
      int deletedCount = 0;
      for (final file in result.unusedFiles) {
        final File f = File(path.join(projectPath, file.path));
        if (f.existsSync()) {
          f.deleteSync();
          _output.printSuccess('Deleted: ${file.path}');
          deletedCount++;
        }
      }
      _output.printSuccess('Deleted $deletedCount unused file(s).');
      exit(ExitCodes.success);
    }

    print('');
    _output.printInfo('💡 To delete these dead files: smartpub files --delete');

    if (failOnViolations) {
      exit(ExitCodes.violationsFound);
    } else {
      _output.printInfo(
          '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
      exit(ExitCodes.success);
    }
  }

  /// Handle 'assets' command - detect unused assets and missing declarations.
  Future<void> _handleAssets(
    String projectPath,
    SmartpubConfig config, {
    bool deleteFiles = false,
    bool failOnViolations = true,
  }) async {
    final AssetAnalyzer analyzer =
        AssetAnalyzer(projectPath: projectPath, config: config);
    final AssetScanResult result = await analyzer.analyze();
    _output.printAssets(result);

    if (!result.hasViolations) {
      exit(ExitCodes.success);
    }

    if (deleteFiles) {
      int deletedCount = 0;
      for (final asset in result.unusedAssets) {
        deletedCount += await asset.deleteFromDisk(projectPath);
      }
      _output.printSuccess('Deleted $deletedCount unused asset file(s).');
      exit(ExitCodes.success);
    }

    print('');
    _output.printInfo('💡 To delete unused assets: smartpub assets --delete');

    if (failOnViolations) {
      exit(ExitCodes.violationsFound);
    } else {
      _output.printInfo(
          '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
      exit(ExitCodes.success);
    }
  }

  /// Handle 'why' command - explain why a package exists and show dependencies.
  Future<void> _handleWhy(
    String projectPath,
    String targetPackage,
    SmartpubConfig config, {
    bool failOnViolations = true,
  }) async {
    final TransitiveAnalyzer analyzer =
        TransitiveAnalyzer(projectPath: projectPath, config: config);
    final TransitiveAnalysisResult result =
        await analyzer.analyze(targetPackage: targetPackage);

    final TransitiveUsageInfo? info = result.allPackages[targetPackage];
    if (info == null) {
      _output.printInfo(
          'Package \'$targetPackage\' is not in the dependency graph of this project.');
      exit(ExitCodes.success);
    }

    _output.printTransitiveExplanation(info);

    if (info.isUndeclaredDirectUsage) {
      if (failOnViolations) {
        exit(ExitCodes.violationsFound);
      } else {
        _output.printInfo(
            '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
        exit(ExitCodes.success);
      }
    }

    exit(ExitCodes.success);
  }

  /// Handle 'transitives' command - check for undeclared transitive dependencies.
  Future<void> _handleTransitives(
    String projectPath,
    SmartpubConfig config, {
    bool failOnViolations = true,
  }) async {
    final TransitiveAnalyzer analyzer =
        TransitiveAnalyzer(projectPath: projectPath, config: config);
    final TransitiveAnalysisResult result = await analyzer.analyze();
    _output.printTransitiveAnalysis(result);

    if (!result.hasViolations) {
      exit(ExitCodes.success);
    }

    if (failOnViolations) {
      exit(ExitCodes.violationsFound);
    } else {
      _output.printInfo(
          '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
      exit(ExitCodes.success);
    }
  }

  /// Handle 'deadcode' command - detect unused declarations and unreachable code.
  Future<void> _handleDeadCode(
    String projectPath,
    SmartpubConfig config, {
    bool failOnViolations = true,
  }) async {
    final DeadCodeAnalyzer analyzer =
        DeadCodeAnalyzer(projectPath: projectPath, config: config);
    final DeadCodeResult result = await analyzer.analyze();
    _output.printDeadCodeAnalysis(result);

    if (!result.hasDeadCode) {
      exit(ExitCodes.success);
    }

    if (failOnViolations) {
      exit(ExitCodes.violationsFound);
    } else {
      _output.printInfo(
          '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
      exit(ExitCodes.success);
    }
  }

  /// Handle 'check' command - preview only.
  ///
  /// Exits [ExitCodes.success] (0) when no violations are found.
  /// Exits [ExitCodes.violationsFound] (1) when violations exist, UNLESS
  /// [failOnViolations] is false (--no-fail-on-violations flag), in which
  /// case it exits 0 so CI pipelines can run in warn-only mode.
  Future<void> _handleCheck(
    AnalysisResult result, {
    bool failOnViolations = true,
  }) async {
    _output.printDryRunResults(result);

    if (!result.hasIssues) {
      _output.printInfo(Strings.noIssuesFound);
      exit(ExitCodes.success); // ✅ clean
    }

    // Violations found
    print('');
    _output.printInfo('💡 To remove unused dependencies: smartpub clean');
    _output
        .printInfo('💡 To review changes first: smartpub clean --interactive');

    if (failOnViolations) {
      exit(ExitCodes.violationsFound); // ❌ CI fails the build
    } else {
      // --no-fail-on-violations: violations shown as warnings, build passes
      _output.printInfo(
          '⚠️  Violations found but --no-fail-on-violations is set. Exiting 0.');
      exit(ExitCodes.success);
    }
  }

  /// Handle 'clean' command - remove unused dependencies.
  ///
  /// Exits [ExitCodes.success] (0) when no violations exist OR after
  /// successfully removing them. Exits [ExitCodes.violationsFound] (1) if the
  /// apply step itself fails (violations remain).
  Future<void> _handleClean(
    AnalysisResult result,
    bool interactive, {
    String projectPath = '.',
  }) async {
    _output.printDryRunResults(result);

    if (!result.hasIssues) {
      _output.printInfo(Strings.noIssuesFound);
      exit(ExitCodes.success); // ✅ already clean
    }

    print('');

    if (interactive) {
      // Interactive mode
      final ApplyResult applyResult = await ApplyService.applyInteractive(
        result,
        InteractiveService.promptYesNo,
        projectPath: projectPath,
      );
      _handleApplyResult(applyResult);
    } else {
      // Auto mode
      _output.printInfo(Strings.autoApplyingFixes);
      final ApplyResult applyResult = await ApplyService.applyFixes(
        result,
        projectPath: projectPath,
      );
      _handleApplyResult(applyResult);
    }
  }

  /// Handle 'group' command - categorize dependencies
  Future<void> _handleGroup(
    AnalysisResult result,
    bool apply,
    bool interactive, {
    String projectPath = '.',
  }) async {
    // Initialize categorization with spinner (makes an HTTP call to FlutterGems)
    final GemsIntegration gemsIntegration = await withSpinner(
      label: 'Initializing FlutterGems data',
      successLabel: 'FlutterGems data loaded',
      task: () async {
        final gems = GemsIntegration();
        await gems.initialize();
        return gems;
      },
    );

    // Load overrides
    final Map<String, String>? overrides = await loadGroupOverrides();
    final GroupingService groupingService = GroupingService(
      gemsIntegration: gemsIntegration,
      groupOverrides: overrides,
    );

    // Separate dependencies by section
    final List<DependencyInfo> deps = result.dependencies
        .where(
            (DependencyInfo d) => d.section == DependencySection.dependencies)
        .toList();
    final List<DependencyInfo> devDeps = result.dependencies
        .where((DependencyInfo d) =>
            d.section == DependencySection.devDependencies)
        .toList();

    // Group dependencies with spinner (may call external API per package)
    final GroupedDependencies groupedDeps = await withSpinner(
      label: 'Categorizing ${deps.length} dependencies',
      successLabel: 'Dependencies categorized',
      task: () => groupingService.groupDependencies(deps),
    );
    final GroupedDependencies groupedDevDeps = await withSpinner(
      label: 'Categorizing ${devDeps.length} dev_dependencies',
      successLabel: 'Dev dependencies categorized',
      task: () => groupingService.groupDependencies(devDeps),
    );

    // Show preview
    final String preview =
        groupingService.generatePreview(groupedDeps, groupedDevDeps);
    _output.printInfo(Strings.preview);
    print('');
    print(preview);

    final int totalPkgs =
        groupedDeps.totalPackages + groupedDevDeps.totalPackages;
    final int totalCats =
        groupedDeps.categoryCount + groupedDevDeps.categoryCount;
    _output.printInfo(Strings.packagesInCategories(totalPkgs, totalCats));
    print('');

    // Handle mode
    if (apply) {
      // Auto apply
      await _applyGrouping(groupingService, groupedDeps, groupedDevDeps,
          projectPath: projectPath);
    } else if (interactive) {
      // Interactive override
      await _interactiveGrouping(groupingService, result.dependencies);
    } else {
      // Preview only
      _output.printInfo('💡 To apply: smartpub group --apply');
      _output.printInfo(
          '💡 To customize categories: smartpub group --interactive');
      print('');
      _output.printInfo(Strings.flutterGemsCredit);
    }
  }

  /// Apply grouping to pubspec.yaml.
  ///
  /// Exits [ExitCodes.success] (0) on success.
  /// Exits [ExitCodes.toolError] (2) if the backup or write fails (tool error,
  /// not a violation — the user didn't cause this).
  Future<void> _applyGrouping(
    GroupingService service,
    GroupedDependencies deps,
    GroupedDependencies devDeps, {
    String projectPath = '.',
  }) async {
    _output.printInfo(Strings.applyingGrouping);

    // Create backup before modifying pubspec.yaml
    final bool backupOk = await BackupService.createBackup(projectPath);
    if (!backupOk) {
      _output.printError(Strings.backupFailed);
      exit(ExitCodes.toolError);
    }

    try {
      final String content =
          await service.generateGroupedPubspec(deps, devDeps);
      await File(path.join(projectPath, FileConfig.pubspecFile))
          .writeAsString(content);

      _output
        ..printBackupCreated()
        ..printSuccess(Strings.groupingSuccess);

      // Beta disclaimer and credits
      print('');
      _output.printInfo(Strings.betaWarning);
      _output.printInfo(Strings.flutterGemsCredit);
      exit(ExitCodes.success); // ✅ grouping applied
    } on Exception catch (e) {
      _output.printError('${Strings.failedToApplyGrouping}: $e');
      exit(ExitCodes.toolError);
    }
  }

  /// Interactive grouping with category overrides
  Future<void> _interactiveGrouping(
    GroupingService service,
    List<DependencyInfo> dependencies,
  ) async {
    final bool shouldOverride = InteractiveGroupingService.promptYesNo(
      Strings.overrideQuestion,
    );

    if (shouldOverride) {
      final InteractiveGroupingService interactive = InteractiveGroupingService(
        gemsIntegration: service.gemsIntegration,
      );

      interactive.showAvailableCategories();
      await interactive.promptForOverrides(dependencies);

      _output.printInfo(Strings.overridesSaved);
      _output.printInfo(Strings.runWithGroupClean);
      print('');
      _output.printInfo(Strings.flutterGemsCredit);
    } else {
      _output.printInfo('💡 To apply: smartpub group --apply');
      print('');
      _output.printInfo(Strings.flutterGemsCredit);
    }
  }

  /// Handle apply result and exit with the appropriate code.
  ///
  /// Exits [ExitCodes.success] (0):  apply succeeded (violations were fixed).
  /// Exits [ExitCodes.violationsFound] (1): apply itself failed internally.
  void _handleApplyResult(ApplyResult result) {
    if (result.success) {
      _output
        ..printBackupCreated()
        ..printSuccess('✅ pubspec.yaml updated successfully');
      exit(ExitCodes.success); // violations fixed → clean
    } else {
      _output.printError(result.error ?? 'Failed to apply changes');
      exit(ExitCodes.violationsFound); // couldn't fix them
    }
  }

  /// Restore from backup.
  ///
  /// Exits [ExitCodes.success] (0) on successful restore.
  /// Exits [ExitCodes.toolError] (2) when no backup exists or an IO error
  /// prevented restoring — both are tool-level errors, not violations.
  Future<void> _restoreBackup([String projectPath = '.']) async {
    print(Strings.appTitle);
    print('');
    _output.printInfo(Strings.restoringBackup);

    final BackupRestoreResult result =
        await BackupService.restoreFromBackup(projectPath);

    switch (result.status) {
      case RestoreStatus.success:
        _output.printSuccess(Strings.restoreSuccess);
        exit(ExitCodes.success); // ✅ restored
      case RestoreStatus.noBackup:
        _output.printError(
          result.message ?? 'No backup file found. Run smartpub clean first.',
        );
        exit(ExitCodes.toolError); // 🔧 nothing to restore
      case RestoreStatus.ioError:
        _output.printError(result.message ?? Strings.restoreFailed);
        exit(ExitCodes.toolError); // 🔧 IO failure
    }
  }

  /// Update SmartPub.
  ///
  /// Exits [ExitCodes.success] (0) on successful update or when already
  /// up-to-date. Exits [ExitCodes.toolError] (2) on tool-level failures
  /// (not globally installed, network error, etc.).
  Future<void> _updateSmartPub() async {
    print(Strings.appTitle);
    print('');
    _output.printInfo(Strings.checkingForUpdates);

    // Check if globally installed
    final bool isGlobal = await UpdateChecker.isGloballyInstalled();
    if (!isGlobal) {
      _output.printError(
        'SmartPub is not globally installed. Install with: dart pub global activate smartpub',
      );
      exit(ExitCodes.toolError);
    }

    // Check for updates
    final UpdateInfo updateInfo =
        await UpdateChecker.checkForUpdates(useCache: false);

    if (!updateInfo.hasUpdate) {
      _output.printInfo(Strings.upToDate);
      return;
    }

    // Update
    _output.printInfo('🔄 Updating to ${updateInfo.latestVersion}...');
    final bool success = await UpdateChecker.runUpdate();

    if (success) {
      _output.printSuccess('✅ Updated to ${updateInfo.latestVersion}');
    } else {
      _output.printError('Failed to update');
      exit(ExitCodes.toolError);
    }
  }

  /// Initialize a default smartpub.yaml configuration file.
  ///
  /// Exits [ExitCodes.success] (0) on successful creation or when the file
  /// already exists. Exits [ExitCodes.toolError] (2) on write errors.
  Future<void> _handleInit([String projectPath = '.']) async {
    print(Strings.appTitle);
    print('');

    final File file = File(path.join(projectPath, 'smartpub.yaml'));
    if (file.existsSync()) {
      _output
          .printWarning('⚠️  smartpub.yaml already exists in this directory.');
      exit(ExitCodes.success);
    }

    _output
        .printInfo('📝 Creating a default smartpub.yaml configuration file...');

    const String template = '''# smartpub.yaml — place in project root

# 1. Packages to never flag as unused or misplaced
ignore:
  - build_runner
  - flutter_native_splash

# 2. Path patterns/directories to exclude from file scanning (using globs)
exclude:
  - "lib/generated/**"
  - "lib/l10n/**"
  - "test/fixtures/**"

# 3. Version constraint quality
allow_pins: false

# 4. Exit non-zero on violations in CI (defaults to true)
fail_on_violations: true

# 5. Fine-tune which checks to run
checks:
  unused: true
  missing: true
  promotions: true
''';

    try {
      await file.writeAsString(template);
      _output.printSuccess('✅ smartpub.yaml initialized successfully!');
      exit(ExitCodes.success);
    } catch (e) {
      _output.printError('Failed to write smartpub.yaml: $e');
      exit(ExitCodes.toolError);
    }
  }

  /// Print help
  void _printHelp() {
    print('''
📦 SmartPub – Flutter Dependency Analyzer

USAGE:
  smartpub [command] [options]

COMMANDS:
  check        Preview violations — unused deps, misplaced deps (default)
  clean        Remove unused / misplaced dependencies
  files        Find unreferenced / dead Dart files in lib/
  assets       Find unreferenced assets and missing declarations
  why <pkg>    Trace dependency tree and direct code usage
  transitives  Scan for undeclared transitive dependencies
  deadcode     Find unused declarations and unreachable code
  group        Preview dependency categorization
  init         Initialize a default smartpub.yaml configuration file
  restore      Restore pubspec.yaml from backup
  update       Update SmartPub to latest version

OPTIONS:
  -C, --directory <path>   Run in this subdirectory or workspace package
  --apply                  Apply changes automatically
  --interactive            Review and confirm changes interactively
  --delete                 Delete unused files found by smartpub files / assets
  --declarations           Check for unused declarations during check
  --no-fail-on-violations  Exit 0 even when violations are found (warn-only)
  --config <path>          Path to custom config file (default: smartpub.yaml)
  --no-color               Disable colored output
  -h, --help               Show help information
  -v, --version            Show version information

EXIT CODES:
  0  Clean — no violations found, or violations were fixed successfully
  1  Violations found (use --no-fail-on-violations to suppress)
  2  Tool error — missing pubspec.yaml, no backup, parse failure
  3  Invalid arguments

EXAMPLES:
  smartpub
  smartpub check
  smartpub check -C pkgs/app               # Analyze only a sub-package
  smartpub check --no-fail-on-violations   # warn-only, always exits 0

  smartpub files                           # Find dead Dart files in lib/
  smartpub files --delete                  # Safely delete dead Dart files
  smartpub assets                          # Find unused / missing assets
  smartpub assets --delete                 # Delete unused assets
  smartpub why crypto                      # Trace why crypto is in your project
  smartpub transitives                     # Check undeclared transitive imports
  smartpub deadcode                        # Find unused functions & variables

  smartpub clean
  smartpub clean --interactive

  smartpub group
  smartpub group --apply
  smartpub group --interactive

  smartpub restore
  smartpub update
''');
  }

  /// Print version
  void _printVersion() {
    print(Strings.appVersion);
  }
}
