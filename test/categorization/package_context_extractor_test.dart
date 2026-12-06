import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smartpub/categorization/models/package_context.dart';
import 'package:smartpub/categorization/services/package_context_extractor.dart';
import 'package:smartpub/core/models/dependency_info.dart';
import 'package:test/test.dart';

import '../helpers/test_fixture.dart';

DependencyInfo _dep(
  String name, {
  DependencySection section = DependencySection.dependencies,
}) {
  return DependencyInfo(
    name: name,
    version: '^1.0.0',
    section: section,
    status: DependencyStatus.used,
    usedInLib: section == DependencySection.dependencies,
    usedInTest: section == DependencySection.devDependencies,
    usedInBin: false,
    usedInTool: false,
  );
}

void main() {
  group('PackageContextExtractor', () {
    final fixture = TestFixture();

    setUp(() async {
      await fixture.init();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test(
        'extracts import counts, directory tokens, co-imports, and local pub-cache metadata',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'custom_net': '^1.0.0',
          'json_annotation': '^4.9.0',
        },
        devDependencies: <String, String>{
          'custom_test': '^1.0.0',
        },
      );

      // Create mock unpacked packages in a local directory referenced by package_config.json
      final String netPkgDir =
          p.join(fixture.tempDir.path, '.mock_cache', 'custom_net');
      Directory(netPkgDir).createSync(recursive: true);
      File(p.join(netPkgDir, 'pubspec.yaml')).writeAsStringSync('''
name: custom_net
version: 1.0.0
description: Lightweight HTTP client with REST interceptors and retry support.
topics:
  - http
  - networking
dependencies:
  http_parser: ^4.0.0
''');
      File(p.join(netPkgDir, 'README.md')).writeAsStringSync('''
# custom_net
Fast REST networking client for Dart and Flutter apps.
''');

      fixture.createFile(
        '.dart_tool/package_config.json',
        jsonEncode(<String, dynamic>{
          'configVersion': 2,
          'packages': <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'custom_net',
              'rootUri': Uri.directory(netPkgDir).toString(),
              'packageUri': 'lib/',
            },
          ],
        }),
      );

      fixture.createFile('lib/network/api_client.dart', '''
import 'package:custom_net/custom_net.dart';
import 'package:json_annotation/json_annotation.dart';
class ApiClient {}
''');
      fixture.createFile('lib/network/auth_api.dart', '''
import 'package:custom_net/custom_net.dart';
class AuthApi {}
''');
      fixture.createFile('test/api_test.dart', '''
import 'package:custom_test/custom_test.dart';
void main() {}
''');

      final extractor = PackageContextExtractor(
        projectPath: fixture.tempDir.path,
        pubCacheRoot: p.join(fixture.tempDir.path, 'empty_pub_cache'),
      );
      final WorkspacePackageContexts snapshot = await extractor.extract(
        <DependencyInfo>[
          _dep('custom_net'),
          _dep('json_annotation'),
          _dep('custom_test', section: DependencySection.devDependencies),
        ],
      );

      expect(snapshot.totalImportedCount, equals(3));

      final PackageContext netCtx = snapshot.contexts['custom_net']!;
      expect(netCtx.importCount, equals(2));
      expect(netCtx.importingFileCount, equals(2));
      expect(netCtx.totalProjectImportedDeps, equals(3));
      expect(netCtx.directoryTokens, contains('network'));
      expect(netCtx.coImportedPackages, contains('json_annotation'));
      expect(
          netCtx.pubCacheTopics, containsAll(<String>['http', 'networking']));
      expect(netCtx.pubCacheDescription, contains('HTTP client'));
      expect(netCtx.pubCacheReadmeLead, contains('REST networking'));
      expect(netCtx.pubCacheDependencies, contains('http_parser'));
      expect(netCtx.usedInLib, isTrue);

      final PackageContext testCtx = snapshot.contexts['custom_test']!;
      expect(testCtx.isDevDependency, isTrue);
      expect(testCtx.usedInTestOnly, isTrue);
    });

    test('falls back gracefully when .dart_tool/package_config.json is missing',
        () async {
      fixture.createPubspec(dependencies: <String, String>{'http': '^1.2.0'});
      fixture.createFile('lib/main.dart', "import 'package:http/http.dart';\n");

      final extractor = PackageContextExtractor(
        projectPath: fixture.tempDir.path,
        pubCacheRoot: p.join(fixture.tempDir.path, 'empty_pub_cache'),
      );
      final WorkspacePackageContexts snapshot = await extractor.extract(
        <DependencyInfo>[
          _dep('http'),
        ],
      );

      expect(snapshot.totalImportedCount, equals(1));
      expect(snapshot.contexts['http']?.importCount, equals(1));
      expect(snapshot.contexts['http']?.pubCacheTopics, isEmpty);
    });

    test('skips hub file co-imports and falls back to local pub cache dir',
        () async {
      fixture.createPubspec(
        dependencies: <String, String>{
          'firebase_core': '^2.0.0',
          'custom_notify': '^1.0.0',
        },
      );

      // Hub file main.dart imports both, should not bleed co-imports
      fixture.createFile('lib/main.dart', '''
import 'package:firebase_core/firebase_core.dart';
import 'package:custom_notify/custom_notify.dart';
void main() {}
''');

      // Simulate local PUB_CACHE directory without .dart_tool/package_config.json
      final String mockPubCache =
          p.join(fixture.tempDir.path, '.pub_cache_root');
      final String hostedPkg =
          p.join(mockPubCache, 'hosted', 'pub.dev', 'custom_notify-1.2.0');
      Directory(hostedPkg).createSync(recursive: true);
      File(p.join(hostedPkg, 'pubspec.yaml')).writeAsStringSync('''
name: custom_notify
version: 1.2.0
description: Local notification helper.
''');

      final extractor = PackageContextExtractor(
        projectPath: fixture.tempDir.path,
        pubCacheRoot: mockPubCache,
      );
      final WorkspacePackageContexts snapshot = await extractor.extract(
        <DependencyInfo>[
          _dep('firebase_core'),
          _dep('custom_notify'),
        ],
      );

      final PackageContext notifyCtx = snapshot.contexts['custom_notify']!;
      expect(notifyCtx.coImportedPackages, isEmpty);
      expect(
          notifyCtx.pubCacheDescription, equals('Local notification helper.'));
    });
  });
}
