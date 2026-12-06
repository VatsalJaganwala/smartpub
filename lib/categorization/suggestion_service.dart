/// Package Suggestion Service (Local Offline Learning).
///
/// Records user category overrides locally for the on-device classifier
/// without sending data to third-party endpoints.
library;

import 'models/package_suggestion.dart';
import 'services/local_ml_classifier.dart';

export 'models/package_suggestion.dart';

/// Service for recording local package categorization overrides.
class SuggestionService {
  /// Creates a local [SuggestionService].
  SuggestionService({
    LocalMlClassifier? classifier,
  }) : _classifier = classifier ?? LocalMlClassifier();

  final LocalMlClassifier _classifier;

  /// Records a package categorization override locally.
  Future<bool> submitSuggestion({
    required String packageName,
    required List<String> categories,
    String? notes,
  }) async {
    if (categories.isEmpty) return false;
    await _classifier.initialize();
    await _classifier.recordUserOverride(packageName, categories.first);
    return true;
  }

  /// Records multiple local categorization overrides.
  Future<int> submitBatchSuggestions(
    List<PackageSuggestion> suggestions,
  ) async {
    int successCount = 0;
    for (final PackageSuggestion suggestion in suggestions) {
      final bool ok = await submitSuggestion(
        packageName: suggestion.packageName,
        categories: suggestion.categories,
        notes: suggestion.notes,
      );
      if (ok) successCount++;
    }
    return successCount;
  }
}
