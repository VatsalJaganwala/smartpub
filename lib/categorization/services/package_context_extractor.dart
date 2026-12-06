/// Offline extractor for project usage and local pub-cache metadata.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../core/config.dart';
import '../../core/models/dependency_info.dart';
import '../models/package_context.dart';

/// Extracts per-dependency usage context and local pub-cache metadata.
class PackageContextExtractor {
  /// Creates an extractor rooted at [projectPath].
  PackageContextExtractor({
    this.projectPath = '.',
    String? pubCacheRoot,
  }) : _pubCacheRoot = pubCacheRoot ?? _defaultPubCacheRoot();

  /// Project root directory.
  final String projectPath;

  final String _pubCacheRoot;

  static String _defaultPubCacheRoot() {
    final String? envCache = Platform.environment['PUB_CACHE'];
    if (envCache != null && envCache.isNotEmpty) return envCache;
    final String home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return p.join(home, '.pub-cache');
  }

  /// Extract local context for [dependencies] without making network calls.
  Future<WorkspacePackageContexts> extract(
    List<DependencyInfo> dependencies,
  ) async {
    final Map<String, String> packageRoots = await _loadPackageConfigRoots();
    final _UsageScanResult scan = await _scanProjectUsage();

    final Map<String, PackageContext> contexts = <String, PackageContext>{};
    final int totalImported = scan.importedPackages.length;

    for (final DependencyInfo dep in dependencies) {
      final String? resolvedRoot =
          packageRoots[dep.name] ?? _findInLocalPubCache(dep.name);
      final _PubCacheMeta meta = await _readPubCacheMeta(resolvedRoot);
      final _PackageScanStats? stats = scan.statsByPackage[dep.name];
      final bool isDev = dep.section == DependencySection.devDependencies;
      final bool inLibOrBin =
          (stats?.usedInLib ?? false) || (stats?.usedInBin ?? false);
      final bool testOrToolOnly = !inLibOrBin &&
          ((stats?.usedInTest ?? false) || (stats?.usedInTool ?? false));

      final List<String> dirTokens = isDev || testOrToolOnly
          ? (stats?.directoryTokens.toList() ?? const <String>[])
          : (stats?.runtimeDirectoryTokens.toList() ?? const <String>[]);

      contexts[dep.name] = PackageContext(
        packageName: dep.name,
        isDevDependency: isDev,
        importCount: stats?.importCount ?? 0,
        importingFileCount: stats?.files.length ?? 0,
        totalProjectImportedDeps: totalImported,
        directoryTokens: dirTokens,
        coImportedPackages:
            stats?.coImportedPackages.toList() ?? const <String>[],
        usedInLib: inLibOrBin,
        usedInTestOnly: testOrToolOnly,
        pubCacheTopics: meta.topics,
        pubCacheDescription: meta.description,
        pubCacheReadmeLead: meta.readmeLead,
        pubCacheDependencies: meta.dependencies,
        isFlutterPlugin: meta.isFlutterPlugin,
        hasExecutables: meta.hasExecutables,
      );
    }

    return WorkspacePackageContexts(
      contexts: contexts,
      totalImportedCount: totalImported,
    );
  }

  /// Parses `.dart_tool/package_config.json` into `{packageName: rootPath}`.
  Future<Map<String, String>> _loadPackageConfigRoots() async {
    final File configFile =
        File(p.join(projectPath, '.dart_tool', 'package_config.json'));
    if (!configFile.existsSync()) return <String, String>{};

    try {
      final dynamic decoded = jsonDecode(await configFile.readAsString());
      if (decoded is! Map || decoded['packages'] is! List) {
        return <String, String>{};
      }

      final String configDir = p.dirname(configFile.path);
      final Map<String, String> roots = <String, String>{};

      for (final dynamic entry in decoded['packages'] as List<dynamic>) {
        if (entry is! Map) continue;
        final String? name = entry['name']?.toString();
        final String? rootUriStr = entry['rootUri']?.toString();
        if (name == null || rootUriStr == null || rootUriStr.isEmpty) {
          continue;
        }

        final String? resolved = _resolveRootUri(rootUriStr, configDir);
        if (resolved != null) {
          roots[name] = resolved;
        }
      }
      return roots;
    } on Exception {
      return <String, String>{};
    }
  }

  String? _resolveRootUri(String rootUriStr, String configDir) {
    final Uri? uri = Uri.tryParse(rootUriStr);
    if (uri == null) return null;
    if (uri.scheme == 'file') {
      return uri.toFilePath();
    }
    if (!uri.hasScheme) {
      return p.normalize(p.join(configDir, uri.toFilePath()));
    }
    return null;
  }

  Future<_PubCacheMeta> _readPubCacheMeta(String? rootDir) async {
    if (rootDir == null) return const _PubCacheMeta();

    final File pubspecFile = File(p.join(rootDir, FileConfig.pubspecFile));
    if (!pubspecFile.existsSync()) return const _PubCacheMeta();

    String description = '';
    List<String> topics = const <String>[];
    List<String> dependencies = const <String>[];
    bool isFlutterPlugin = false;
    bool hasExecutables = false;

    try {
      final dynamic yamlData = loadYaml(await pubspecFile.readAsString());
      if (yamlData is YamlMap) {
        description = yamlData['description']?.toString() ?? '';

        if (yamlData['topics'] is YamlList) {
          topics = (yamlData['topics'] as YamlList)
              .map((dynamic t) => t.toString())
              .where((String t) => t.isNotEmpty)
              .toList();
        }

        if (yamlData['dependencies'] is YamlMap) {
          dependencies = (yamlData['dependencies'] as YamlMap)
              .keys
              .map((dynamic k) => k.toString())
              .toList();
        }

        final dynamic flutterSec = yamlData['flutter'];
        if (flutterSec is YamlMap && flutterSec.containsKey('plugin')) {
          isFlutterPlugin = true;
        }

        final dynamic execSec = yamlData['executables'];
        if (execSec is YamlMap && execSec.isNotEmpty) {
          hasExecutables = true;
        }
      }
    } catch (_) {
      // Malformed pubspec in cache is safely ignored.
    }

    String readmeLead = '';
    final File readmeFile = File(p.join(rootDir, 'README.md'));
    if (readmeFile.existsSync()) {
      try {
        final String raw = await readmeFile.readAsString();
        readmeLead = raw.length > 600 ? raw.substring(0, 600) : raw;
      } catch (_) {}
    }

    return _PubCacheMeta(
      description: description,
      topics: topics,
      readmeLead: readmeLead,
      dependencies: dependencies,
      isFlutterPlugin: isFlutterPlugin,
      hasExecutables: hasExecutables,
    );
  }

  Future<_UsageScanResult> _scanProjectUsage() async {
    final Map<String, _PackageScanStats> stats = <String, _PackageScanStats>{};
    final Set<String> importedPackages = <String>{};

    for (final String dirName in FileConfig.scanDirectories) {
      final Directory dir = Directory(p.join(projectPath, dirName));
      if (!dir.existsSync()) continue;

      await for (final FileSystemEntity entity in dir.list(recursive: true)) {
        if (entity is! File ||
            !entity.path.endsWith(FileConfig.dartExtension)) {
          continue;
        }

        final String relPath = p
            .relative(entity.path, from: projectPath)
            .replaceAll(p.separator, '/');
        final String content;
        try {
          content = await entity.readAsString();
        } on Exception {
          continue;
        }

        final List<String> packagesInFile = <String>[];
        for (final ({String packageName, int offset}) hit
            in AnalysisConfig.extractPackageDirectives(content)) {
          final String pkg = hit.packageName;
          importedPackages.add(pkg);
          packagesInFile.add(pkg);

          final _PackageScanStats entry =
              stats.putIfAbsent(pkg, _PackageScanStats.new);
          entry.importCount++;
          entry.files.add(relPath);
          final Iterable<String> dirToks = _extractDirTokens(relPath);
          entry.directoryTokens.addAll(dirToks);
          if (!relPath.startsWith('test/')) {
            entry.runtimeDirectoryTokens.addAll(dirToks);
          }

          if (relPath.startsWith('lib/')) {
            entry.usedInLib = true;
          } else if (relPath.startsWith('test/')) {
            entry.usedInTest = true;
          } else if (relPath.startsWith('bin/')) {
            entry.usedInBin = true;
          } else if (relPath.startsWith('tool/')) {
            entry.usedInTool = true;
          }
        }

        // Record co-imported package neighbors within focused non-hub files.
        final Set<String> uniqueInFile = packagesInFile.toSet();
        if (uniqueInFile.length > 1 &&
            uniqueInFile.length <= 4 &&
            !_isHubFile(relPath)) {
          for (final String pkg in uniqueInFile) {
            final _PackageScanStats entry = stats[pkg]!;
            for (final String other in uniqueInFile) {
              if (other != pkg) {
                entry.coImportedPackages.add(other);
              }
            }
          }
        }
      }
    }

    return _UsageScanResult(
      statsByPackage: stats,
      importedPackages: importedPackages,
    );
  }

  bool _isHubFile(String relPath) {
    final String base = p.posix.basename(relPath).toLowerCase();
    return relPath.startsWith('test/') ||
        base == 'main.dart' ||
        base == 'app.dart' ||
        base.startsWith('bootstrap');
  }

  /// Offline fallback: find an unpacked version of [packageName] in `PUB_CACHE`.
  String? _findInLocalPubCache(String packageName) {
    final Directory hostedDir =
        Directory(p.join(_pubCacheRoot, 'hosted', 'pub.dev'));
    if (!hostedDir.existsSync()) return null;

    final String prefix = '$packageName-';
    String? latestMatch;
    try {
      for (final FileSystemEntity entity in hostedDir.listSync()) {
        if (entity is Directory) {
          final String name = p.basename(entity.path);
          if (name.startsWith(prefix)) {
            if (latestMatch == null ||
                name.compareTo(p.basename(latestMatch)) > 0) {
              latestMatch = entity.path;
            }
          }
        }
      }
    } catch (_) {
      return null;
    }
    return latestMatch;
  }

  Iterable<String> _extractDirTokens(String relPath) sync* {
    final List<String> segments = p.posix.split(p.posix.dirname(relPath));
    for (final String seg in segments) {
      if (seg == '.' || seg == 'lib' || seg == 'src') continue;
      for (final String part in seg.toLowerCase().split(RegExp(r'[_-]+'))) {
        if (part.length >= 2) yield part;
      }
    }
  }
}

class _PubCacheMeta {
  const _PubCacheMeta({
    this.description = '',
    this.topics = const <String>[],
    this.readmeLead = '',
    this.dependencies = const <String>[],
    this.isFlutterPlugin = false,
    this.hasExecutables = false,
  });

  final String description;
  final List<String> topics;
  final String readmeLead;
  final List<String> dependencies;
  final bool isFlutterPlugin;
  final bool hasExecutables;
}

class _PackageScanStats {
  int importCount = 0;
  final Set<String> files = <String>{};
  final Set<String> directoryTokens = <String>{};
  final Set<String> runtimeDirectoryTokens = <String>{};
  final Set<String> coImportedPackages = <String>{};
  bool usedInLib = false;
  bool usedInTest = false;
  bool usedInBin = false;
  bool usedInTool = false;
}

class _UsageScanResult {
  const _UsageScanResult({
    required this.statsByPackage,
    required this.importedPackages,
  });

  final Map<String, _PackageScanStats> statsByPackage;
  final Set<String> importedPackages;
}
