import 'dart:io';
import 'package:checked_yaml/checked_yaml.dart';
import '../config.dart';

/// Configuration for SmartPub checks selection
class SmartpubChecksConfig {
  const SmartpubChecksConfig({
    this.unused = true,
    this.missing = true,
    this.promotions = true,
    this.unusedFiles = true,
    this.unusedAssets = true,
    this.transitives = true,
    this.deadCode = true,
  });

  /// Check for unused dependencies
  final bool unused;

  /// Check for missing dependencies
  final bool missing;

  /// Check for misplaced dependencies
  final bool promotions;

  /// Check for unreferenced / dead Dart files in lib/
  final bool unusedFiles;

  /// Check for unreferenced assets and missing asset declarations
  final bool unusedAssets;

  /// Check for undeclared transitive dependencies directly imported in code
  final bool transitives;

  /// Check for unused declarations and dead elements
  final bool deadCode;

  /// Parse from json Map
  factory SmartpubChecksConfig.fromJson(Map<dynamic, dynamic> json) {
    return SmartpubChecksConfig(
      unused: json['unused'] as bool? ?? true,
      missing: json['missing'] as bool? ?? true,
      promotions: json['promotions'] as bool? ?? true,
      unusedFiles:
          json['unused_files'] as bool? ?? json['unusedFiles'] as bool? ?? true,
      unusedAssets: json['unused_assets'] as bool? ??
          json['unusedAssets'] as bool? ??
          true,
      transitives: json['transitives'] as bool? ?? true,
      deadCode: json['dead_code'] as bool? ?? json['deadCode'] as bool? ?? true,
    );
  }
}

/// Main configuration model for smartpub.yaml
class SmartpubConfig {
  const SmartpubConfig({
    this.ignore = const <String>[],
    this.exclude = const <String>[],
    this.excludeAssets = const <String>[],
    this.entrypoints = const <String>[],
    this.allowPins = false,
    this.failOnViolations = true,
    this.checks = const SmartpubChecksConfig(),
  });

  /// Dependencies to never flag as unused or misplaced
  final List<String> ignore;

  /// Directories/files to exclude from import scanning
  final List<String> exclude;

  /// Asset patterns or files to exclude from asset scanning
  final List<String> excludeAssets;

  /// Custom entrypoint files to treat as reachability roots
  final List<String> entrypoints;

  /// Whether to allow version pins without warnings
  final bool allowPins;

  /// Whether to exit non-zero when violations exist
  final bool failOnViolations;

  /// Selection of checks to run
  final SmartpubChecksConfig checks;

  /// Parse from json Map
  factory SmartpubConfig.fromJson(Map<dynamic, dynamic> json) {
    return SmartpubConfig(
      ignore: (json['ignore'] as List<dynamic>?)?.cast<String>() ??
          const <String>[],
      exclude: (json['exclude'] as List<dynamic>?)?.cast<String>() ??
          const <String>[],
      excludeAssets:
          (json['exclude_assets'] as List<dynamic>?)?.cast<String>() ??
              const <String>[],
      entrypoints: (json['entrypoints'] as List<dynamic>?)?.cast<String>() ??
          const <String>[],
      allowPins: json['allow_pins'] as bool? ?? false,
      failOnViolations: json['fail_on_violations'] as bool? ?? true,
      checks: json['checks'] is Map
          ? SmartpubChecksConfig.fromJson(
              json['checks'] as Map<dynamic, dynamic>)
          : const SmartpubChecksConfig(),
    );
  }

  /// Load config from file, fall back to defaults
  static SmartpubConfig load(String projectPath, {String? configPath}) {
    final File file = configPath != null
        ? File(configPath)
        : File('$projectPath/smartpub.yaml');

    if (!file.existsSync()) {
      if (configPath != null) {
        throw Exception('Config file not found at $configPath');
      }
      if (projectPath != '.' && File('smartpub.yaml').existsSync()) {
        return load('.', configPath: 'smartpub.yaml');
      }
      return const SmartpubConfig();
    }

    try {
      return checkedYamlDecode(
        file.readAsStringSync(),
        (m) => SmartpubConfig.fromJson(m!),
        sourceUrl: Uri.file(file.path),
      );
    } on ParsedYamlException catch (e) {
      stderr.writeln('❌ Config YAML parse error:\n${e.formattedMessage}');
      exit(ExitCodes.toolError); // Exit code 2 on bad config YAML format
    } catch (e) {
      stderr.writeln('❌ Failed to load config: $e');
      exit(ExitCodes.toolError);
    }
  }
}
