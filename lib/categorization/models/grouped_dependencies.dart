/// Grouped dependencies model
library;

import '../../core/models/dependency_info.dart';
import 'grouping_kpi.dart';

/// Grouped dependencies data structure
class GroupedDependencies {
  /// Creates grouped dependencies
  const GroupedDependencies({
    required this.grouped,
    required this.categoryOrder,
    this.kpi,
  });

  /// Dependencies grouped by category
  final Map<String, List<DependencyInfo>> grouped;

  /// Order of categories
  final List<String> categoryOrder;

  /// Internal KPI summary for adaptive grouping
  final GroupingKpi? kpi;

  /// Get total number of packages
  int get totalPackages => grouped.values
      .fold(0, (int sum, List<DependencyInfo> deps) => sum + deps.length);

  /// Get number of categories
  int get categoryCount => grouped.length;
}
