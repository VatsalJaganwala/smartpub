import 'package:smartpub/categorization/models/package_category.dart';
import 'package:test/test.dart';

void main() {
  group('PackageCategory', () {
    test('parses valid JSON successfully', () {
      final json = <String, dynamic>{
        'name': 'provider',
        'categories': <dynamic>['State Management', 'Dependency Injection'],
        'primaryCategory': 'State Management',
        'source': 'fluttergems',
        'confidence': 0.95,
        'fetchedAt': '2026-10-10T12:00:00.000Z',
      };

      final category = PackageCategory.fromJson(json);

      expect(category.name, equals('provider'));
      expect(category.categories, contains('State Management'));
      expect(category.primaryCategory, equals('State Management'));
      expect(category.source, equals('fluttergems'));
      expect(category.confidence, equals(0.95));
      expect(category.fetchedAt.year, equals(2026));
    });

    test('handles empty or malformed JSON with safe fallback values', () {
      final category = PackageCategory.fromJson(const <String, dynamic>{});

      expect(category.name, equals('unknown'));
      expect(category.primaryCategory, equals('Other'));
      expect(category.categories, equals(<String>['Other']));
      expect(category.confidence, equals(0.0));
      expect(category.source, equals('error'));
    });
  });
}
