/// Package categorization service (offline client-side).
library;

import 'cache_service.dart';
import 'local_categorizer.dart';

/// Categorizes packages locally without external APIs.
class PackageCategorizer {
  /// Creates a [PackageCategorizer].
  PackageCategorizer({
    required this.cacheService,
    LocalCategorizer? localCategorizer,
  }) : _localCategorizer = localCategorizer ?? LocalCategorizer();

  /// Local cache service
  final CacheService cacheService;

  final LocalCategorizer _localCategorizer;

  /// Initialize the categorizer
  Future<void> initialize() async {
    await cacheService.initialize();
    await _localCategorizer.initialize();
  }

  /// Classify a package and return its primary category locally
  Future<String> classifyPackage(String packageName) async =>
      _localCategorizer.classifyPackage(packageName);

  /// Get ranked categories for a package locally
  Future<List<String>> getPackageCategories(String packageName) async =>
      _localCategorizer.getPackageCategories(packageName);

  /// Clear the local cache
  Future<void> clearCache() async {
    await cacheService.clear();
  }
}
