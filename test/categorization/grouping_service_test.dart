import 'package:path/path.dart' as p;
import 'package:smartpub/categorization/grouping_service.dart';
import 'package:smartpub/categorization/models/grouping_kpi.dart';
import 'package:smartpub/categorization/models/taxonomy.dart';
import 'package:smartpub/categorization/services/local_categorizer.dart';
import 'package:smartpub/categorization/services/local_ml_classifier.dart';
import 'package:smartpub/core/models/dependency_info.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

DependencyInfo _dep(
  String name, {
  String version = '^1.0.0',
  DependencySection section = DependencySection.dependencies,
}) {
  return DependencyInfo(
    name: name,
    version: version,
    section: section,
    status: DependencyStatus.used,
    usedInLib: section == DependencySection.dependencies,
    usedInTest: section == DependencySection.devDependencies,
    usedInBin: false,
    usedInTool: false,
  );
}

void main() {
  group('GroupingService & AdaptiveGroupClusterer', () {
    final fixture = TestFixture();

    setUp(() async {
      await fixture.init();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    Future<GroupingService> createService(
      String projectPath, {
      Map<String, String>? overrides,
    }) async {
      final LocalMlClassifier classifier = LocalMlClassifier(
        priorsFilePath: p.join(projectPath, '.smartpub_test_priors.json'),
      );
      final LocalCategorizer categorizer = LocalCategorizer(
        projectPath: projectPath,
        classifier: classifier,
      );
      await categorizer.initialize();
      return GroupingService(
        categorizer: categorizer,
        groupOverrides: overrides,
        projectPath: projectPath,
      );
    }

    test('uses compact macro-groups for small projects (< 8 imported deps)',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'flutter': '{sdk: flutter}',
          'provider': '^6.1.0',
          'dio': '^5.4.0',
          'sqflite': '^2.3.0',
          'flutter_svg': '^2.0.9',
        },
      );
      fixture.createFile('lib/main.dart', '''
import 'package:provider/provider.dart';
import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:flutter_svg/flutter_svg.dart';
void main() {}
''');

      final GroupingService service = await createService(fixture.tempDir.path);
      final GroupedDependencies grouped = await service.groupDependencies(
        <DependencyInfo>[
          _dep('flutter', version: '{sdk: flutter}'),
          _dep('provider', version: '^6.1.0'),
          _dep('dio', version: '^5.4.0'),
          _dep('sqflite', version: '^2.3.0'),
          _dep('flutter_svg', version: '^2.0.9'),
        ],
      );

      expect(grouped.kpi?.granularityTier, equals(GranularityTier.compact));
      // dio + sqflite collapse together into 'Networking & Data' instead of 2 single-package groups
      expect(grouped.grouped.containsKey(CategoryTaxonomy.macroNetworkingData),
          isTrue);
      expect(
        grouped.grouped[CategoryTaxonomy.macroNetworkingData]!
            .map((DependencyInfo d) => d.name),
        containsAll(<String>['dio', 'sqflite']),
      );
      expect(grouped.categoryOrder.first, equals(CategoryTaxonomy.sdk));
    });

    test(
        'uses detailed fine-grained groups for larger projects (18+ imported deps)',
        () async {
      final Map<String, String> depsMap = <String, String>{
        'provider': '^6.1.0',
        'flutter_bloc': '^8.1.0',
        'go_router': '^13.0.0',
        'dio': '^5.4.0',
        'http': '^1.2.0',
        'sqflite': '^2.3.0',
        'drift': '^2.16.0',
        'shared_preferences': '^2.2.0',
        'hive': '^2.2.3',
        'flutter_svg': '^2.0.9',
        'cached_network_image': '^3.3.1',
        'lottie': '^3.1.0',
        'fl_chart': '^0.66.0',
        'image_picker': '^1.0.7',
        'firebase_core': '^2.27.0',
        'firebase_auth': '^4.17.0',
        'intl': '^0.19.0',
        'uuid': '^4.3.3',
      };
      fixture.createPubspec(dependencies: depsMap);

      final StringBuffer importsBuf = StringBuffer();
      for (final String pkg in depsMap.keys) {
        importsBuf.writeln("import 'package:$pkg/$pkg.dart';");
      }
      fixture.createFile('lib/main.dart', '$importsBuf\nvoid main() {}\n');

      final List<DependencyInfo> deps = depsMap.entries
          .map(
            (MapEntry<String, String> e) => _dep(e.key, version: e.value),
          )
          .toList();

      final GroupingService service = await createService(fixture.tempDir.path);
      final GroupedDependencies grouped = await service.groupDependencies(deps);

      expect(grouped.kpi?.granularityTier, equals(GranularityTier.detailed));
      expect(grouped.grouped.containsKey(CategoryTaxonomy.stateManagement),
          isTrue);
      expect(grouped.grouped.containsKey(CategoryTaxonomy.networking), isTrue);
      expect(grouped.grouped.containsKey(CategoryTaxonomy.database), isTrue);
    });

    test('preserves explicit group-overrides.yaml entries verbatim', () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'dio': '^5.4.0',
          'http': '^1.2.0',
        },
      );
      fixture.createFile('lib/main.dart',
          "import 'package:dio/dio.dart';\nimport 'package:http/http.dart';\n");

      final GroupingService service = await createService(
        fixture.tempDir.path,
        overrides: <String, String>{'dio': 'Custom Team HTTP'},
      );
      final GroupedDependencies grouped = await service.groupDependencies(
        <DependencyInfo>[
          _dep('dio', version: '^5.4.0'),
          _dep('http', version: '^1.2.0'),
        ],
      );

      expect(grouped.grouped.containsKey('Custom Team HTTP'), isTrue);
      expect(grouped.grouped['Custom Team HTTP']!.first.name, equals('dio'));
    });

    test('generates grouped pubspec.yaml cleanly with minimal preview',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'dio': '^5.4.0',
          'http': '^1.2.0',
        },
        devDependencies: <String, String>{
          'test': '^1.24.0',
        },
      );
      fixture.createFile('lib/main.dart',
          "import 'package:dio/dio.dart';\nimport 'package:http/http.dart';\n");
      fixture.createFile(
          'test/app_test.dart', "import 'package:test/test.dart';\n");

      final GroupingService service = await createService(fixture.tempDir.path);
      final GroupedDependencies groupedDeps = await service.groupDependencies(
        <DependencyInfo>[
          _dep('dio', version: '^5.4.0'),
          _dep('http', version: '^1.2.0'),
        ],
      );
      final GroupedDependencies groupedDevDeps =
          await service.groupDependencies(
        <DependencyInfo>[
          _dep(
            'test',
            version: '^1.24.0',
            section: DependencySection.devDependencies,
          ),
        ],
      );

      final String content = await service.generateGroupedPubspec(
        groupedDeps,
        groupedDevDeps,
        projectPath: fixture.tempDir.path,
      );
      expect(content, contains('# Networking & Data'));
      expect(content, contains('dio: ^5.4.0'));
      expect(content, contains('http: ^1.2.0'));
      expect(content, contains('test: ^1.24.0'));
    });
  });
}
