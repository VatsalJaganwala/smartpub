/// Internal KPI and prediction models for adaptive client-side grouping.
library;

/// Grouping granularity tier derived from the project's imported package count.
enum GranularityTier {
  /// Small projects (< 8 imported packages): collapse into broad macro-groups.
  compact,

  /// Medium projects (8..17 imported packages): balanced + singleton merging.
  standard,

  /// Larger projects (18+ imported packages): full fine-grained categories.
  detailed,
}

/// Prediction produced by the client-side ML classifier for one package.
class ClassificationPrediction {
  /// Creates a [ClassificationPrediction].
  const ClassificationPrediction({
    required this.packageName,
    required this.primaryCategory,
    required this.rankedCategories,
    required this.confidence,
    required this.margin,
    this.reasons = const <String>[],
  });

  /// Package name classified.
  final String packageName;

  /// Winning category after KPI confidence gating.
  final String primaryCategory;

  /// Categories ordered from highest to lowest posterior probability.
  final List<String> rankedCategories;

  /// Softmax posterior probability (0.0–1.0) of [primaryCategory].
  final double confidence;

  /// Probability gap between top-1 and top-2 categories.
  final double margin;

  /// Internal diagnostic reasons (top matching signals).
  final List<String> reasons;
}

/// Internal KPI summary computed over a grouped dependency section.
class GroupingKpi {
  /// Creates a [GroupingKpi].
  const GroupingKpi({
    required this.granularityTier,
    required this.totalImportedCount,
    required this.meanConfidence,
    required this.coverageRatio,
    required this.singletonRatio,
  });

  /// Selected granularity tier.
  final GranularityTier granularityTier;

  /// Total imported dependencies used to select [granularityTier].
  final int totalImportedCount;

  /// Mean classifier confidence across grouped non-SDK packages.
  final double meanConfidence;

  /// Fraction of packages placed in non-Miscellaneous categories.
  final double coverageRatio;

  /// Fraction of categories containing only a single package.
  final double singletonRatio;
}
