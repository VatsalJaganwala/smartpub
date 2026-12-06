/// Interactive Grouping Service
///
/// Handles interactive category overrides and user input for package grouping.
library;

import 'dart:io';

import '../categorization/gems_integration.dart';
import '../categorization/grouping_service.dart';
import '../categorization/models/taxonomy.dart';
import '../categorization/services/local_categorizer.dart';
import '../core/models/dependency_info.dart';
import '../core/strings.dart';

/// Service for interactive package categorization
class InteractiveGroupingService {
  /// Creates an [InteractiveGroupingService].
  InteractiveGroupingService({
    LocalCategorizer? categorizer,
    @Deprecated('Pass categorizer: LocalCategorizer(...) instead')
    GemsIntegration? gemsIntegration,
    this.projectPath = '.',
  }) : categorizer = categorizer ??
            gemsIntegration?.localCategorizer ??
            LocalCategorizer(projectPath: projectPath);

  /// Offline client-side categorizer
  final LocalCategorizer categorizer;

  /// Target project root directory
  final String projectPath;

  /// Prompt user for category overrides and persist local learning priors.
  Future<Map<String, String>> promptForOverrides(
    List<DependencyInfo> dependencies,
  ) async {
    final Map<String, String> overrides = <String, String>{};

    print('\n${Strings.interactiveCategoryOverride}');
    print(Strings.overridePrompt);
    print('');

    int current = 0;
    for (final DependencyInfo dep in dependencies) {
      current++;

      final List<String> categories =
          await categorizer.getPackageCategories(dep.name);

      final String suggestedCategory =
          categories.isNotEmpty ? categories.first : 'Utilities';

      print(
        '[$current/${dependencies.length}] ${dep.name} '
        '(suggested: $suggestedCategory)[Enter y to keep suggested]:',
      );
      final String input = (stdin.readLineSync() ?? '').trim();

      if (input.isEmpty || input.toLowerCase() == 'y') {
        continue;
      }

      if (input != suggestedCategory) {
        overrides[dep.name] = input;
        await categorizer.recordUserOverride(dep.name, input);
        print('  → Override: ${dep.name} → $input');
      }
    }
    if (overrides.isNotEmpty) {
      print('\n📝 Saving overrides to group-overrides.yaml...');
      await saveGroupOverrides(overrides, projectPath: projectPath);
    }

    return overrides;
  }

  /// Show available categories for reference
  void showAvailableCategories() {
    print('\n📋 Available Categories:');
    for (final String category in CategoryTaxonomy.interactiveCategories) {
      print('  • $category');
    }
    print('');
  }

  /// Prompt yes/no question
  static bool promptYesNo(String question, {bool defaultValue = false}) {
    final String defaultText = defaultValue ? 'Y/n' : 'y/N';
    stdout.write('$question [$defaultText]: ');

    final String? input = stdin.readLineSync()?.trim().toLowerCase();

    if (input == null || input.isEmpty) {
      return defaultValue;
    }

    return input == 'y' || input == 'yes';
  }
}
