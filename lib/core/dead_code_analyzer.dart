/// Analyzer engine for dead code, unreachable blocks, and unused declarations.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'models/dead_code_info.dart';
import 'models/smartpub_config.dart';

/// Function signature for running external processes.
typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

/// Analyzer that detects unused declarations, dead variables, and unreachable code.
class DeadCodeAnalyzer {
  /// The root directory of the project to analyze.
  final String projectPath;

  /// Optional SmartPub configuration.
  final SmartpubConfig? config;

  /// Whether to include code generated files (e.g. *.g.dart, *.freezed.dart).
  final bool includeGenerated;

  /// Optional custom process runner for testing.
  final ProcessRunner _processRunner;

  /// The analyzer diagnostic codes recognized as dead code or unused declarations.
  static const Set<String> deadCodeDiagnosticCodes = <String>{
    'unused_element',
    'unused_field',
    'unused_local_variable',
    'dead_code',
    'dead_null_aware_expression',
    'unused_catch_clause',
    'unused_catch_stack',
    'unused_shown_name',
  };

  DeadCodeAnalyzer({
    required this.projectPath,
    this.config,
    this.includeGenerated = false,
    ProcessRunner? processRunner,
  }) : _processRunner = processRunner ?? Process.run;

  /// Runs `dart analyze --format=json` and returns the parsed [DeadCodeResult].
  Future<DeadCodeResult> analyze() async {
    final Directory dir = Directory(projectPath);
    if (!dir.existsSync()) {
      return DeadCodeResult(
          items: const <DeadCodeItem>[], projectPath: projectPath);
    }

    try {
      final ProcessResult processResult = await _processRunner(
        'dart',
        <String>['analyze', '--format=json', projectPath],
        workingDirectory: projectPath,
      );

      final String stdoutStr = processResult.stdout as String;
      return parseJsonOutput(stdoutStr);
    } catch (_) {
      return DeadCodeResult(
          items: const <DeadCodeItem>[], projectPath: projectPath);
    }
  }

  /// Parses the JSON output produced by `dart analyze --format=json`.
  DeadCodeResult parseJsonOutput(String jsonOutput) {
    if (jsonOutput.trim().isEmpty) {
      return DeadCodeResult(
          items: const <DeadCodeItem>[], projectPath: projectPath);
    }

    try {
      final dynamic decoded = jsonDecode(jsonOutput);
      if (decoded is! Map<String, dynamic>) {
        return DeadCodeResult(
            items: const <DeadCodeItem>[], projectPath: projectPath);
      }

      final List<dynamic>? diagnostics =
          decoded['diagnostics'] as List<dynamic>?;
      if (diagnostics == null || diagnostics.isEmpty) {
        return DeadCodeResult(
            items: const <DeadCodeItem>[], projectPath: projectPath);
      }

      final List<DeadCodeItem> items = <DeadCodeItem>[];

      for (final dynamic diag in diagnostics) {
        if (diag is! Map<String, dynamic>) continue;

        final String? code = (diag['code'] as String?)?.toLowerCase();
        if (code == null || !deadCodeDiagnosticCodes.contains(code)) {
          continue;
        }

        final Map<String, dynamic>? location =
            diag['location'] as Map<String, dynamic>?;
        if (location == null) continue;

        final String? rawFilePath = location['file'] as String?;
        if (rawFilePath == null) continue;

        // Normalize path relative to projectPath
        final String normalizedPath = _normalizeFilePath(rawFilePath);

        // Ignore hidden directories like .dart_tool
        if (normalizedPath.startsWith('.dart_tool/') ||
            normalizedPath.startsWith('.git/')) {
          continue;
        }

        // Ignore generated files unless requested
        if (!includeGenerated && _isGeneratedFile(normalizedPath)) {
          continue;
        }

        // Check user exclude patterns
        if (_isExcluded(normalizedPath)) {
          continue;
        }

        final Map<String, dynamic>? range =
            location['range'] as Map<String, dynamic>?;
        final Map<String, dynamic>? start =
            range?['start'] as Map<String, dynamic>?;

        final int line = (start?['line'] as int?) ?? 1;
        final int column = (start?['column'] as int?) ?? 1;
        final String message =
            (diag['problemMessage'] as String?) ?? 'Dead code';
        final String? correction = diag['correctionMessage'] as String?;

        final String? identifier = _extractIdentifier(message);
        final DeadCodeCategory category = DeadCodeCategory.fromCode(code);

        items.add(
          DeadCodeItem(
            filePath: normalizedPath,
            line: line,
            column: column,
            code: code,
            message: message,
            correction: correction,
            category: category,
            identifierName: identifier,
          ),
        );
      }

      // Sort by file, line, column
      items.sort((DeadCodeItem a, DeadCodeItem b) {
        final int fileComp = a.filePath.compareTo(b.filePath);
        if (fileComp != 0) return fileComp;
        final int lineComp = a.line.compareTo(b.line);
        if (lineComp != 0) return lineComp;
        return a.column.compareTo(b.column);
      });

      return DeadCodeResult(items: items, projectPath: projectPath);
    } catch (_) {
      return DeadCodeResult(
          items: const <DeadCodeItem>[], projectPath: projectPath);
    }
  }

  /// Normalizes a path returned by the analyzer into a relative POSIX path.
  String _normalizeFilePath(String rawPath) {
    final String canonicalProject = path.canonicalize(projectPath);
    final String canonicalFile = path.canonicalize(rawPath);

    if (canonicalFile.startsWith(canonicalProject)) {
      final String relative =
          path.relative(canonicalFile, from: canonicalProject);
      return relative.replaceAll(r'\', '/');
    }
    return rawPath.replaceAll(r'\', '/');
  }

  /// Checks if a file is an automatically generated Dart artifact.
  bool _isGeneratedFile(String filePath) {
    final String base = path.basename(filePath);
    return base.endsWith('.g.dart') ||
        base.endsWith('.freezed.dart') ||
        base.endsWith('.mocks.dart') ||
        base.endsWith('.config.dart');
  }

  /// Checks if a file matches any exclude patterns in the project configuration.
  bool _isExcluded(String filePath) {
    if (config == null) return false;
    for (final String pattern in config!.exclude) {
      if (filePath.startsWith(pattern) ||
          filePath.contains('/$pattern/') ||
          filePath.endsWith('/$pattern')) {
        return true;
      }
    }
    return false;
  }

  /// Extracts the symbol identifier from problem messages using regex.
  static String? _extractIdentifier(String message) {
    final RegExp quotedRegex = RegExp(r"'([^']+)'");
    final Match? match = quotedRegex.firstMatch(message);
    return match?.group(1);
  }
}
