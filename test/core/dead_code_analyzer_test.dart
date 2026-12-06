import 'dart:io';

import 'package:smartpub/core/dead_code_analyzer.dart';
import 'package:smartpub/core/models/dead_code_info.dart';
import 'package:smartpub/core/models/smartpub_config.dart';
import 'package:test/test.dart';

void main() {
  group('DeadCodeCategory', () {
    test('correctly maps analyzer codes to display names', () {
      expect(DeadCodeCategory.fromCode('unused_element'),
          equals(DeadCodeCategory.unusedElement));
      expect(DeadCodeCategory.fromCode('unused_field'),
          equals(DeadCodeCategory.unusedField));
      expect(DeadCodeCategory.fromCode('unused_local_variable'),
          equals(DeadCodeCategory.unusedLocalVariable));
      expect(DeadCodeCategory.fromCode('dead_code'),
          equals(DeadCodeCategory.unreachableCode));
      expect(DeadCodeCategory.fromCode('dead_null_aware_expression'),
          equals(DeadCodeCategory.unreachableCode));
      expect(DeadCodeCategory.fromCode('unused_catch_clause'),
          equals(DeadCodeCategory.unusedCatch));
      expect(DeadCodeCategory.fromCode('unknown_code'),
          equals(DeadCodeCategory.other));

      expect(
          DeadCodeCategory.unusedElement.displayName, equals('Unused Element'));
      expect(DeadCodeCategory.unusedField.displayName, equals('Unused Field'));
      expect(DeadCodeCategory.unusedLocalVariable.displayName,
          equals('Unused Variable'));
      expect(DeadCodeCategory.unreachableCode.displayName,
          equals('Dead / Unreachable Code'));
    });
  });

  group('DeadCodeAnalyzer', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('deadcode_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('returns clean result when diagnostics list is empty', () {
      final DeadCodeAnalyzer analyzer =
          DeadCodeAnalyzer(projectPath: tempDir.path);
      const String jsonOutput = '{"version":1,"diagnostics":[]}';
      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);

      expect(result.hasDeadCode, isFalse);
      expect(result.totalCount, equals(0));
      expect(result.affectedFilesCount, equals(0));
      expect(result.items, isEmpty);
    });

    test('correctly parses and normalizes dead code diagnostics', () {
      final DeadCodeAnalyzer analyzer =
          DeadCodeAnalyzer(projectPath: tempDir.path);
      final String jsonOutput = '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_local_variable",
      "severity": "WARNING",
      "type": "STATIC_WARNING",
      "location": {
        "file": "${tempDir.path}/lib/service.dart",
        "range": {
          "start": {"offset": 20, "line": 5, "column": 9},
          "end": {"offset": 30, "line": 5, "column": 19}
        }
      },
      "problemMessage": "The value of the local variable '_cache' isn't used.",
      "correctionMessage": "Try removing the variable or using it."
    },
    {
      "code": "unused_element",
      "severity": "WARNING",
      "type": "STATIC_WARNING",
      "location": {
        "file": "${tempDir.path}/lib/service.dart",
        "range": {
          "start": {"offset": 50, "line": 12, "column": 6},
          "end": {"offset": 60, "line": 12, "column": 16}
        }
      },
      "problemMessage": "The declaration '_helper' isn't referenced.",
      "correctionMessage": "Try removing the declaration of '_helper'."
    },
    {
      "code": "dead_code",
      "severity": "WARNING",
      "type": "STATIC_WARNING",
      "location": {
        "file": "${tempDir.path}/lib/utils.dart",
        "range": {
          "start": {"offset": 80, "line": 25, "column": 5},
          "end": {"offset": 90, "line": 25, "column": 15}
        }
      },
      "problemMessage": "Dead code.",
      "correctionMessage": "Try removing the code, or fixing the code before it so that it can be reached."
    }
  ]
}
''';

      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);

      expect(result.hasDeadCode, isTrue);
      expect(result.totalCount, equals(3));
      expect(result.affectedFilesCount, equals(2));

      final Map<String, List<DeadCodeItem>> grouped = result.groupedByFile;
      expect(grouped.containsKey('lib/service.dart'), isTrue);
      expect(grouped.containsKey('lib/utils.dart'), isTrue);

      final List<DeadCodeItem> serviceItems = grouped['lib/service.dart']!;
      expect(serviceItems.length, equals(2));
      expect(serviceItems[0].line, equals(5));
      expect(serviceItems[0].category,
          equals(DeadCodeCategory.unusedLocalVariable));
      expect(serviceItems[0].identifierName, equals('_cache'));
      expect(serviceItems[1].line, equals(12));
      expect(serviceItems[1].category, equals(DeadCodeCategory.unusedElement));
      expect(serviceItems[1].identifierName, equals('_helper'));

      final Map<DeadCodeCategory, int> counts = result.countsByCategory;
      expect(counts[DeadCodeCategory.unusedLocalVariable], equals(1));
      expect(counts[DeadCodeCategory.unusedElement], equals(1));
      expect(counts[DeadCodeCategory.unreachableCode], equals(1));
    });

    test('ignores generated files when includeGenerated is false', () {
      final DeadCodeAnalyzer analyzer = DeadCodeAnalyzer(
        projectPath: tempDir.path,
        includeGenerated: false,
      );
      final String jsonOutput = '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/models/user.g.dart",
        "range": {"start": {"line": 10, "column": 5}}
      },
      "problemMessage": "The declaration '__\$UserImpl' isn't referenced."
    },
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/models/user.dart",
        "range": {"start": {"line": 15, "column": 5}}
      },
      "problemMessage": "The declaration '_internalHelper' isn't referenced."
    }
  ]
}
''';

      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);
      expect(result.totalCount, equals(1));
      expect(result.items.first.filePath, equals('lib/models/user.dart'));
    });

    test('includes generated files when includeGenerated is true', () {
      final DeadCodeAnalyzer analyzer = DeadCodeAnalyzer(
        projectPath: tempDir.path,
        includeGenerated: true,
      );
      final String jsonOutput = '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/models/user.g.dart",
        "range": {"start": {"line": 10, "column": 5}}
      },
      "problemMessage": "The declaration '_unused' isn't referenced."
    }
  ]
}
''';

      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);
      expect(result.totalCount, equals(1));
      expect(result.items.first.filePath, equals('lib/models/user.g.dart'));
    });

    test('respects config exclude patterns', () {
      final SmartpubConfig config = SmartpubConfig(
        exclude: <String>['lib/generated/**', 'lib/fixtures'],
      );
      final DeadCodeAnalyzer analyzer = DeadCodeAnalyzer(
        projectPath: tempDir.path,
        config: config,
      );
      final String jsonOutput = '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/fixtures/sample.dart",
        "range": {"start": {"line": 10, "column": 5}}
      },
      "problemMessage": "The declaration '_unused' isn't referenced."
    },
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/real.dart",
        "range": {"start": {"line": 20, "column": 5}}
      },
      "problemMessage": "The declaration '_dead' isn't referenced."
    }
  ]
}
''';

      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);
      expect(result.totalCount, equals(1));
      expect(result.items.first.filePath, equals('lib/real.dart'));
    });

    test('serializes DeadCodeResult and DeadCodeItem to JSON', () {
      final DeadCodeAnalyzer analyzer =
          DeadCodeAnalyzer(projectPath: tempDir.path);
      final String jsonOutput = '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_field",
      "location": {
        "file": "${tempDir.path}/lib/state.dart",
        "range": {"start": {"line": 4, "column": 7}}
      },
      "problemMessage": "The field '_state' isn't used.",
      "correctionMessage": "Try using the field."
    }
  ]
}
''';

      final DeadCodeResult result = analyzer.parseJsonOutput(jsonOutput);
      final Map<String, dynamic> json = result.toJson();

      expect(json['totalIssues'], equals(1));
      expect(json['affectedFiles'], equals(1));
      final List<dynamic> issues = json['issues'] as List<dynamic>;
      expect(issues.length, equals(1));
      final Map<String, dynamic> issue = issues.first as Map<String, dynamic>;
      expect(issue['file'], equals('lib/state.dart'));
      expect(issue['line'], equals(4));
      expect(issue['column'], equals(7));
      expect(issue['code'], equals('unused_field'));
      expect(issue['category'], equals('unusedField'));
      expect(issue['identifier'], equals('_state'));
      expect(issue['correction'], equals('Try using the field.'));
    });

    test('mock process runner simulates process execution', () async {
      final DeadCodeAnalyzer analyzer = DeadCodeAnalyzer(
        projectPath: tempDir.path,
        processRunner: (String executable, List<String> args,
            {String? workingDirectory}) async {
          return ProcessResult(
            123,
            0,
            '''
{
  "version": 1,
  "diagnostics": [
    {
      "code": "unused_element",
      "location": {
        "file": "${tempDir.path}/lib/app.dart",
        "range": {"start": {"line": 2, "column": 6}}
      },
      "problemMessage": "The declaration '_secret' isn't referenced."
    }
  ]
}
''',
            '',
          );
        },
      );

      final DeadCodeResult result = await analyzer.analyze();
      expect(result.hasDeadCode, isTrue);
      expect(result.totalCount, equals(1));
      expect(result.items.first.identifierName, equals('_secret'));
    });
  });
}
