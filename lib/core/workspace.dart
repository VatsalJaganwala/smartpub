/// Dart & Flutter Pub Workspace Support
///
/// Provides detection, resolution, and traversal of pub workspaces and monorepos.
library;

import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:yaml/yaml.dart';

import 'config.dart';

/// Detect whether [directoryPath] contains a workspace root `pubspec.yaml`.
bool isWorkspaceRoot(String directoryPath) =>
    PubWorkspace.isWorkspaceRoot(directoryPath);

/// Traverse and return all workspace member package paths from [rootPath].
List<String> getWorkspacePackages(String rootPath) =>
    PubWorkspace.getWorkspacePackages(rootPath);

/// Workspace manager for monorepo and pub workspace operations
class PubWorkspace {
  /// Loads and parses the `pubspec.yaml` map at [directoryPath].
  ///
  /// Returns `null` if the file doesn't exist or is not a YAML map.
  static Map<dynamic, dynamic>? loadPubspec(String directoryPath) {
    final File file = File(path.join(directoryPath, FileConfig.pubspecFile));
    if (!file.existsSync()) return null;

    try {
      final String content = file.readAsStringSync();
      final dynamic yamlData = loadYaml(content);
      if (yamlData is Map) {
        return Map<dynamic, dynamic>.from(yamlData);
      }
    } catch (_) {
      // Ignored - return null on parse error
    }
    return null;
  }

  /// Returns `true` if the `pubspec.yaml` at [directoryPath] defines a `workspace`.
  static bool isWorkspaceRoot(String directoryPath) {
    final Map<dynamic, dynamic>? pubspec = loadPubspec(directoryPath);
    if (pubspec == null) return false;
    return pubspec.containsKey('workspace');
  }

  /// Traverses all member packages listed in the `workspace` section of
  /// `pubspec.yaml` at [rootPath].
  ///
  /// Each member path is returned as a normalized path relative to [rootPath]
  /// or absolute if [rootPath] is absolute.
  static List<String> getWorkspacePackages(String rootPath) {
    final Map<dynamic, dynamic>? pubspec = loadPubspec(rootPath);
    if (pubspec == null) return <String>[];

    final dynamic workspaceValue = pubspec['workspace'];
    if (workspaceValue is! List) return <String>[];

    final String normalizedRoot = path.normalize(path.absolute(rootPath));
    final Set<String> seen = <String>{normalizedRoot};
    final List<String> packagePaths = <String>[];
    for (final dynamic member in workspaceValue) {
      if (member is String && member.trim().isNotEmpty) {
        final String resolvedPath = path.normalize(
          path.join(rootPath, member.trim()),
        );
        final String absoluteResolved =
            path.normalize(path.absolute(resolvedPath));
        if (seen.add(absoluteResolved)) {
          packagePaths.add(resolvedPath);
        }
      }
    }

    return packagePaths;
  }

  /// Extract the package name from `pubspec.yaml` at [directoryPath].
  ///
  /// Falls back to the directory basename if `name` is absent or unreadable.
  static String getPackageName(String directoryPath) {
    final Map<dynamic, dynamic>? pubspec = loadPubspec(directoryPath);
    if (pubspec != null && pubspec['name'] is String) {
      return pubspec['name'] as String;
    }
    final String base = path.basename(path.normalize(directoryPath));
    return base.isEmpty || base == '.' ? 'root' : base;
  }

  /// Resolves the list of package directories to analyze for [targetPath].
  ///
  /// If [targetPath] is a workspace root, returns the root followed by all
  /// workspace member packages (`[targetPath, ...members]`).
  /// Otherwise, returns only `[targetPath]`.
  static List<String> resolvePackagesToAnalyze(String targetPath) {
    if (isWorkspaceRoot(targetPath)) {
      final List<String> members = getWorkspacePackages(targetPath);
      return <String>[targetPath, ...members];
    }
    return <String>[targetPath];
  }
}
