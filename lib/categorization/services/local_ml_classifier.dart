/// Pure-Dart client-side TF-IDF + Multinomial Naive Bayes classifier.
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

/// Offline TF-IDF + Multinomial Naive Bayes dependency classifier.
///
/// Uses zero hardcoded package-name lookup tables. Instead, it scores:
/// 1. Category log-priors `P(c)`
/// 2. Learned unigram, bigram, transitive `dep:`, and `dev+` interaction weights
///    over package name, pub-cache `topics`/`description`/`README`, and
///    project folder context
/// 3. Local user-learned priors persisted in `~/.smartpub/local_model_priors.json`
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
      for (final String token in _extractWeightedFeatures(context).keys) {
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
      for (final String cat in CategoryTaxonomy.fineCategories)
        cat: EmbeddedModelWeights.categoryLogPriors[cat] ?? -3.0,
    };
    final List<String> reasons = <String>[];

    // 1. User-learned exact package override prior (strongest local signal).
    final Map<String, int>? learnedPkg =
        _userPackageCounts[context.packageName];
    if (learnedPkg != null && learnedPkg.isNotEmpty) {
      for (final MapEntry<String, int> entry in learnedPkg.entries) {
        scores[entry.key] = (scores[entry.key] ?? 0.0) + 18.0 * entry.value;
      }
      reasons.add('learned-user-prior');
    }

    // 2. TF-IDF + Naive Bayes feature scoring (unigrams, bigrams, dep:, dev+).
    final Map<String, double> features = _extractWeightedFeatures(context);
    double totalFeatureSignal = 0.0;

    for (final MapEntry<String, double> feat in features.entries) {
      for (final String category in CategoryTaxonomy.fineCategories) {
        final double? weight =
            EmbeddedModelWeights.categoryFeatureWeights[category]?[feat.key];
        if (weight != null) {
          final double contribution = weight * feat.value;
          scores[category] = scores[category]! + contribution;
          totalFeatureSignal += contribution;
        }
      }

      // Add user-learned feature counts.
      final Map<String, int>? learnedTok = _userTokenCounts[feat.key];
      if (learnedTok != null) {
        for (final MapEntry<String, int> e in learnedTok.entries) {
          if (scores.containsKey(e.key)) {
            scores[e.key] = scores[e.key]! + 1.5 * e.value;
          }
        }
      }
    }

    // 3. Co-imported package neighborhood context (light ML tie-breaker).
    for (final String neighbor in context.coImportedPackages) {
      final String? neighborCat = _inferNeighborCategory(neighbor);
      if (neighborCat != null && scores.containsKey(neighborCat)) {
        scores[neighborCat] = scores[neighborCat]! + 0.45;
        totalFeatureSignal += 0.45;
      }
    }

    // 4. Section & usage-footprint priors.
    final bool hasTestingDep = context.pubCacheDependencies.any(
      (String d) => d == 'flutter_test' || d == 'test_api',
    );
    if (context.isDevDependency) {
      scores[CategoryTaxonomy.testing] = scores[CategoryTaxonomy.testing]! +
          (context.usedInTestOnly ? 2.2 : 0.8);
      scores[CategoryTaxonomy.developmentTools] =
          scores[CategoryTaxonomy.developmentTools]! + 1.2;
    } else if (context.usedInTestOnly && !context.usedInLib) {
      scores[CategoryTaxonomy.testing] =
          scores[CategoryTaxonomy.testing]! + 1.4;
    } else if (!hasTestingDep &&
        !_hasExplicitTestingName(context.packageName)) {
      // Runtime `dependencies` used in lib/ must not be classified as Testing
      // due to incidental test imports or README testing sections.
      scores[CategoryTaxonomy.testing] = -10.0;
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
    // no meaningful features matched.
    String finalCategory = topCat;
    if ((totalFeatureSignal < 1.0 && learnedPkg == null) || topProb < 0.18) {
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

  /// Infers a co-imported neighbor's likely category from its name tokens.
  String? _inferNeighborCategory(String packageName) {
    final List<String> tokens = _tokenize(packageName).toList();
    if (tokens.isEmpty) return null;

    String? bestCat;
    double bestScore = 1.5; // Require clear signal before propagating.
    for (final String cat in CategoryTaxonomy.fineCategories) {
      double s = 0.0;
      final Map<String, double>? catW =
          EmbeddedModelWeights.categoryFeatureWeights[cat];
      if (catW == null) continue;
      for (final String t in tokens) {
        s += catW[t] ?? 0.0;
      }
      if (s > bestScore) {
        bestScore = s;
        bestCat = cat;
      }
    }
    return bestCat;
  }

  bool _hasExplicitTestingName(String name) {
    final List<String> parts = _tokenize(name).toList();
    return parts.any(
      (String t) =>
          t == 'test' ||
          t == 'testing' ||
          t == 'mock' ||
          t == 'mockito' ||
          t == 'mocktail' ||
          t == 'patrol' ||
          t == 'coverage',
    );
  }

  /// Extracts weighted unigram, bigram, `dep:`, and `dev+` features.
  Map<String, double> _extractWeightedFeatures(PackageContext context) {
    final Map<String, double> weights = <String, double>{};

    void addText(String text, double sourceWeight,
        {bool allowDevPair = false}) {
      final List<String> tokens = _tokenize(text).toList();
      for (int i = 0; i < tokens.length; i++) {
        final String tok = tokens[i];
        _accumulate(weights, tok, sourceWeight);

        if (allowDevPair && context.isDevDependency) {
          _accumulate(weights, 'dev+$tok', sourceWeight);
        }

        if (i + 1 < tokens.length) {
          final String bigram = '${tok}_${tokens[i + 1]}';
          _accumulate(weights, bigram, sourceWeight * 1.25);
        }
      }
    }

    addText(context.packageName, 2.4, allowDevPair: true);
    for (final String topic in context.pubCacheTopics) {
      addText(topic, 2.0, allowDevPair: true);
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
        addText(dirTok, 0.7);
      }
    }

    if (context.pubCacheDescription.isNotEmpty) {
      addText(context.pubCacheDescription, 1.3, allowDevPair: true);
    }
    if (context.pubCacheReadmeLead.isNotEmpty) {
      addText(context.pubCacheReadmeLead, 0.4);
    }

    for (final String dep in context.pubCacheDependencies) {
      _accumulate(weights, 'dep:${dep.toLowerCase()}', 2.2);
    }

    return weights;
  }

  void _accumulate(Map<String, double> weights, String key, double weight) {
    final double prev = weights[key] ?? 0.0;
    if (weight > prev) {
      weights[key] = weight;
    } else {
      weights[key] = prev + weight * 0.2;
    }
  }

  static const Set<String> _stopWords = <String>{
    'for',
    'with',
    'and',
    'the',
    'from',
    'that',
    'this',
    'into',
    'your',
    'dart',
    'flutter',
    'package',
    'packages',
    'library',
    'plugin',
    'app',
    'application',
    'core',
    'helper',
    'helpers',
    'bridge',
    'service',
    'services',
  };

  Iterable<String> _tokenize(String raw) sync* {
    for (final String part in raw.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
      if (part.length >= 2 && !_stopWords.contains(part)) {
        yield part;
      }
    }
  }
}
