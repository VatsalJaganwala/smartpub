/// Offline client-side package categorization coordinator.
library;

import '../../core/models/dependency_info.dart';
import '../models/grouping_kpi.dart';
import '../models/package_context.dart';
import '../models/taxonomy.dart';
import 'local_ml_classifier.dart';
import 'package_context_extractor.dart';

/// Coordinates local context extraction, ML classification, and online learning.
class LocalCategorizer {
  /// Creates an offline [LocalCategorizer].
  LocalCategorizer({
    this.projectPath = '.',
    LocalMlClassifier? classifier,
    PackageContextExtractor? contextExtractor,
  })  : _classifier = classifier ?? LocalMlClassifier(),
        _contextExtractor = contextExtractor ??
            PackageContextExtractor(projectPath: projectPath);

  /// Target project root directory.
  final String projectPath;

  final LocalMlClassifier _classifier;
  final PackageContextExtractor _contextExtractor;

  WorkspacePackageContexts? _cachedSnapshot;

  /// Initializes local model priors from disk.
  Future<void> initialize() async {
    await _classifier.initialize();
  }

  /// Extracts project context and classifies all [dependencies] locally.
  Future<
      ({
        Map<String, ClassificationPrediction> predictions,
        int totalImportedCount,
      })> classifyBatch(List<DependencyInfo> dependencies) async {
    final WorkspacePackageContexts snapshot =
        await _contextExtractor.extract(dependencies);
    _cachedSnapshot = snapshot;

    final Map<String, ClassificationPrediction> predictions =
        <String, ClassificationPrediction>{};

    for (final DependencyInfo dep in dependencies) {
      if (dep.name == 'flutter' || dep.name == 'flutter_localizations') {
        predictions[dep.name] = ClassificationPrediction(
          packageName: dep.name,
          primaryCategory: CategoryTaxonomy.sdk,
          rankedCategories: const <String>[CategoryTaxonomy.sdk],
          confidence: 1.0,
          margin: 1.0,
        );
        continue;
      }

      final PackageContext ctx = snapshot.contexts[dep.name] ??
          PackageContext(
            packageName: dep.name,
            isDevDependency: dep.section == DependencySection.devDependencies,
            usedInLib: dep.usedInLib || dep.usedInBin,
            usedInTestOnly:
                !dep.usedInLib && (dep.usedInTest || dep.usedInTool),
          );
      predictions[dep.name] = _classifier.classify(ctx);
    }

    return (
      predictions: predictions,
      totalImportedCount: snapshot.totalImportedCount,
    );
  }

  /// Classifies a single package using cached context or a minimal fallback.
  Future<String> classifyPackage(String packageName) async {
    final ClassificationPrediction pred = await predictPackage(packageName);
    return pred.primaryCategory;
  }

  /// Returns ranked categories for [packageName].
  Future<List<String>> getPackageCategories(String packageName) async {
    final ClassificationPrediction pred = await predictPackage(packageName);
    return <String>[
      pred.primaryCategory,
      ...pred.rankedCategories
          .where((String c) => c != pred.primaryCategory)
          .take(4),
    ];
  }

  /// Returns full [ClassificationPrediction] for [packageName].
  Future<ClassificationPrediction> predictPackage(String packageName) async {
    if (packageName == 'flutter') {
      return const ClassificationPrediction(
        packageName: 'flutter',
        primaryCategory: CategoryTaxonomy.sdk,
        rankedCategories: <String>[CategoryTaxonomy.sdk],
        confidence: 1.0,
        margin: 1.0,
      );
    }

    PackageContext? ctx = _cachedSnapshot?.contexts[packageName];
    if (ctx == null) {
      final WorkspacePackageContexts snap =
          await _contextExtractor.extract(<DependencyInfo>[
        DependencyInfo(
          name: packageName,
          version: '',
          section: DependencySection.dependencies,
          status: DependencyStatus.used,
          usedInLib: true,
          usedInTest: false,
          usedInBin: false,
          usedInTool: false,
        ),
      ]);
      ctx = snap.contexts[packageName];
    }

    return _classifier.classify(
      ctx ?? PackageContext(packageName: packageName),
    );
  }

  /// Persists a user override so the client classifier learns from feedback.
  Future<void> recordUserOverride(String packageName, String category) async {
    await _classifier.recordUserOverride(
      packageName,
      category,
      context: _cachedSnapshot?.contexts[packageName],
    );
  }
}
