import 'dart:collection';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'config.dart';
import 'models/smartpub_config.dart';
import 'models/unused_file_info.dart';

/// Analyzer that builds a reachability import graph from entrypoints
/// to identify unreferenced (dead) Dart files in `lib/`.
class UnusedFilesAnalyzer {
  UnusedFilesAnalyzer({
    this.projectPath = '.',
    this.config = const SmartpubConfig(),
  });

  /// Root directory of the project
  final String projectPath;

  /// User configuration settings
  final SmartpubConfig config;

  /// Regex matching import, export, and part statements
  static final RegExp _importExportPartRegex = RegExp(
    r"""(?:import|export|part)\s+['"]([^'"]+)['"]""",
    multiLine: true,
  );

  /// Regex matching conditional import/export clauses (e.g. if (dart.library.io) 'uri')
  static final RegExp _conditionalDirectiveRegex = RegExp(
    r"""if\s*\([^)]+\)\s*['"]([^'"]+)['"]""",
    multiLine: true,
  );

  /// Suffixes indicating auto-generated files to ignore
  static const List<String> _generatedSuffixes = <String>[
    '.g.dart',
    '.freezed.dart',
    '.mocks.dart',
    '.gen.dart',
    'generated_plugin_registrant.dart',
  ];

  /// Analyze the project and return unused Dart files
  Future<UnusedFilesResult> analyze() async {
    final String packageName = _extractPackageName();
    final List<Glob> excludeGlobs =
        config.exclude.map((String pattern) => Glob(pattern)).toList();

    // 1. Collect all candidate .dart files in lib/
    final Directory libDir = Directory(p.join(projectPath, 'lib'));
    final List<File> candidateFiles = <File>[];

    if (libDir.existsSync()) {
      await for (final FileSystemEntity entity
          in libDir.list(recursive: true)) {
        if (entity is File && entity.path.endsWith(FileConfig.dartExtension)) {
          final String relPath = _toNormalizedRelative(entity.path);

          // Check if excluded or generated
          if (_isGeneratedFile(relPath) || _isExcluded(relPath, excludeGlobs)) {
            continue;
          }

          candidateFiles.add(entity);
        }
      }
    }

    final Set<String> candidatePaths =
        candidateFiles.map((File f) => _toNormalizedRelative(f.path)).toSet();

    // 2. Discover entrypoints
    final Set<String> entrypointPaths =
        await _discoverEntrypoints(packageName, excludeGlobs, candidateFiles);

    // 3. Build directed reachability graph
    final Map<String, Set<String>> graph = <String, Set<String>>{};
    final Set<File> allCodeFilesToParse = <File>{
      ...candidateFiles,
    };

    // Also collect files in bin/ and test/ so their outgoing imports can be traced
    for (final String dirName in const <String>['bin', 'test', 'tool']) {
      final Directory d = Directory(p.join(projectPath, dirName));
      if (d.existsSync()) {
        await for (final FileSystemEntity entity in d.list(recursive: true)) {
          if (entity is File &&
              entity.path.endsWith(FileConfig.dartExtension)) {
            allCodeFilesToParse.add(entity);
          }
        }
      }
    }

    for (final File file in allCodeFilesToParse) {
      final String fromRelPath = _toNormalizedRelative(file.path);
      final Set<String> dependencies =
          await _extractDependencies(file, packageName);
      graph[fromRelPath] = dependencies;
    }

    // 4. BFS Traversal starting from entrypoints
    final Set<String> visited = <String>{};
    final Queue<String> queue = Queue<String>();

    for (final String entrypoint in entrypointPaths) {
      queue.add(entrypoint);
    }

    while (queue.isNotEmpty) {
      final String current = queue.removeFirst();
      if (!visited.add(current)) continue;

      final Set<String>? neighbors = graph[current];
      if (neighbors != null) {
        for (final String neighbor in neighbors) {
          if (!visited.contains(neighbor)) {
            queue.add(neighbor);
          }
        }
      }
    }

    // 5. Unused files = Candidate files in lib/ that were never visited
    final List<UnusedFileInfo> unused = <UnusedFileInfo>[];
    int totalDeadLines = 0;
    int totalDeadBytes = 0;

    for (final File file in candidateFiles) {
      final String relPath = _toNormalizedRelative(file.path);
      if (!visited.contains(relPath)) {
        final int lineCount = _countLines(file);
        final int byteSize = file.existsSync() ? file.lengthSync() : 0;
        final DateTime lastModified =
            file.existsSync() ? file.lastModifiedSync() : DateTime.now();

        unused.add(UnusedFileInfo(
          path: relPath,
          lineCount: lineCount,
          byteSize: byteSize,
          lastModified: lastModified,
        ));

        totalDeadLines += lineCount;
        totalDeadBytes += byteSize;
      }
    }

    unused
        .sort((UnusedFileInfo a, UnusedFileInfo b) => a.path.compareTo(b.path));

    return UnusedFilesResult(
      unusedFiles: unused,
      scannedFiles: candidatePaths.toList()..sort(),
      entrypoints: entrypointPaths.toList()..sort(),
      totalFilesScanned: candidatePaths.length,
      totalDeadLines: totalDeadLines,
      totalDeadBytes: totalDeadBytes,
    );
  }

  /// Discover all entrypoints for the package
  Future<Set<String>> _discoverEntrypoints(
    String packageName,
    List<Glob> excludeGlobs,
    List<File> candidateFiles,
  ) async {
    final Set<String> entrypoints = <String>{};

    // User-configured custom entrypoints
    for (final String custom in config.entrypoints) {
      final String norm = _normalizeSeparators(custom);
      final File f = File(p.join(projectPath, norm));
      if (f.existsSync()) {
        entrypoints.add(norm);
      }
    }

    // 1. Flutter federated plugin platform declarations in pubspec.yaml
    await _discoverPluginPlatformEntrypoints(
      entrypoints,
      candidateFiles,
      packageName,
    );

    // 2. lib/ entrypoints (main*.dart, package library, public subpaths, and barrels)
    final Directory libDir = Directory(p.join(projectPath, 'lib'));
    if (libDir.existsSync()) {
      bool hasAppMain = false;
      await for (final FileSystemEntity entity in libDir.list()) {
        if (entity is File && entity.path.endsWith(FileConfig.dartExtension)) {
          if (p.basename(entity.path).startsWith('main')) {
            hasAppMain = true;
            break;
          }
        }
      }

      final Directory srcDir = Directory(p.join(libDir.path, 'src'));
      final bool hasSrcDir = srcDir.existsSync();
      final bool isLibraryPackageWithSrc = hasSrcDir && !hasAppMain;

      await for (final FileSystemEntity entity
          in libDir.list(recursive: true)) {
        if (entity is File && entity.path.endsWith(FileConfig.dartExtension)) {
          final String relFromLib =
              _normalizeSeparators(p.relative(entity.path, from: libDir.path));
          final List<String> segments = p.split(relFromLib);

          // Internal implementation files inside lib/src/ are never public library entrypoints
          if (segments.contains('src')) {
            continue;
          }

          final String base = p.basename(entity.path);
          final String normalizedRel = _toNormalizedRelative(entity.path);

          // Top-level application main
          if (base.startsWith('main')) {
            entrypoints.add(normalizedRel);
            continue;
          }

          // Canonical package entrypoint: lib/<packageName>.dart
          if (packageName.isNotEmpty && base == '$packageName.dart') {
            entrypoints.add(normalizedRel);
            continue;
          }

          try {
            final String content = await entity.readAsString();

            // Explicit public barrel export (e.g. export 'src/...' in lib/ or lib/sub/)
            if (content
                .contains(RegExp(r"""^\s*export\s+['"]""", multiLine: true))) {
              entrypoints.add(normalizedRel);
              continue;
            }

            // Explicit library directive (e.g. library foo; or library;)
            if (content.contains(RegExp(
                r'^\s*library(?:\s+[a-zA-Z0-9_.]+|\s*;)',
                multiLine: true))) {
              entrypoints.add(normalizedRel);
              continue;
            }

            // Explicit VM entrypoint annotation
            if (content.contains("@pragma('vm:entry-point')") ||
                content.contains('@pragma("vm:entry-point")') ||
                content.contains("@pragma('entry-point')") ||
                content.contains('@pragma("entry-point")')) {
              entrypoints.add(normalizedRel);
              continue;
            }

            // In a library package where internal code is organized in lib/src/,
            // any file placed outside lib/src/ that exposes public declarations is an intentional public entrypoint.
            if (isLibraryPackageWithSrc && !base.startsWith('_')) {
              entrypoints.add(normalizedRel);
            }
          } catch (_) {}
        }
      }
    }

    // 3. bin/*.dart
    final Directory binDir = Directory(p.join(projectPath, 'bin'));
    if (binDir.existsSync()) {
      await for (final FileSystemEntity entity
          in binDir.list(recursive: true)) {
        if (entity is File && entity.path.endsWith(FileConfig.dartExtension)) {
          entrypoints.add(_toNormalizedRelative(entity.path));
        }
      }
    }

    // 4. test/*.dart
    final Directory testDir = Directory(p.join(projectPath, 'test'));
    if (testDir.existsSync()) {
      await for (final FileSystemEntity entity
          in testDir.list(recursive: true)) {
        if (entity is File && entity.path.endsWith(FileConfig.dartExtension)) {
          entrypoints.add(_toNormalizedRelative(entity.path));
        }
      }
    }

    return entrypoints;
  }

  /// Discovers platform-specific plugin implementation entrypoints declared
  /// in pubspec.yaml under `flutter: plugin: platforms:`.
  Future<void> _discoverPluginPlatformEntrypoints(
    Set<String> entrypoints,
    List<File> candidateFiles,
    String packageName,
  ) async {
    final File pubspecFile = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!pubspecFile.existsSync()) return;

    try {
      final dynamic yamlData = loadYaml(await pubspecFile.readAsString());
      if (yamlData is! Map) return;

      final dynamic flutterConfig = yamlData['flutter'];
      if (flutterConfig is! Map) return;

      final dynamic pluginConfig = flutterConfig['plugin'];
      if (pluginConfig is! Map) return;

      final dynamic platforms = pluginConfig['platforms'];
      if (platforms is! Map) return;

      for (final dynamic entry in platforms.entries) {
        final dynamic platformDetails = entry.value;
        if (platformDetails is! Map) continue;

        // 1. Check for explicit fileName (e.g. web: { fileName: src/battery_plus_web.dart })
        final dynamic fileName = platformDetails['fileName'];
        if (fileName is String && fileName.trim().isNotEmpty) {
          final String cleanFileName = fileName.trim();
          final String resolved = cleanFileName.startsWith('lib/')
              ? p.join(projectPath, cleanFileName)
              : p.join(projectPath, 'lib', cleanFileName);
          final File f = File(resolved);
          if (f.existsSync()) {
            entrypoints.add(_toNormalizedRelative(f.path));
          }
        }

        // 2. Check for dartPluginClass (e.g. linux: { dartPluginClass: BatteryPlusLinuxPlugin })
        final dynamic dartPluginClass = platformDetails['dartPluginClass'];
        if (dartPluginClass is String && dartPluginClass.trim().isNotEmpty) {
          final String className = dartPluginClass.trim();
          final RegExp classRegex = RegExp(
            r'\b(?:class|mixin|enum|extension\s+type)\s+' +
                RegExp.escape(className) +
                r'\b',
          );

          for (final File candidate in candidateFiles) {
            try {
              final String content = await candidate.readAsString();
              if (classRegex.hasMatch(content)) {
                entrypoints.add(_toNormalizedRelative(candidate.path));
              }
            } catch (_) {}
          }
        }

        // 3. Fallback on web platform when fileName is omitted: standard convention is <packageName>_web.dart
        if (entry.key.toString() == 'web' &&
            packageName.isNotEmpty &&
            fileName == null) {
          final String defaultWeb =
              p.join(projectPath, 'lib', '${packageName}_web.dart');
          final File webFile = File(defaultWeb);
          if (webFile.existsSync()) {
            entrypoints.add(_toNormalizedRelative(webFile.path));
          }
        }
      }
    } catch (_) {
      // Safe fallback: malformed pubspec does not crash analyzer
    }
  }

  /// Extracts resolved local dependencies (imported/exported/part files)
  Future<Set<String>> _extractDependencies(
    File file,
    String packageName,
  ) async {
    final Set<String> resolvedPaths = <String>{};
    if (!file.existsSync()) return resolvedPaths;

    final String content = await file.readAsString();
    final List<String> extractedUris = <String>[];

    for (final RegExpMatch match
        in _importExportPartRegex.allMatches(content)) {
      final String? uri = match.group(1);
      if (uri != null && uri.isNotEmpty) extractedUris.add(uri);
    }

    for (final RegExpMatch match
        in _conditionalDirectiveRegex.allMatches(content)) {
      final String? uri = match.group(1);
      if (uri != null && uri.isNotEmpty) extractedUris.add(uri);
    }

    final String fileDir = p.dirname(file.path);

    for (final String uri in extractedUris) {
      if (uri.startsWith('dart:')) {
        continue;
      } else if (uri.startsWith('package:')) {
        if (packageName.isNotEmpty && uri.startsWith('package:$packageName/')) {
          final String subPath = uri.substring('package:$packageName/'.length);
          final String targetFullPath = p.join(projectPath, 'lib', subPath);
          resolvedPaths.add(_toNormalizedRelative(targetFullPath));
        }
      } else {
        // Relative import, export, or part
        final String targetFullPath = p.normalize(p.join(fileDir, uri));
        resolvedPaths.add(_toNormalizedRelative(targetFullPath));
      }
    }

    return resolvedPaths;
  }

  /// Extract package name from pubspec.yaml
  String _extractPackageName() {
    final File pubspecFile = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!pubspecFile.existsSync()) return '';

    try {
      final dynamic yamlData = loadYaml(pubspecFile.readAsStringSync());
      if (yamlData is Map && yamlData['name'] != null) {
        return yamlData['name'].toString().trim();
      }
    } catch (_) {}
    return '';
  }

  /// Whether a file path matches any generated file pattern
  bool _isGeneratedFile(String relPath) {
    for (final String suffix in _generatedSuffixes) {
      if (relPath.endsWith(suffix)) return true;
    }
    return false;
  }

  /// Whether a relative path matches user exclude patterns
  bool _isExcluded(String relPath, List<Glob> excludeGlobs) {
    return excludeGlobs.any((Glob glob) => glob.matches(relPath));
  }

  /// Convert an absolute or relative path to a normalized relative path with forward slashes
  String _toNormalizedRelative(String filePath) {
    final String relative = p.relative(filePath, from: projectPath);
    return _normalizeSeparators(relative);
  }

  /// Replace all backslashes with forward slashes
  String _normalizeSeparators(String path) {
    return path.replaceAll(r'\', '/');
  }

  /// Count non-empty or total lines in file
  int _countLines(File file) {
    try {
      return file.readAsLinesSync().length;
    } catch (_) {
      return 0;
    }
  }
}
