/// Information models for dead code and unused declarations detection.
library;

/// The category of dead code or unused declaration detected.
enum DeadCodeCategory {
  /// An unused private element (function, class, enum, method, getter/setter).
  unusedElement,

  /// An unused private field on a class or extension.
  unusedField,

  /// An unused local variable inside a function or method.
  unusedLocalVariable,

  /// Unreachable or dead code block.
  unreachableCode,

  /// An unused catch clause or catch stack variable.
  unusedCatch,

  /// Other dead code diagnostics.
  other;

  /// Returns a user-friendly label for CLI display.
  String get displayName {
    switch (this) {
      case DeadCodeCategory.unusedElement:
        return 'Unused Element';
      case DeadCodeCategory.unusedField:
        return 'Unused Field';
      case DeadCodeCategory.unusedLocalVariable:
        return 'Unused Variable';
      case DeadCodeCategory.unreachableCode:
        return 'Dead / Unreachable Code';
      case DeadCodeCategory.unusedCatch:
        return 'Unused Catch';
      case DeadCodeCategory.other:
        return 'Dead Code';
    }
  }

  /// Categorizes an analyzer diagnostic code string.
  static DeadCodeCategory fromCode(String code) {
    switch (code.toLowerCase()) {
      case 'unused_element':
        return DeadCodeCategory.unusedElement;
      case 'unused_field':
        return DeadCodeCategory.unusedField;
      case 'unused_local_variable':
        return DeadCodeCategory.unusedLocalVariable;
      case 'dead_code':
      case 'dead_null_aware_expression':
        return DeadCodeCategory.unreachableCode;
      case 'unused_catch_clause':
      case 'unused_catch_stack':
        return DeadCodeCategory.unusedCatch;
      default:
        return DeadCodeCategory.other;
    }
  }
}

/// A single dead code or unused declaration diagnostic item.
class DeadCodeItem {
  /// Relative file path where the item is located.
  final String filePath;

  /// Line number in the file (1-indexed).
  final int line;

  /// Column number on the line (1-indexed).
  final int column;

  /// The analyzer diagnostic code (e.g. `unused_element`, `unused_field`).
  final String code;

  /// The human-readable problem message from the analyzer.
  final String message;

  /// The suggested correction, if available.
  final String? correction;

  /// The identified category.
  final DeadCodeCategory category;

  /// The extracted identifier name of the unused element, if parsable.
  final String? identifierName;

  const DeadCodeItem({
    required this.filePath,
    required this.line,
    required this.column,
    required this.code,
    required this.message,
    this.correction,
    required this.category,
    this.identifierName,
  });

  /// Serializes to a JSON-compatible map.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'file': filePath,
        'line': line,
        'column': column,
        'code': code,
        'category': category.name,
        'message': message,
        if (correction != null) 'correction': correction,
        if (identifierName != null) 'identifier': identifierName,
      };

  @override
  String toString() => '$filePath:$line:$column [$code] $message';
}

/// The aggregated result of dead code and unused declaration analysis.
class DeadCodeResult {
  /// All identified dead code items.
  final List<DeadCodeItem> items;

  /// The project root path that was analyzed.
  final String projectPath;

  const DeadCodeResult({
    required this.items,
    required this.projectPath,
  });

  /// Whether any dead code items were found.
  bool get hasDeadCode => items.isNotEmpty;

  /// Total count of dead code items found.
  int get totalCount => items.length;

  /// Items grouped by relative file path.
  Map<String, List<DeadCodeItem>> get groupedByFile {
    final Map<String, List<DeadCodeItem>> map = <String, List<DeadCodeItem>>{};
    for (final DeadCodeItem item in items) {
      map.putIfAbsent(item.filePath, () => <DeadCodeItem>[]).add(item);
    }
    return map;
  }

  /// Number of distinct files with dead code.
  int get affectedFilesCount => groupedByFile.keys.length;

  /// Counts of dead code items broken down by category.
  Map<DeadCodeCategory, int> get countsByCategory {
    final Map<DeadCodeCategory, int> map = <DeadCodeCategory, int>{};
    for (final DeadCodeItem item in items) {
      map[item.category] = (map[item.category] ?? 0) + 1;
    }
    return map;
  }

  /// Serializes the entire result to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'project': projectPath,
        'totalIssues': totalCount,
        'affectedFiles': affectedFilesCount,
        'issues': items.map((DeadCodeItem i) => i.toJson()).toList(),
      };
}
