/// Package Categorization Integration (Offline Client-Side).
library;

import 'dart:io';
import 'package:path/path.dart' as path;

import '../core/config.dart';
import 'services/local_categorizer.dart';

export 'models/package_category.dart';

/// Deprecated alias for [LocalCategorizer] kept for backwards compatibility.
@Deprecated('Use LocalCategorizer instead; FlutterGems scraping was removed.')
class GemsIntegration {
  /// Creates a [GemsIntegration] backed by offline [LocalCategorizer].
  GemsIntegration({String projectPath = '.'})
      : _localCategorizer = LocalCategorizer(projectPath: projectPath);

  final LocalCategorizer _localCategorizer;

  /// Underlying offline categorizer instance.
  LocalCategorizer get localCategorizer => _localCategorizer;

  /// Initialize the integration service.
  Future<void> initialize() => _localCategorizer.initialize();

  /// Classify a package locally and return its primary category.
  Future<String> classifyPackage(String packageName) =>
      _localCategorizer.classifyPackage(packageName);

  /// Get ranked categories for a package locally.
  Future<List<String>> getPackageCategories(String packageName) =>
      _localCategorizer.getPackageCategories(packageName);

  /// Clear the user cache file.
  static Future<void> clearCache() async {
    try {
      final File file = File(cacheFilePath);
      if (file.existsSync()) {
        await file.delete();
      }
    } on Exception {
      // Silently fail
    }
  }

  /// Get cache file path for external access.
  static String get cacheFilePath {
    final String homeDir = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    final String cacheDir =
        path.join(homeDir, CategorizationConfig.userCacheDirectory);
    return path.join(cacheDir, CategorizationConfig.cacheFileName);
  }
}
