/// Represents a code location where a package is imported.
class ImportLocation {
  const ImportLocation({
    required this.filePath,
    required this.lineNumber,
    required this.importStatement,
  });

  /// Path to the file containing the import.
  final String filePath;

  /// Line number of the import (1-based).
  final int lineNumber;

  /// Full import statement or URI.
  final String importStatement;

  @override
  String toString() => '$filePath:$lineNumber';
}

/// A node in a dependency tree path.
class DependencyNode {
  const DependencyNode({
    required this.name,
    this.version = '',
  });

  /// Package name.
  final String name;

  /// Package version (if resolved).
  final String version;

  @override
  String toString() => version.isNotEmpty ? '$name $version' : name;
}

/// Information about a transitive or direct package and its parentage.
class TransitiveUsageInfo {
  TransitiveUsageInfo({
    required this.packageName,
    this.version = '',
    this.isTransitive = true,
    this.isDirectMain = false,
    this.isDirectDev = false,
    List<List<DependencyNode>>? chains,
    List<ImportLocation>? codeImports,
  })  : chains = chains ?? <List<DependencyNode>>[],
        codeImports = codeImports ?? <ImportLocation>[];

  /// Package name.
  final String packageName;

  /// Resolved version string.
  final String version;

  /// Whether this is a transitive dependency.
  final bool isTransitive;

  /// Whether declared directly under dependencies.
  final bool isDirectMain;

  /// Whether declared directly under dev_dependencies.
  final bool isDirectDev;

  /// Chains of dependency paths leading from root down to this package.
  final List<List<DependencyNode>> chains;

  /// Places in the code where this package is directly imported.
  final List<ImportLocation> codeImports;

  /// Whether this package is directly imported in source code.
  bool get isDirectlyImportedInCode => codeImports.isNotEmpty;

  /// Whether this package is a transitive dependency that is directly imported
  /// in code without being declared in pubspec.yaml (a hygiene/stability violation).
  bool get isUndeclaredDirectUsage => isTransitive && isDirectlyImportedInCode;
}

/// Result of transitive dependency analysis.
class TransitiveAnalysisResult {
  const TransitiveAnalysisResult({
    required this.targetPackage,
    required this.allPackages,
    required this.undeclaredTransitives,
  });

  /// The target package queried (if run via `smartpub why <package>`).
  final String? targetPackage;

  /// All analyzed packages in the dependency tree.
  final Map<String, TransitiveUsageInfo> allPackages;

  /// Transitive dependencies that are imported directly in code but undeclared in pubspec.yaml.
  final List<TransitiveUsageInfo> undeclaredTransitives;

  /// Whether any undeclared transitive dependencies are used in code.
  bool get hasViolations => undeclaredTransitives.isNotEmpty;
}
