import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smartpub/categorization/models/grouping_kpi.dart';
import 'package:smartpub/categorization/models/package_context.dart';
import 'package:smartpub/categorization/models/taxonomy.dart';
import 'package:smartpub/categorization/services/local_ml_classifier.dart';
import 'package:test/test.dart';

void main() {
  group('LocalMlClassifier', () {
    late Directory tempDir;
    late LocalMlClassifier classifier;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('smartpub_ml_test_');
      classifier = LocalMlClassifier(
        priorsFilePath: p.join(tempDir.path, 'local_model_priors.json'),
      );
      await classifier.initialize();
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('classifies unseen package names using pub-cache metadata and context',
        () {
      const PackageContext mlCtx = PackageContext(
        packageName: 'acme_vision_v2',
        importCount: 3,
        importingFileCount: 2,
        usedInLib: true,
        directoryTokens: <String>['ml', 'scanner'],
        coImportedPackages: <String>['camera', 'image'],
        pubCacheTopics: <String>['machine-learning', 'ocr'],
        pubCacheDescription:
            'On-device optical character recognition and text detection using ML models.',
        pubCacheDependencies: <String>['google_mlkit_commons'],
        isFlutterPlugin: true,
      );

      final ClassificationPrediction pred = classifier.classify(mlCtx);
      expect(pred.primaryCategory, equals(CategoryTaxonomy.mlAi));
      expect(pred.confidence, greaterThan(0.5));
    });

    test(
        'disambiguates context-dependent packages by import folder and co-imports',
        () {
      const PackageContext netCtx = PackageContext(
        packageName: 'acme_core_bridge',
        importCount: 4,
        importingFileCount: 3,
        usedInLib: true,
        directoryTokens: <String>['network', 'api'],
        coImportedPackages: <String>['dio', 'http'],
        pubCacheDescription: 'Core helper bridge for application services.',
      );

      const PackageContext uiCtx = PackageContext(
        packageName: 'acme_core_bridge',
        importCount: 4,
        importingFileCount: 3,
        usedInLib: true,
        directoryTokens: <String>['ui', 'widgets', 'screens'],
        coImportedPackages: <String>['flutter_svg', 'shimmer'],
        pubCacheDescription: 'Core helper bridge for application services.',
      );

      expect(classifier.classify(netCtx).primaryCategory,
          equals(CategoryTaxonomy.networking));
      expect(classifier.classify(uiCtx).primaryCategory,
          equals(CategoryTaxonomy.uiComponents));
    });

    test('learns and persists user overrides locally', () async {
      const PackageContext ctx = PackageContext(
        packageName: 'internal_xyz_tool',
        pubCacheDescription: 'Internal proprietary utility helper.',
      );

      await classifier.recordUserOverride(
        'internal_xyz_tool',
        CategoryTaxonomy.authentication,
        context: ctx,
      );

      // Re-instantiate classifier pointing at same priors file to verify persistence
      final LocalMlClassifier reloaded = LocalMlClassifier(
        priorsFilePath: p.join(tempDir.path, 'local_model_priors.json'),
      );
      await reloaded.initialize();

      final ClassificationPrediction pred = reloaded.classify(ctx);
      expect(pred.primaryCategory, equals(CategoryTaxonomy.authentication));
    });

    test(
        'achieves >= 85% accuracy on a labeled corpus of Flutter/Dart packages',
        () {
      final List<({PackageContext ctx, String expected})> benchmark =
          <({PackageContext ctx, String expected})>[
        // Known & unseen State Management
        (
          ctx: const PackageContext(
              packageName: 'flutter_bloc', usedInLib: true, importCount: 6),
          expected: CategoryTaxonomy.stateManagement,
        ),
        (
          ctx: const PackageContext(
              packageName: 'riverpod', usedInLib: true, importCount: 5),
          expected: CategoryTaxonomy.stateManagement,
        ),
        (
          ctx: const PackageContext(
            packageName: 'flux_store_x',
            usedInLib: true,
            directoryTokens: <String>['state', 'cubit'],
            pubCacheTopics: <String>['state-management'],
            pubCacheDescription: 'Reactive observable state store for Flutter.',
          ),
          expected: CategoryTaxonomy.stateManagement,
        ),
        // Networking
        (
          ctx: const PackageContext(
              packageName: 'dio', usedInLib: true, importCount: 4),
          expected: CategoryTaxonomy.networking,
        ),
        (
          ctx: const PackageContext(
            packageName: 'rest_pulse',
            usedInLib: true,
            directoryTokens: <String>['network', 'api'],
            pubCacheTopics: <String>['http', 'rest'],
            pubCacheDescription: 'Async HTTP client with GraphQL and REST.',
            pubCacheDependencies: <String>['http_parser'],
          ),
          expected: CategoryTaxonomy.networking,
        ),
        // Database & Storage
        (
          ctx: const PackageContext(
              packageName: 'drift', usedInLib: true, importCount: 3),
          expected: CategoryTaxonomy.database,
        ),
        (
          ctx: const PackageContext(
            packageName: 'bolt_orm',
            usedInLib: true,
            directoryTokens: <String>['db', 'database'],
            pubCacheTopics: <String>['sqlite', 'database'],
            pubCacheDescription: 'Reactive SQLite ORM database for Dart.',
            pubCacheDependencies: <String>['sqlite3'],
          ),
          expected: CategoryTaxonomy.database,
        ),
        (
          ctx: const PackageContext(
              packageName: 'shared_preferences', usedInLib: true),
          expected: CategoryTaxonomy.storage,
        ),
        (
          ctx: const PackageContext(
            packageName: 'vault_keychain',
            usedInLib: true,
            directoryTokens: <String>['storage'],
            pubCacheDescription:
                'Encrypted local key-value storage using platform keystore.',
          ),
          expected: CategoryTaxonomy.storage,
        ),
        // Navigation
        (
          ctx: const PackageContext(packageName: 'go_router', usedInLib: true),
          expected: CategoryTaxonomy.navigation,
        ),
        (
          ctx: const PackageContext(
            packageName: 'wayfinder_nav',
            usedInLib: true,
            directoryTokens: <String>['routes', 'navigation'],
            pubCacheTopics: <String>['routing', 'navigation'],
            pubCacheDescription:
                'Declarative deep-link router and navigation stack for Flutter.',
          ),
          expected: CategoryTaxonomy.navigation,
        ),
        // UI Components, Animation, Charts, Forms, Maps
        (
          ctx:
              const PackageContext(packageName: 'flutter_svg', usedInLib: true),
          expected: CategoryTaxonomy.uiComponents,
        ),
        (
          ctx: const PackageContext(
            packageName: 'glass_panel_kit',
            usedInLib: true,
            directoryTokens: <String>['widgets', 'ui'],
            pubCacheDescription:
                'Material and Cupertino UI widget components for responsive cards.',
          ),
          expected: CategoryTaxonomy.uiComponents,
        ),
        (
          ctx: const PackageContext(packageName: 'lottie', usedInLib: true),
          expected: CategoryTaxonomy.animation,
        ),
        (
          ctx: const PackageContext(
            packageName: 'spring_motion',
            usedInLib: true,
            pubCacheTopics: <String>['animation'],
            pubCacheDescription:
                'Physics-based spring transitions and keyframe animations.',
          ),
          expected: CategoryTaxonomy.animation,
        ),
        (
          ctx: const PackageContext(packageName: 'fl_chart', usedInLib: true),
          expected: CategoryTaxonomy.charts,
        ),
        (
          ctx: const PackageContext(
            packageName: 'spark_plot',
            usedInLib: true,
            pubCacheDescription:
                'Interactive bar, pie, and line chart visualization widgets.',
          ),
          expected: CategoryTaxonomy.charts,
        ),
        (
          ctx: const PackageContext(
            packageName: 'reactive_forms',
            usedInLib: true,
          ),
          expected: CategoryTaxonomy.forms,
        ),
        (
          ctx: const PackageContext(
            packageName: 'google_maps_flutter',
            usedInLib: true,
          ),
          expected: CategoryTaxonomy.maps,
        ),
        // Media & Camera, ML & AI
        (
          ctx: const PackageContext(
            packageName: 'image_picker',
            usedInLib: true,
          ),
          expected: CategoryTaxonomy.mediaCamera,
        ),
        (
          ctx: const PackageContext(
            packageName: 'audio_wave_player',
            usedInLib: true,
            pubCacheDescription:
                'Low-latency audio and video media player plugin for Flutter.',
            isFlutterPlugin: true,
          ),
          expected: CategoryTaxonomy.mediaCamera,
        ),
        (
          ctx: const PackageContext(
            packageName: 'google_mlkit_text_recognition',
            usedInLib: true,
          ),
          expected: CategoryTaxonomy.mlAi,
        ),
        (
          ctx: const PackageContext(
            packageName: 'local_llm_runner',
            usedInLib: true,
            pubCacheTopics: <String>['ai', 'machine-learning'],
            pubCacheDescription:
                'Run on-device neural network inference and embeddings.',
          ),
          expected: CategoryTaxonomy.mlAi,
        ),
        // Auth & Firebase
        (
          ctx: const PackageContext(
            packageName: 'local_auth',
            usedInLib: true,
          ),
          expected: CategoryTaxonomy.authentication,
        ),
        (
          ctx: const PackageContext(
            packageName: 'oidc_sso_client',
            usedInLib: true,
            directoryTokens: <String>['auth'],
            pubCacheDescription:
                'OAuth2 and OpenID Connect JWT authentication flow helper.',
          ),
          expected: CategoryTaxonomy.authentication,
        ),
        (
          ctx: const PackageContext(
            packageName: 'firebase_analytics',
            usedInLib: true,
            pubCacheDependencies: <String>['firebase_core'],
          ),
          expected: CategoryTaxonomy.firebase,
        ),
        // Testing, Dev Tools, Utilities
        (
          ctx: const PackageContext(
            packageName: 'mocktail',
            isDevDependency: true,
            usedInTestOnly: true,
          ),
          expected: CategoryTaxonomy.testing,
        ),
        (
          ctx: const PackageContext(
            packageName: 'golden_toolkit_plus',
            isDevDependency: true,
            usedInTestOnly: true,
            pubCacheDescription:
                'Snapshot and widget testing assertions for Flutter.',
            pubCacheDependencies: <String>['flutter_test'],
          ),
          expected: CategoryTaxonomy.testing,
        ),
        (
          ctx: const PackageContext(
            packageName: 'build_runner',
            isDevDependency: true,
          ),
          expected: CategoryTaxonomy.developmentTools,
        ),
        (
          ctx: const PackageContext(
            packageName: 'dto_codegen',
            isDevDependency: true,
            pubCacheDescription:
                'Source code generator and static analyzer builder.',
            pubCacheDependencies: <String>['analyzer', 'build', 'source_gen'],
          ),
          expected: CategoryTaxonomy.developmentTools,
        ),
        (
          ctx: const PackageContext(packageName: 'intl', usedInLib: true),
          expected: CategoryTaxonomy.utilities,
        ),
        (
          ctx: const PackageContext(packageName: 'uuid', usedInLib: true),
          expected: CategoryTaxonomy.utilities,
        ),
        (
          ctx: const PackageContext(
            packageName: 'chronos_fmt',
            usedInLib: true,
            pubCacheDescription:
                'Lightweight date formatting, slugify, and string utilities.',
          ),
          expected: CategoryTaxonomy.utilities,
        ),
      ];

      int correct = 0;
      for (final item in benchmark) {
        final String predicted = classifier.classify(item.ctx).primaryCategory;
        if (predicted == item.expected) {
          correct++;
        }
      }

      final double accuracy = correct / benchmark.length;
      expect(
        accuracy,
        greaterThanOrEqualTo(0.85),
        reason:
            'Expected >= 85% offline ML accuracy, got ${(accuracy * 100).toStringAsFixed(1)}% ($correct/${benchmark.length})',
      );
    });

    test(
        'avoids GitHub-observed misclassifications (seeds & README test noise)',
        () {
      const PackageContext cachedNetImg = PackageContext(
        packageName: 'cached_network_image',
        usedInLib: true,
        pubCacheDescription:
            'Flutter library to load and cache network images.',
        pubCacheTopics: <String>['network', 'image', 'cache'],
      );
      expect(
        classifier.classify(cachedNetImg).primaryCategory,
        equals(CategoryTaxonomy.uiComponents),
      );

      const PackageContext launcherIcons = PackageContext(
        packageName: 'flutter_launcher_icons',
        isDevDependency: true,
        pubCacheDescription:
            'A command-line tool which simplifies updating launcher icons.',
      );
      expect(
        classifier.classify(launcherIcons).primaryCategory,
        equals(CategoryTaxonomy.developmentTools),
      );

      const PackageContext analyzerPkg = PackageContext(
        packageName: 'analyzer',
        usedInLib: true,
        pubCacheDescription:
            'Static analyzer for Dart source code and AST parsing.',
      );
      expect(
        classifier.classify(analyzerPkg).primaryCategory,
        equals(CategoryTaxonomy.developmentTools),
      );

      const PackageContext readmeTestNoise = PackageContext(
        packageName: 'acme_speech_engine',
        isDevDependency: false,
        usedInLib: true,
        pubCacheDescription: 'On-device speech recognition and audio capture.',
        pubCacheReadmeLead:
            '## Testing\nRun flutter test to test assertions and mock streams.',
      );
      expect(
        classifier.classify(readmeTestNoise).primaryCategory,
        isNot(equals(CategoryTaxonomy.testing)),
      );
    });

    test('prevents folder bleed, test bleed, and covers newly audited seeds',
        () {
      const PackageContext checkedYaml = PackageContext(
        packageName: 'checked_yaml',
        usedInLib: true,
        pubCacheDescription:
            'Generate more helpful exceptions when decoding YAML.',
      );
      expect(
        classifier.classify(checkedYaml).primaryCategory,
        equals(CategoryTaxonomy.utilities),
      );

      // Utility imported inside lib/ui/widgets/ should not flip to UI Components
      const PackageContext clockInUi = PackageContext(
        packageName: 'acme_clock_util',
        usedInLib: true,
        directoryTokens: <String>['ui', 'widgets'],
        pubCacheDescription: 'Monotonic stopwatch and date time helper.',
      );
      expect(
        classifier.classify(clockInUi).primaryCategory,
        equals(CategoryTaxonomy.utilities),
      );

      // Runtime dependency also used in test/ must not become Testing
      const PackageContext runtimeInTest = PackageContext(
        packageName: 'acme_ffi_bridge',
        isDevDependency: false,
        usedInLib: true,
        usedInTestOnly: false,
        pubCacheDescription: 'Native C interop utilities.',
      );
      expect(
        classifier.classify(runtimeInTest).primaryCategory,
        isNot(equals(CategoryTaxonomy.testing)),
      );

      // Internal networking package with 'net' token
      const PackageContext internalNet = PackageContext(
        packageName: 'codewalk_net',
        usedInLib: true,
      );
      expect(
        classifier.classify(internalNet).primaryCategory,
        equals(CategoryTaxonomy.networking),
      );

      expect(
        classifier
            .classify(const PackageContext(packageName: 'flare_flutter'))
            .primaryCategory,
        equals(CategoryTaxonomy.animation),
      );
      expect(
        classifier
            .classify(const PackageContext(packageName: 'liquid_swipe'))
            .primaryCategory,
        equals(CategoryTaxonomy.uiComponents),
      );
      expect(
        classifier
            .classify(const PackageContext(packageName: 'wakelock_plus'))
            .primaryCategory,
        equals(CategoryTaxonomy.utilities),
      );
      expect(
        classifier
            .classify(const PackageContext(
                packageName: 'icons_launcher', isDevDependency: true))
            .primaryCategory,
        equals(CategoryTaxonomy.developmentTools),
      );
      expect(
        classifier
            .classify(const PackageContext(
                packageName: 'flutter_ume_kit_dio', isDevDependency: true))
            .primaryCategory,
        equals(CategoryTaxonomy.developmentTools),
      );
      expect(
        classifier
            .classify(const PackageContext(packageName: 'badges'))
            .primaryCategory,
        equals(CategoryTaxonomy.uiComponents),
      );
      expect(
        classifier
            .classify(
                const PackageContext(packageName: 'smooth_page_indicator'))
            .primaryCategory,
        equals(CategoryTaxonomy.uiComponents),
      );
    });
  });
}
