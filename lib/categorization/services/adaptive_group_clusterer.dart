/// KPI-driven adaptive group clustering based on project dependency count.
library;

import '../../core/config.dart';
import '../../core/models/dependency_info.dart';
import '../models/grouping_kpi.dart';
import '../models/taxonomy.dart';

/// Output from [AdaptiveGroupClusterer] with final categories and KPIs.
class ClusteredGroups {
  /// Creates a [ClusteredGroups] result.
  const ClusteredGroups({
    required this.grouped,
    required this.kpi,
  });

  /// Final map of category -> dependencies.
  final Map<String, List<DependencyInfo>> grouped;

  /// Internal KPI summary for the clustering pass.
  final GroupingKpi kpi;
}

/// Adapts category granularity using total imported dependency count and KPIs.
class AdaptiveGroupClusterer {
  /// Creates an [AdaptiveGroupClusterer].
  const AdaptiveGroupClusterer();

  /// Determines [GranularityTier] from the number of imported packages.
  static GranularityTier selectTier(int totalImportedCount) {
    if (totalImportedCount < 8) return GranularityTier.compact;
    if (totalImportedCount < 18) return GranularityTier.standard;
    return GranularityTier.detailed;
  }

  /// Clusters [dependencies] using [predictions], [overrides], and [totalImportedCount].
  ClusteredGroups cluster({
    required List<DependencyInfo> dependencies,
    required Map<String, ClassificationPrediction> predictions,
    required int totalImportedCount,
    Map<String, String>? overrides,
  }) {
    final GranularityTier tier = selectTier(totalImportedCount);
    final Map<String, List<DependencyInfo>> grouped =
        <String, List<DependencyInfo>>{};
    final Set<String> pinnedOverrides = <String>{};

    for (final DependencyInfo dep in dependencies) {
      if (dep.name == AnalysisConfig.flutterSdk ||
          dep.name == 'flutter_localizations') {
        grouped
            .putIfAbsent(CategoryTaxonomy.sdk, () => <DependencyInfo>[])
            .add(dep);
        continue;
      }

      if (overrides != null && overrides.containsKey(dep.name)) {
        final String customCat = overrides[dep.name]!;
        pinnedOverrides.add(dep.name);
        grouped.putIfAbsent(customCat, () => <DependencyInfo>[]).add(dep);
        continue;
      }

      final String rawCategory = predictions[dep.name]?.primaryCategory ??
          CategoryTaxonomy.miscellaneous;
      final String targetCategory = tier == GranularityTier.compact
          ? CategoryTaxonomy.toMacroGroup(rawCategory)
          : rawCategory;

      grouped.putIfAbsent(targetCategory, () => <DependencyInfo>[]).add(dep);
    }

    if (tier != GranularityTier.compact) {
      _consolidateSparseSingletons(
        grouped: grouped,
        predictions: predictions,
        pinnedOverrides: pinnedOverrides,
        tier: tier,
      );
    }

    final GroupingKpi kpi = _computeKpi(
      grouped: grouped,
      predictions: predictions,
      tier: tier,
      totalImportedCount: totalImportedCount,
    );

    return ClusteredGroups(grouped: grouped, kpi: kpi);
  }

  void _consolidateSparseSingletons({
    required Map<String, List<DependencyInfo>> grouped,
    required Map<String, ClassificationPrediction> predictions,
    required Set<String> pinnedOverrides,
    required GranularityTier tier,
  }) {
    final List<String> nonSdkCats =
        grouped.keys.where((String c) => c != CategoryTaxonomy.sdk).toList();
    if (nonSdkCats.isEmpty) return;

    final int singletons =
        nonSdkCats.where((String c) => grouped[c]!.length == 1).length;
    final double singletonRatio = singletons / nonSdkCats.length;

    // Group categories by macro parent to detect mergeable siblings.
    final Map<String, List<String>> byMacro = <String, List<String>>{};
    for (final String cat in nonSdkCats) {
      final String macro = CategoryTaxonomy.toMacroGroup(cat);
      byMacro.putIfAbsent(macro, () => <String>[]).add(cat);
    }

    for (final String cat in nonSdkCats) {
      final List<DependencyInfo>? items = grouped[cat];
      if (items == null || items.length != 1) continue;

      final DependencyInfo sole = items.first;
      if (pinnedOverrides.contains(sole.name)) continue;

      final String macro = CategoryTaxonomy.toMacroGroup(cat);
      if (macro == cat) continue;

      final double conf = predictions[sole.name]?.confidence ?? 0.0;
      final bool hasSiblingInMacro = (byMacro[macro]?.length ?? 0) > 1;
      final bool shouldMerge = tier == GranularityTier.standard
          ? (conf < 0.65 || (singletonRatio > 0.50 && hasSiblingInMacro))
          : (conf < 0.35 && singletonRatio > 0.65 && hasSiblingInMacro);

      if (shouldMerge) {
        grouped.remove(cat);
        grouped.putIfAbsent(macro, () => <DependencyInfo>[]).add(sole);
      }
    }
  }

  GroupingKpi _computeKpi({
    required Map<String, List<DependencyInfo>> grouped,
    required Map<String, ClassificationPrediction> predictions,
    required GranularityTier tier,
    required int totalImportedCount,
  }) {
    final List<String> nonSdkCats =
        grouped.keys.where((String c) => c != CategoryTaxonomy.sdk).toList();

    int nonSdkTotal = 0;
    int nonMiscCount = 0;
    double confSum = 0.0;
    int confCount = 0;

    for (final String cat in nonSdkCats) {
      final List<DependencyInfo> deps = grouped[cat]!;
      nonSdkTotal += deps.length;
      if (cat != CategoryTaxonomy.miscellaneous) {
        nonMiscCount += deps.length;
      }
      for (final DependencyInfo dep in deps) {
        final ClassificationPrediction? pred = predictions[dep.name];
        if (pred != null) {
          confSum += pred.confidence;
          confCount++;
        }
      }
    }

    final int singletonCats =
        nonSdkCats.where((String c) => grouped[c]!.length == 1).length;

    return GroupingKpi(
      granularityTier: tier,
      totalImportedCount: totalImportedCount,
      meanConfidence: confCount == 0 ? 1.0 : confSum / confCount,
      coverageRatio: nonSdkTotal == 0 ? 1.0 : nonMiscCount / nonSdkTotal,
      singletonRatio:
          nonSdkCats.isEmpty ? 0.0 : singletonCats / nonSdkCats.length,
    );
  }
}
