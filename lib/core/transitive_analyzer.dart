import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'config.dart';
import 'models/smartpub_config.dart';
import 'models/transitive_info.dart';

/// Analyzer that reconstructs the dependency resolution graph to explain
/// transitive dependencies (`smartpub why`) and detect undeclared direct usage.
class TransitiveAnalyzer {
  TransitiveAnalyzer({
    this.projectPath = '.',
    this.config = const SmartpubConfig(),
  });

  /// Root directory of the target project.
  final String projectPath;

  /// User configuration settings.
  final SmartpubConfig config;

  /// Suffixes indicating auto-generated files to skip during code scans.
  static const List<String> _generatedSuffixes = <String>[
    '.g.dart',
    '.freezed.dart',
    '.mocks.dart',
    'generated_plugin_registrant.dart',
  ];

  /// Analyze the project dependencies, optionally focusing on a [targetPackage].
  Future<TransitiveAnalysisResult> analyze({String? targetPackage}) async {
    final String rootName = _extractPackageName();
    final Map<String, String> directMain = _extractDependencies('dependencies');
    final Map<String, String> directDev =
        _extractDependencies('dev_dependencies');
    final Set<String> directAll = <String>{
      ...directMain.keys,
      ...directDev.keys,
    };

    // 1. Parse pubspec.lock for resolved package versions and dependency types
    final Map<String, Map<String, String>> lockPackages = _parseLockFile();

    // 2. Build adjacency graph (parent -> children)
    final Map<String, Set<String>> graph = <String, Set<String>>{};
    final Map<String, String> versions = <String, String>{};

    // Populate versions from lockfile
    for (final MapEntry<String, Map<String, String>> entry
        in lockPackages.entries) {
      final String? v = entry.value['version'];
      if (v != null) {
        versions[entry.key] = v;
      }
    }

    // Try reading .dart_tool/package_graph.json first
    bool graphLoaded = _tryLoadFromPackageGraph(graph, versions, rootName);

    // If not found, attempt reading package_config.json + pub cache / pubspec.lock
    if (!graphLoaded) {
      graphLoaded = _tryLoadFromPackageConfig(graph, versions, rootName);
    }

    // If still not loaded, attempt dart pub deps --json
    if (!graphLoaded) {
      await _tryLoadFromPubDeps(graph, versions, rootName);
    }

    // Ensure root connects to direct dependencies
    graph.putIfAbsent(rootName, () => <String>{}).addAll(directAll);

    // 3. Scan code files for package imports
    final List<Glob> excludeGlobs =
        config.exclude.map((String pattern) => Glob(pattern)).toList();
    final Map<String, List<ImportLocation>> codeImports =
        await _scanCodeForPackageImports(excludeGlobs);

    // 4. Build TransitiveUsageInfo map
    final Map<String, TransitiveUsageInfo> allPackages =
        <String, TransitiveUsageInfo>{};

    final Set<String> candidatePackages = <String>{
      ...lockPackages.keys,
      ...graph.keys,
    };
    candidatePackages.remove(rootName);
    candidatePackages.remove('flutter');

    for (final String pkg in candidatePackages) {
      final bool isDirectM = directMain.containsKey(pkg);
      final bool isDirectD = directDev.containsKey(pkg);
      final bool isTrans = !isDirectM && !isDirectD;
      final String ver = versions[pkg] ??
          lockPackages[pkg]?['version'] ??
          directMain[pkg] ??
          directDev[pkg] ??
          '';

      final List<List<DependencyNode>> chains =
          _findChains(rootName, pkg, graph, versions);

      final List<ImportLocation> imports =
          codeImports[pkg] ?? <ImportLocation>[];

      allPackages[pkg] = TransitiveUsageInfo(
        packageName: pkg,
        version: ver,
        isTransitive: isTrans,
        isDirectMain: isDirectM,
        isDirectDev: isDirectD,
        chains: chains,
        codeImports: imports,
      );
    }

    // 5. Detect undeclared direct usages of transitive packages
    final List<TransitiveUsageInfo> undeclared = allPackages.values
        .where((TransitiveUsageInfo info) => info.isUndeclaredDirectUsage)
        .toList()
      ..sort((TransitiveUsageInfo a, TransitiveUsageInfo b) =>
          a.packageName.compareTo(b.packageName));

    return TransitiveAnalysisResult(
      targetPackage: targetPackage,
      allPackages: allPackages,
      undeclaredTransitives: undeclared,
    );
  }

  /// Finds shortest dependency paths from rootName to targetPackage via BFS.
  List<List<DependencyNode>> _findChains(
    String rootName,
    String target,
    Map<String, Set<String>> graph,
    Map<String, String> versions,
  ) {
    if (!graph.containsKey(rootName) || target == rootName) {
      return <List<DependencyNode>>[];
    }

    // Find all shortest paths from root to target
    final List<List<String>> resultPaths = <List<String>>[];
    final Queue<List<String>> queue = Queue<List<String>>();
    queue.add(<String>[rootName]);

    final Map<String, int> visitedAtDepth = <String, int>{rootName: 0};
    int? shortestFoundDepth;

    while (queue.isNotEmpty) {
      final List<String> currentPath = queue.removeFirst();
      final String currentNode = currentPath.last;
      final int currentDepth = currentPath.length - 1;

      if (shortestFoundDepth != null && currentDepth > shortestFoundDepth) {
        break;
      }

      if (currentNode == target) {
        resultPaths.add(currentPath);
        shortestFoundDepth = currentDepth;
        if (resultPaths.length >= 3) {
          // Limit to top 3 paths for clarity
          break;
        }
        continue;
      }

      final Set<String> children = graph[currentNode] ?? const <String>{};
      for (final String child in children) {
        if (currentPath.contains(child)) {
          continue; // Avoid cycles
        }
        final int nextDepth = currentDepth + 1;
        final int? prevDepth = visitedAtDepth[child];

        if (prevDepth == null || nextDepth <= prevDepth) {
          visitedAtDepth[child] = nextDepth;
          queue.add(<String>[...currentPath, child]);
        }
      }
    }

    return resultPaths.map((List<String> path) {
      return path.map((String name) {
        return DependencyNode(name: name, version: versions[name] ?? '');
      }).toList();
    }).toList();
  }

  /// Scans Dart source files and maps imported package names to code locations.
  Future<Map<String, List<ImportLocation>>> _scanCodeForPackageImports(
    List<Glob> excludeGlobs,
  ) async {
    final Map<String, List<ImportLocation>> imports =
        <String, List<ImportLocation>>{};

    for (final String dirName in const <String>['lib', 'bin', 'test', 'tool']) {
      final Directory d = Directory(p.join(projectPath, dirName));
      if (!d.existsSync()) {
        continue;
      }

      await for (final FileSystemEntity entity in d.list(recursive: true)) {
        if (entity is! File ||
            !entity.path.endsWith(FileConfig.dartExtension)) {
          continue;
        }

        final String relPath = _toNormalizedRelative(entity.path);
        if (_isGeneratedFile(relPath) ||
            _isExcluded(relPath, excludeGlobs) ||
            _isInsideNestedPackage(entity.path)) {
          continue;
        }

        try {
          final List<String> lines = await entity.readAsLines();
          bool inBlockComment = false;
          final List<String> headerLines = <String>[];

          for (int i = 0; i < lines.length; i++) {
            String line = lines[i].trim();

            if (inBlockComment) {
              if (line.contains('*/')) {
                inBlockComment = false;
                line = line.substring(line.indexOf('*/') + 2).trim();
              } else {
                headerLines.add('');
                continue;
              }
            }

            if (line.startsWith('/*')) {
              if (line.contains('*/')) {
                line = line.substring(line.indexOf('*/') + 2).trim();
              } else {
                inBlockComment = true;
                headerLines.add('');
                continue;
              }
            }

            if (line.startsWith('//') || line.isEmpty) {
              headerLines.add('');
              continue;
            }

            // In Dart, imports must appear before declarations.
            // If we encounter a top-level declaration, stop scanning for imports.
            if (_isDeclarationStart(line)) {
              break;
            }

            headerLines.add(lines[i]);
          }

          final String headerContent = headerLines.join('\n');
          for (final ({String packageName, int offset}) hit
              in AnalysisConfig.extractPackageDirectives(headerContent)) {
            final int lineIndex =
                '\n'.allMatches(headerContent.substring(0, hit.offset)).length;
            imports.putIfAbsent(hit.packageName, () => <ImportLocation>[]).add(
                  ImportLocation(
                    filePath: relPath,
                    lineNumber: lineIndex + 1,
                    importStatement: lines[lineIndex].trim(),
                  ),
                );
          }
        } catch (_) {}
      }
    }

    return imports;
  }

  /// Determines whether a line marks the beginning of a top-level declaration.
  static bool _isDeclarationStart(String line) {
    if (line.startsWith('import ') ||
        line.startsWith('export ') ||
        line.startsWith('library ') ||
        line.startsWith('part ')) {
      return false;
    }
    const List<String> declPrefixes = <String>[
      'class ',
      'abstract class ',
      'sealed class ',
      'base class ',
      'interface class ',
      'final class ',
      'enum ',
      'mixin ',
      'extension ',
      'typedef ',
      'void ',
      'Future<',
      'Stream<',
      'int ',
      'double ',
      'String ',
      'bool ',
      'final ',
      'const ',
      'var ',
      '@',
    ];
    for (final String prefix in declPrefixes) {
      if (line.startsWith(prefix)) {
        return true;
      }
    }
    return false;
  }

  /// Extract root package name from pubspec.yaml
  String _extractPackageName() {
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return 'project';
    }
    try {
      final dynamic doc = loadYaml(file.readAsStringSync());
      if (doc is Map && doc.containsKey('name')) {
        return doc['name'].toString();
      }
    } catch (_) {}
    return 'project';
  }

  /// Extract direct dependencies or dev_dependencies from pubspec.yaml
  Map<String, String> _extractDependencies(String section) {
    final Map<String, String> deps = <String, String>{};
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return deps;
    }

    try {
      final dynamic doc = loadYaml(file.readAsStringSync());
      if (doc is Map && doc.containsKey(section) && doc[section] is Map) {
        final Map<dynamic, dynamic> map = doc[section] as Map<dynamic, dynamic>;
        for (final MapEntry<dynamic, dynamic> entry in map.entries) {
          deps[entry.key.toString()] = entry.value.toString();
        }
      }
    } catch (_) {}
    return deps;
  }

  /// Parse pubspec.lock file
  Map<String, Map<String, String>> _parseLockFile() {
    final Map<String, Map<String, String>> packages =
        <String, Map<String, String>>{};
    final File file = File(p.join(projectPath, 'pubspec.lock'));
    if (!file.existsSync()) {
      return packages;
    }

    try {
      final dynamic doc = loadYaml(file.readAsStringSync());
      if (doc is Map && doc.containsKey('packages') && doc['packages'] is Map) {
        final Map<dynamic, dynamic> pkgs =
            doc['packages'] as Map<dynamic, dynamic>;
        for (final MapEntry<dynamic, dynamic> entry in pkgs.entries) {
          final String name = entry.key.toString();
          final dynamic val = entry.value;
          if (val is Map) {
            packages[name] = <String, String>{
              'dependency': val['dependency']?.toString() ?? 'transitive',
              'version': val['version']?.toString() ?? '',
            };
          }
        }
      }
    } catch (_) {}
    return packages;
  }

  /// Try loading graph from .dart_tool/package_graph.json
  bool _tryLoadFromPackageGraph(
    Map<String, Set<String>> graph,
    Map<String, String> versions,
    String rootName,
  ) {
    final File file =
        File(p.join(projectPath, '.dart_tool', 'package_graph.json'));
    if (!file.existsSync()) {
      return false;
    }

    try {
      final dynamic data = jsonDecode(file.readAsStringSync());
      if (data is Map &&
          data.containsKey('packages') &&
          data['packages'] is List) {
        final List<dynamic> pkgs = data['packages'] as List<dynamic>;
        for (final dynamic pkg in pkgs) {
          if (pkg is Map) {
            final String name = pkg['name']?.toString() ?? '';
            final String ver = pkg['version']?.toString() ?? '';
            if (name.isNotEmpty) {
              if (ver.isNotEmpty) {
                versions[name] = ver;
              }
              final Set<String> deps = <String>{};
              if (pkg['dependencies'] is List) {
                for (final dynamic d in pkg['dependencies'] as List<dynamic>) {
                  deps.add(d.toString());
                }
              }
              if (pkg['devDependencies'] is List) {
                for (final dynamic d
                    in pkg['devDependencies'] as List<dynamic>) {
                  deps.add(d.toString());
                }
              }
              graph[name] = deps;
            }
          }
        }
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Try loading package dependencies from .dart_tool/package_config.json
  bool _tryLoadFromPackageConfig(
    Map<String, Set<String>> graph,
    Map<String, String> versions,
    String rootName,
  ) {
    final File file =
        File(p.join(projectPath, '.dart_tool', 'package_config.json'));
    if (!file.existsSync()) {
      return false;
    }

    try {
      final dynamic data = jsonDecode(file.readAsStringSync());
      if (data is Map &&
          data.containsKey('packages') &&
          data['packages'] is List) {
        final List<dynamic> pkgs = data['packages'] as List<dynamic>;
        for (final dynamic pkg in pkgs) {
          if (pkg is Map) {
            final String name = pkg['name']?.toString() ?? '';
            final String? rootUriStr = pkg['rootUri']?.toString();
            if (name.isEmpty || rootUriStr == null) {
              continue;
            }

            Uri rootUri = Uri.parse(rootUriStr);
            if (!rootUri.isAbsolute) {
              final Uri baseUri = file.uri;
              rootUri = baseUri.resolveUri(rootUri);
            }

            final File pkgPubspec =
                File(p.join(rootUri.toFilePath(), 'pubspec.yaml'));
            if (pkgPubspec.existsSync()) {
              try {
                final dynamic doc = loadYaml(pkgPubspec.readAsStringSync());
                if (doc is Map) {
                  final String? ver = doc['version']?.toString();
                  if (ver != null && ver.isNotEmpty) {
                    versions[name] = ver;
                  }
                  final Set<String> deps = <String>{};
                  if (doc['dependencies'] is Map) {
                    final Map<dynamic, dynamic> m =
                        doc['dependencies'] as Map<dynamic, dynamic>;
                    deps.addAll(m.keys.map((dynamic k) => k.toString()));
                  }
                  graph[name] = deps;
                }
              } catch (_) {}
            }
          }
        }
        return graph.isNotEmpty;
      }
    } catch (_) {}
    return false;
  }

  /// Fallback: try invoking `dart pub deps --json`
  Future<bool> _tryLoadFromPubDeps(
    Map<String, Set<String>> graph,
    Map<String, String> versions,
    String rootName,
  ) async {
    try {
      final ProcessResult result = await Process.run(
        'dart',
        const <String>['pub', 'deps', '--json'],
        workingDirectory: projectPath,
      );
      if (result.exitCode == 0) {
        final dynamic data = jsonDecode(result.stdout.toString());
        if (data is Map &&
            data.containsKey('packages') &&
            data['packages'] is List) {
          final List<dynamic> pkgs = data['packages'] as List<dynamic>;
          for (final dynamic pkg in pkgs) {
            if (pkg is Map) {
              final String name = pkg['name']?.toString() ?? '';
              final String ver = pkg['version']?.toString() ?? '';
              if (name.isNotEmpty) {
                if (ver.isNotEmpty) {
                  versions[name] = ver;
                }
                final Set<String> deps = <String>{};
                if (pkg['dependencies'] is List) {
                  for (final dynamic d
                      in pkg['dependencies'] as List<dynamic>) {
                    deps.add(d.toString());
                  }
                }
                graph[name] = deps;
              }
            }
          }
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Checks if file matches any exclude glob.
  bool _isExcluded(String relPath, List<Glob> excludeGlobs) {
    for (final Glob glob in excludeGlobs) {
      if (glob.matches(relPath) || glob.matches(p.basename(relPath))) {
        return true;
      }
    }
    return false;
  }

  /// Checks if file is auto-generated Dart code.
  bool _isGeneratedFile(String relPath) {
    for (final String suffix in _generatedSuffixes) {
      if (relPath.endsWith(suffix)) {
        return true;
      }
    }
    return false;
  }

  /// Converts path to a normalized relative path from project root.
  String _toNormalizedRelative(String filePath) {
    final String rel = p.relative(filePath, from: projectPath);
    return rel.replaceAll(r'\', '/');
  }

  /// Checks whether [filePath] is inside a nested subpackage containing its own pubspec.yaml.
  bool _isInsideNestedPackage(String filePath) {
    final String absPath = p.normalize(p.absolute(filePath));
    final String rootAbs = p.normalize(p.absolute(projectPath));

    String current = p.dirname(absPath);
    while (current != rootAbs && current.length > rootAbs.length) {
      if (File(p.join(current, FileConfig.pubspecFile)).existsSync()) {
        return true;
      }
      final String parent = p.dirname(current);
      if (parent == current) {
        break;
      }
      current = parent;
    }
    return false;
  }
}
