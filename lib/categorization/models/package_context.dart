/// Local context extracted for a dependency and its host workspace.
library;

/// Multi-signal local context for classifying a single dependency.
class PackageContext {
  /// Creates a [PackageContext] from local project and pub-cache signals.
  const PackageContext({
    required this.packageName,
    this.isDevDependency = false,
    this.importCount = 0,
    this.importingFileCount = 0,
    this.totalProjectImportedDeps = 0,
    this.directoryTokens = const <String>[],
    this.coImportedPackages = const <String>[],
    this.usedInLib = false,
    this.usedInTestOnly = false,
    this.pubCacheTopics = const <String>[],
    this.pubCacheDescription = '',
    this.pubCacheReadmeLead = '',
    this.pubCacheDependencies = const <String>[],
    this.isFlutterPlugin = false,
    this.hasExecutables = false,
  });

  /// Dependency package name.
  final String packageName;

  /// Whether declared in `dev_dependencies`.
  final bool isDevDependency;

  /// Total import/export directive occurrences across scanned project files.
  final int importCount;

  /// Distinct project files importing or exporting this package.
  final int importingFileCount;

  /// Total distinct packages imported across the project.
  final int totalProjectImportedDeps;

  /// Normalized parent folder tokens from files importing this package.
  final List<String> directoryTokens;

  /// Other packages imported alongside this package in the same files.
  final List<String> coImportedPackages;

  /// Whether imported in `lib/` or `bin/`.
  final bool usedInLib;

  /// Whether imported only in `test/` or `tool/`.
  final bool usedInTestOnly;

  /// Topics from the package's local `pubspec.yaml` in pub cache.
  final List<String> pubCacheTopics;

  /// Description from the package's local `pubspec.yaml` in pub cache.
  final String pubCacheDescription;

  /// Lead text / headings from the package's local `README.md` in pub cache.
  final String pubCacheReadmeLead;

  /// Direct dependencies of the package from its local `pubspec.yaml`.
  final List<String> pubCacheDependencies;

  /// Whether the package declares a Flutter plugin section.
  final bool isFlutterPlugin;

  /// Whether the package declares CLI `executables`.
  final bool hasExecutables;
}

/// Aggregated local contexts for all packages in a workspace/project.
class WorkspacePackageContexts {
  /// Creates a [WorkspacePackageContexts] snapshot.
  const WorkspacePackageContexts({
    required this.contexts,
    required this.totalImportedCount,
  });

  /// Context keyed by package name.
  final Map<String, PackageContext> contexts;

  /// Total distinct packages imported in the project.
  final int totalImportedCount;

  /// Empty fallback snapshot.
  static const WorkspacePackageContexts empty = WorkspacePackageContexts(
    contexts: <String, PackageContext>{},
    totalImportedCount: 0,
  );
}
