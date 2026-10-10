import 'package:smartpub/core/models/smartpub_config.dart';
import 'package:test/test.dart';

void main() {
  group('SmartpubConfig', () {
    test('uses expected default configuration values', () {
      const config = SmartpubConfig();

      expect(config.ignore, isEmpty);
      expect(config.exclude, isEmpty);
      expect(config.allowPins, isFalse);
      expect(config.failOnViolations, isTrue);
      expect(config.checks.unused, isTrue);
      expect(config.checks.missing, isTrue);
      expect(config.checks.promotions, isTrue);
    });

    test('parses json configuration properly', () {
      final json = <String, dynamic>{
        'ignore': <String>['flutter_lints', 'test'],
        'exclude': <String>['lib/generated/**'],
        'allow_pins': true,
        'fail_on_violations': false,
        'checks': <String, dynamic>{
          'unused': true,
          'missing': false,
          'promotions': true,
        },
      };

      final config = SmartpubConfig.fromJson(json);

      expect(config.ignore, equals(<String>['flutter_lints', 'test']));
      expect(config.exclude, equals(<String>['lib/generated/**']));
      expect(config.allowPins, isTrue);
      expect(config.failOnViolations, isFalse);
      expect(config.checks.unused, isTrue);
      expect(config.checks.missing, isFalse);
      expect(config.checks.promotions, isTrue);
    });

    test('handles missing or partial json gracefully', () {
      final config = SmartpubConfig.fromJson(const <String, dynamic>{});

      expect(config.ignore, isEmpty);
      expect(config.exclude, isEmpty);
      expect(config.allowPins, isFalse);
      expect(config.failOnViolations, isTrue);
      expect(config.checks.unused, isTrue);
      expect(config.checks.missing, isTrue);
      expect(config.checks.promotions, isTrue);
    });
  });
}
