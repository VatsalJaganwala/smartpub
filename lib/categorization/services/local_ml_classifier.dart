/// Pure-Dart client-side ML classifier for dependency categorization.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../../core/config.dart';
import '../models/grouping_kpi.dart';
import '../models/package_context.dart';
import '../models/taxonomy.dart';
import 'embedded_model_weights.dart';

/// Offline Multinomial Naive Bayes + multi-signal feature classifier.
///
/// Combines:
/// 1. Local user-learned priors persisted in `~/.smartpub/local_model_priors.json`
/// 2. Curated ecosystem seed priors & transitive dependency signatures
/// 3. Weighted Naive Bayes token scoring across package name, pub-cache
///    `topics`/`description`/`README`, project folder context, co-imported
///    neighbors, and declaration section (`dependencies` vs `dev_dependencies`)
class LocalMlClassifier {
  /// Creates a [LocalMlClassifier].
  LocalMlClassifier({String? priorsFilePath})
      : _priorsFilePath = priorsFilePath ?? _defaultPriorsPath();

  final String _priorsFilePath;

  /// User-learned exact package -> category counts.
  final Map<String, Map<String, int>> _userPackageCounts =
      <String, Map<String, int>>{};

  /// User-learned token -> {category: count} counts from interactive overrides.
  final Map<String, Map<String, int>> _userTokenCounts =
      <String, Map<String, int>>{};

  static String _defaultPriorsPath() {
    final String homeDir = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return p.join(
      homeDir,
      CategorizationConfig.userCacheDirectory,
      'local_model_priors.json',
    );
  }

  /// Loads persisted user override priors from disk if available.
  Future<void> initialize() async {
    final File file = File(_priorsFilePath);
    if (!file.existsSync()) return;

    try {
      final dynamic decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;

      final dynamic pkgMap = decoded['packages'];
      if (pkgMap is Map) {
        for (final MapEntry<dynamic, dynamic> e in pkgMap.entries) {
          if (e.value is Map) {
            _userPackageCounts[e.key.toString()] = _toIntMap(e.value as Map);
          }
        }
      }

      final dynamic tokMap = decoded['tokens'];
      if (tokMap is Map) {
        for (final MapEntry<dynamic, dynamic> e in tokMap.entries) {
          if (e.value is Map) {
            _userTokenCounts[e.key.toString()] = _toIntMap(e.value as Map);
          }
        }
      }
    } on Exception {
      // Ignore corrupt local priors file safely.
    }
  }

  Map<String, int> _toIntMap(Map<dynamic, dynamic> raw) {
    final Map<String, int> result = <String, int>{};
    for (final MapEntry<dynamic, dynamic> entry in raw.entries) {
      final num? count = entry.value as num?;
      if (count != null) {
        result[entry.key.toString()] = count.toInt();
      }
    }
    return result;
  }

  /// Records a manual category override into local priors for online learning.
  Future<void> recordUserOverride(
    String packageName,
    String category, {
    PackageContext? context,
  }) async {
    final Map<String, int> pkgCounts =
        _userPackageCounts.putIfAbsent(packageName, () => <String, int>{});
    pkgCounts[category] = (pkgCounts[category] ?? 0) + 1;

    if (context != null) {
      for (final String token in _extractWeightedTokens(context).keys) {
        final Map<String, int> tokCounts =
            _userTokenCounts.putIfAbsent(token, () => <String, int>{});
        tokCounts[category] = (tokCounts[category] ?? 0) + 1;
      }
    }

    await _persistPriors();
  }

  Future<void> _persistPriors() async {
    final File file = File(_priorsFilePath);
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'packages': _userPackageCounts,
          'tokens': _userTokenCounts,
        }),
      );
    } on Exception {
      // Non-critical persistence error.
    }
  }

  /// Classifies [context] and returns ranked probabilities + KPIs.
  ClassificationPrediction classify(PackageContext context) {
    final Map<String, double> scores = <String, double>{
      for (final String cat in CategoryTaxonomy.fineCategories) cat: 0.0,
    };
    final List<String> reasons = <String>[];

    // 1. User-learned exact package override prior (strongest local signal).
    final Map<String, int>? learnedPkg =
        _userPackageCounts[context.packageName];
    if (learnedPkg != null && learnedPkg.isNotEmpty) {
      for (final MapEntry<String, int> entry in learnedPkg.entries) {
        scores[entry.key] = (scores[entry.key] ?? 0.0) + 16.0 * entry.value;
      }
      reasons.add('learned-user-prior');
    }

    // 2. Ecosystem seed prior (strong prior; still overridable by user learning).
    final String? seedCategory =
        EmbeddedModelWeights.seedCategories[context.packageName];
    if (seedCategory != null && scores.containsKey(seedCategory)) {
      scores[seedCategory] = scores[seedCategory]! + 12.0;
      reasons.add('ecosystem-seed:$seedCategory');
    }

    // 3. Transitive dependency signals from local pub-cache pubspec.yaml.
    for (final String dep in context.pubCacheDependencies) {
      final Map<String, double>? sig =
          EmbeddedModelWeights.transitiveSignals[dep];
      if (sig == null) continue;
      for (final MapEntry<String, double> e in sig.entries) {
        if (scores.containsKey(e.key)) {
          scores[e.key] = scores[e.key]! + e.value;
          reasons.add('transitive-dep:$dep');
        }
      }
    }

    // 4. Weighted multi-signal token Naive Bayes / linear log-likelihoods.
    final Map<String, double> tokens = _extractWeightedTokens(context);
    for (final MapEntry<String, double> tok in tokens.entries) {
      for (final String category in CategoryTaxonomy.fineCategories) {
        final double? weight =
            EmbeddedModelWeights.categoryTokenWeights[category]?[tok.key];
        if (weight != null) {
          scores[category] = scores[category]! + weight * tok.value;
        }
      }

      // Add user-learned token counts.
      final Map<String, int>? learnedTok = _userTokenCounts[tok.key];
      if (learnedTok != null) {
        for (final MapEntry<String, int> e in learnedTok.entries) {
          if (scores.containsKey(e.key)) {
            scores[e.key] = scores[e.key]! + 1.5 * e.value;
          }
        }
      }
    }

    // 5. Co-imported package neighborhood context (light tie-breaker only).
    for (final String neighbor in context.coImportedPackages) {
      final String? neighborCategory =
          EmbeddedModelWeights.seedCategories[neighbor];
      if (neighborCategory != null && scores.containsKey(neighborCategory)) {
        scores[neighborCategory] = scores[neighborCategory]! + 0.4;
      }
    }

    // 6. Section & usage-footprint priors.
    final bool hasTestingDep = context.pubCacheDependencies.any(
      (String d) => d == 'flutter_test' || d == 'test_api',
    );
    if (context.isDevDependency) {
      scores[CategoryTaxonomy.testing] = scores[CategoryTaxonomy.testing]! +
          (context.usedInTestOnly ? 2.2 : 0.8);
      final bool looksLikeDevTool = context.packageName.contains('launcher') ||
          context.packageName.contains('generator') ||
          context.packageName.contains('ume') ||
          context.packageName.contains('lint');
      scores[CategoryTaxonomy.developmentTools] =
          scores[CategoryTaxonomy.developmentTools]! +
              (looksLikeDevTool ? 3.2 : 1.2);
    } else if (context.usedInTestOnly && !context.usedInLib) {
      scores[CategoryTaxonomy.testing] =
          scores[CategoryTaxonomy.testing]! + 1.4;
    } else if (seedCategory != CategoryTaxonomy.testing && !hasTestingDep) {
      // Runtime `dependencies` used in lib/ must not be classified as Testing
      // due to incidental test imports or README testing sections.
      scores[CategoryTaxonomy.testing] = 0.0;
    }

    if (context.hasExecutables && !context.usedInLib) {
      scores[CategoryTaxonomy.developmentTools] =
          scores[CategoryTaxonomy.developmentTools]! + 2.0;
    }

    // Compute softmax probabilities over all fine categories.
    final List<MapEntry<String, double>> sorted = scores.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
          b.value.compareTo(a.value));

    final double maxScore = sorted.first.value;
    double sumExp = 0.0;
    final Map<String, double> probs = <String, double>{};
    for (final MapEntry<String, double> entry in sorted) {
      final double expVal =
          math.exp((entry.value - maxScore).clamp(-20.0, 0.0));
      probs[entry.key] = expVal;
      sumExp += expVal;
    }
    for (final String key in probs.keys.toList()) {
      probs[key] = probs[key]! / sumExp;
    }

    final String topCat = sorted.first.key;
    final double topProb = probs[topCat]!;
    final double secondProb = sorted.length > 1 ? probs[sorted[1].key]! : 0.0;
    final double margin = topProb - secondProb;

    // KPI confidence gate: avoid overconfident false-specific guesses when
    // no meaningful signals matched (all scores near 0).
    String finalCategory = topCat;
    if (maxScore < 1.2 || topProb < 0.20) {
      finalCategory = context.importingFileCount >= 2 && context.usedInLib
          ? CategoryTaxonomy.utilities
          : CategoryTaxonomy.miscellaneous;
    }

    return ClassificationPrediction(
      packageName: context.packageName,
      primaryCategory: finalCategory,
      rankedCategories:
          sorted.map((MapEntry<String, double> e) => e.key).toList(),
      confidence: topProb,
      margin: margin,
      reasons: reasons,
    );
  }

  /// Extracts normalized tokens weighted by source signal reliability.
  Map<String, double> _extractWeightedTokens(PackageContext context) {
    final Map<String, double> weights = <String, double>{};

    void addTokens(String text, double sourceWeight) {
      for (final String token in _tokenize(text)) {
        final double prev = weights[token] ?? 0.0;
        if (sourceWeight > prev) {
          weights[token] = sourceWeight;
        } else {
          // Diminishing additive boost when corroborated across multiple signals.
          weights[token] = prev + sourceWeight * 0.25;
        }
      }
    }

    addTokens(context.packageName, 2.6);
    for (final String topic in context.pubCacheTopics) {
      addTokens(topic, 2.4);
    }
    const Set<String> genericUiFolders = <String>{
      'widgets',
      'screens',
      'pages',
      'features',
      'presentation',
    };
    for (final String dirTok in context.directoryTokens) {
      if (!genericUiFolders.contains(dirTok)) {
        addTokens(dirTok, 0.8);
      }
    }
    if (context.pubCacheDescription.isNotEmpty) {
      addTokens(context.pubCacheDescription, 1.4);
    }
    if (context.pubCacheReadmeLead.isNotEmpty) {
      addTokens(context.pubCacheReadmeLead, 0.45);
    }

    return weights;
  }

  Iterable<String> _tokenize(String raw) sync* {
    for (final String part in raw.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
      if (part.length >= 2) {
        yield part;
      }
    }
  }
}
