/// Package Grouping Service
///
/// Handles offline context-aware grouping of dependencies and rendering grouped
/// pubspec.yaml with category comment headers.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../core/models/dependency_info.dart';
import 'gems_integration.dart';
import 'models/grouped_dependencies.dart';
import 'models/grouping_kpi.dart';
import 'models/taxonomy.dart';
import 'services/adaptive_group_clusterer.dart';
import 'services/local_categorizer.dart';

export 'models/grouped_dependencies.dart' show GroupedDependencies;

/// Service for grouping dependencies by categories
class GroupingService {
  /// Creates a [GroupingService] powered by [LocalCategorizer].
  ///
  /// Accepts legacy [gemsIntegration] as fallback if [categorizer] is omitted.
  GroupingService({
    LocalCategorizer? categorizer,
    @Deprecated('Pass categorizer: LocalCategorizer(...) instead')
    this.gemsIntegration,
    this.groupOverrides,
    this.projectPath = '.',
    AdaptiveGroupClusterer? clusterer,
  })  : categorizer = categorizer ??
            gemsIntegration?.localCategorizer ??
            LocalCategorizer(projectPath: projectPath),
        _clusterer = clusterer ?? const AdaptiveGroupClusterer();

  /// Offline client-side categorizer
  final LocalCategorizer categorizer;

  /// Deprecated compatibility field
  @Deprecated('Use categorizer instead')
  final GemsIntegration? gemsIntegration;

  /// Local overrides for package categories
  final Map<String, String>? groupOverrides;

  /// Target project root path
  final String projectPath;

  final AdaptiveGroupClusterer _clusterer;

  /// Group dependencies using local context, ML classification, and adaptive KPIs.
  Future<GroupedDependencies> groupDependencies(
    List<DependencyInfo> dependencies, {
    int? totalProjectImportedCount,
  }) async {
    final ({
      Map<String, ClassificationPrediction> predictions,
      int totalImportedCount,
    }) batch = await categorizer.classifyBatch(dependencies);

    final int effectiveImportedCount = totalProjectImportedCount ??
        (batch.totalImportedCount > 0
            ? batch.totalImportedCount
            : dependencies.length);

    final ClusteredGroups clustered = _clusterer.cluster(
      dependencies: dependencies,
      predictions: batch.predictions,
      totalImportedCount: effectiveImportedCount,
      overrides: groupOverrides,
    );

    final Map<String, List<DependencyInfo>> grouped = clustered.grouped;
    for (final List<DependencyInfo> categoryDeps in grouped.values) {
      categoryDeps.sort(
        (DependencyInfo a, DependencyInfo b) => a.name.compareTo(b.name),
      );
    }

    final List<String> categoryOrder = grouped.keys.toList()
      ..sort(_compareCategoryPriority);

    return GroupedDependencies(
      grouped: grouped,
      categoryOrder: categoryOrder,
      kpi: clustered.kpi,
    );
  }

  /// Generate grouped pubspec.yaml content
  Future<String> generateGroupedPubspec(
    GroupedDependencies groupedDeps,
    GroupedDependencies groupedDevDeps, {
    String? projectPath,
  }) async {
    final String root = projectPath ?? this.projectPath;
    final File pubspecFile = File(p.join(root, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      throw Exception('pubspec.yaml not found');
    }

    final String originalContent = await pubspecFile.readAsString();
    final List<String> lines = originalContent.split('\n');

    final SectionInfo? devDependenciesSection =
        _findSection(lines, 'dev_dependencies');
    if (devDependenciesSection != null && groupedDevDeps.grouped.isNotEmpty) {
      _replaceDependencySection(
        lines,
        devDependenciesSection,
        groupedDevDeps,
      );
    }

    final SectionInfo? updatedDependenciesSection =
        _findSection(lines, 'dependencies');
    if (updatedDependenciesSection != null && groupedDeps.grouped.isNotEmpty) {
      _replaceDependencySection(
        lines,
        updatedDependenciesSection,
        groupedDeps,
      );
    }

    return lines.join('\n');
  }

  /// Generate minimal preview of grouped dependencies
  String generatePreview(
    GroupedDependencies groupedDeps,
    GroupedDependencies groupedDevDeps,
  ) {
    final StringBuffer buffer = StringBuffer();

    if (groupedDeps.grouped.isNotEmpty) {
      buffer.writeln('dependencies:');
      for (final String line in _buildCategoryLines(groupedDeps)) {
        buffer.writeln(line);
      }
      buffer.writeln();
    }

    if (groupedDevDeps.grouped.isNotEmpty) {
      buffer.writeln('dev_dependencies:');
      for (final String line in _buildCategoryLines(groupedDevDeps)) {
        buffer.writeln(line);
      }
    }

    return buffer.toString();
  }

  List<String> _buildCategoryLines(GroupedDependencies grouped) {
    final List<String> out = <String>[];
    for (final String category in grouped.categoryOrder) {
      final List<DependencyInfo> deps = grouped.grouped[category]!;
      if (deps.isEmpty) continue;

      out.add('  # $category');

      for (final DependencyInfo dep in deps) {
        if (dep.version == '{sdk: flutter}' || dep.version == 'sdk: flutter') {
          out.add('  ${dep.name}:');
          out.add('    sdk: flutter');
        } else {
          out.add('  ${dep.name}: ${dep.version}');
        }
      }

      if (category != grouped.categoryOrder.last) {
        out.add('');
      }
    }
    return out;
  }

  void _replaceDependencySection(
    List<String> lines,
    SectionInfo section,
    GroupedDependencies grouped,
  ) {
    final int removeStart = section.startIndex + 1;
    final int removeEnd =
        (section.endIndex + 1).clamp(removeStart, lines.length);
    lines.removeRange(removeStart, removeEnd);
    lines.insertAll(removeStart, _buildCategoryLines(grouped));
  }

  SectionInfo? _findSection(List<String> lines, String sectionName) {
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      if (line.trim() == '$sectionName:' &&
          !line.startsWith(' ') &&
          !line.startsWith('\t')) {
        int endIndex = lines.length - 1;

        for (int j = i + 1; j < lines.length; j++) {
          final String nextLine = lines[j];
          if (nextLine.isNotEmpty &&
              !nextLine.startsWith(' ') &&
              !nextLine.startsWith('\t') &&
              !nextLine.startsWith('#') &&
              nextLine.trim().endsWith(':')) {
            endIndex = j - 1;
            break;
          }
        }

        return SectionInfo(
          name: sectionName,
          startIndex: i,
          endIndex: endIndex,
        );
      }
    }
    return null;
  }

  int _compareCategoryPriority(String a, String b) {
    final int indexA = CategoryTaxonomy.priorityOrder.indexOf(a);
    final int indexB = CategoryTaxonomy.priorityOrder.indexOf(b);

    if (indexA != -1 && indexB != -1) {
      return indexA.compareTo(indexB);
    }
    if (indexA != -1) return -1;
    if (indexB != -1) return 1;
    return a.compareTo(b);
  }
}

/// Section information for pubspec parsing
class SectionInfo {
  SectionInfo({
    required this.name,
    required this.startIndex,
    required this.endIndex,
  });

  /// Section name
  final String name;

  /// Start line index
  final int startIndex;

  /// End line index
  int endIndex;
}

/// Load group overrides from file
Future<Map<String, String>?> loadGroupOverrides({
  String projectPath = '.',
}) async {
  final File file = File(p.join(projectPath, 'group-overrides.yaml'));
  if (!file.existsSync()) {
    return null;
  }

  try {
    final String content = await file.readAsString();
    final dynamic yamlData = loadYaml(content);
    if (yamlData is! Map) return null;

    final Map<String, String> overrides = <String, String>{};
    for (final MapEntry<dynamic, dynamic> entry in yamlData.entries) {
      overrides[entry.key.toString()] = entry.value.toString();
    }

    return overrides;
  } catch (e) {
    return null;
  }
}

/// Save group overrides to file
Future<void> saveGroupOverrides(
  Map<String, String> overrides, {
  String projectPath = '.',
}) async {
  final File file = File(p.join(projectPath, 'group-overrides.yaml'));

  final StringBuffer buffer = StringBuffer();
  buffer.writeln('# Package category overrides');
  buffer.writeln('# Format: package_name: Category Name');
  buffer.writeln();

  final List<String> sortedKeys = overrides.keys.toList()..sort();
  for (final String key in sortedKeys) {
    buffer.writeln('$key: ${overrides[key]}');
  }

  await file.writeAsString(buffer.toString());
}
