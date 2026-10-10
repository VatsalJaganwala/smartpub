/// Menu Selector
///
/// Provides an interactive, arrow-key navigable terminal menu.
library;

import 'dart:io';

/// Represents a selectable item in the interactive menu
class MenuItem {
  /// Creates a selectable menu item
  const MenuItem({
    required this.id,
    required this.label,
    this.description = '',
    this.icon = '',
  });

  /// Unique identifier for the item
  final String id;

  /// Display label for the item
  final String label;

  /// Optional subtitle or explanatory description
  final String description;

  /// Optional emoji or icon prefix
  final String icon;
}

/// Interactive terminal menu component with arrow key navigation
class MenuSelector {
  static const String _ansiReset = '\x1B[0m';
  static const String _ansiBold = '\x1B[1m';
  static const String _ansiDim = '\x1B[2m';
  static const String _ansiCyan = '\x1B[36m';
  static const String _ansiGreen = '\x1B[32m';
  static const String _ansiHideCursor = '\x1B[?25l';
  static const String _ansiShowCursor = '\x1B[?25h';
  static const String _ansiClearLine = '\x1B[2K';
  static const String _ansiCursorUp = '\x1B[1A';

  /// Prompts the user with an arrow-key navigable menu.
  ///
  /// Returns the selected [MenuItem], or `null` if cancelled (Esc / q / Ctrl+C).
  static Future<MenuItem?> prompt({
    required String promptMessage,
    required List<MenuItem> items,
    int initialIndex = 0,
    bool noColor = false,
  }) async {
    if (items.isEmpty) {
      return null;
    }

    // Fallback if not interactive terminal
    if (!stdin.hasTerminal) {
      return items.first;
    }

    final bool originalEchoMode = stdin.echoMode;
    final bool originalLineMode = stdin.lineMode;

    try {
      stdin.echoMode = false;
      stdin.lineMode = false;

      stdout.write(_ansiHideCursor);

      stdout.writeln(
        noColor
            ? promptMessage
            : '$_ansiBold$_ansiCyan?$ansiReset $_ansiBold$promptMessage$_ansiReset',
      );

      int selectedIndex = initialIndex.clamp(0, items.length - 1);
      _renderItems(items, selectedIndex, isFirstRender: true, noColor: noColor);

      // Print navigation tip
      final String tip = noColor
          ? '  (Use ↑/↓ or j/k to navigate, Enter to select, q to exit)'
          : '  $_ansiDim(Use ↑/↓ or j/k to navigate, Enter to select, q to exit)$_ansiReset';
      stdout.writeln(tip);

      await for (final List<int> bytes in stdin) {
        if (bytes.isEmpty) {
          continue;
        }

        // Check for Ctrl+C (ETX = 3)
        if (bytes.contains(3)) {
          _cleanUp(items.length, originalEchoMode, originalLineMode);
          exit(0);
        }

        // Check for Enter key (\r = 13, \n = 10)
        if (bytes.contains(13) || bytes.contains(10)) {
          _cleanUp(items.length, originalEchoMode, originalLineMode);
          return items[selectedIndex];
        }

        // Check for 'q' or 'Q' (113 or 81) to cancel
        if (bytes.length == 1 && (bytes[0] == 113 || bytes[0] == 81)) {
          _cleanUp(items.length, originalEchoMode, originalLineMode);
          return null;
        }

        // Check for numeric shortcut (1 .. items.length)
        if (bytes.length == 1 && bytes[0] >= 49 && bytes[0] <= 57) {
          final int numIndex = bytes[0] - 49;
          if (numIndex < items.length) {
            _cleanUp(items.length, originalEchoMode, originalLineMode);
            return items[numIndex];
          }
        }

        // Check for 0 (shortcut to exit if last item is exit or cancel)
        if (bytes.length == 1 && bytes[0] == 48) {
          _cleanUp(items.length, originalEchoMode, originalLineMode);
          return null;
        }

        // Parse Arrow Keys and Vim keys (j/k)
        bool stateChanged = false;

        // Arrow Up (\x1B[A -> [27, 91, 65]) or 'k' (107)
        if ((bytes.length >= 3 &&
                bytes[0] == 27 &&
                bytes[1] == 91 &&
                bytes[2] == 65) ||
            (bytes.length == 1 && bytes[0] == 107)) {
          selectedIndex = (selectedIndex - 1 + items.length) % items.length;
          stateChanged = true;
        }
        // Arrow Down (\x1B[B -> [27, 91, 66]) or 'j' (106)
        else if ((bytes.length >= 3 &&
                bytes[0] == 27 &&
                bytes[1] == 91 &&
                bytes[2] == 66) ||
            (bytes.length == 1 && bytes[0] == 106)) {
          selectedIndex = (selectedIndex + 1) % items.length;
          stateChanged = true;
        }
        // Escape key alone (27)
        else if (bytes.length == 1 && bytes[0] == 27) {
          _cleanUp(items.length, originalEchoMode, originalLineMode);
          return null;
        }

        if (stateChanged) {
          _renderItems(items, selectedIndex,
              isFirstRender: false, noColor: noColor);
        }
      }
    } finally {
      _restoreTerminal(originalEchoMode, originalLineMode);
    }

    return null;
  }

  static void _renderItems(
    List<MenuItem> items,
    int selectedIndex, {
    required bool isFirstRender,
    required bool noColor,
  }) {
    if (!isFirstRender) {
      // Move cursor up past the navigation tip line + number of items
      final int linesToMoveUp = items.length + 1;
      for (int i = 0; i < linesToMoveUp; i++) {
        stdout.write('$_ansiCursorUp$_ansiClearLine');
      }
    }

    for (int i = 0; i < items.length; i++) {
      final MenuItem item = items[i];
      final bool isSelected = i == selectedIndex;

      final String pointer = isSelected ? '❯' : ' ';
      final String iconStr = item.icon.isNotEmpty ? '${item.icon} ' : '';
      final String labelPadded = item.label.padRight(26);

      if (noColor) {
        final String mark = isSelected ? '> ' : '  ';
        stdout.writeln('$mark$iconStr$labelPadded ${item.description}');
      } else {
        if (isSelected) {
          stdout.writeln(
            '  $_ansiCyan$_ansiBold$pointer $iconStr$labelPadded$_ansiReset '
            '$_ansiGreen$_ansiBold${item.description}$_ansiReset',
          );
        } else {
          stdout.writeln(
            '    $iconStr$labelPadded '
            '$_ansiDim${item.description}$_ansiReset',
          );
        }
      }
    }

    if (!isFirstRender) {
      // Re-print the tip line
      final String tip = noColor
          ? '  (Use ↑/↓ or j/k to navigate, Enter to select, q to exit)'
          : '  $_ansiDim(Use ↑/↓ or j/k to navigate, Enter to select, q to exit)$_ansiReset';
      stdout.writeln(tip);
    }
  }

  static void _cleanUp(
      int itemCount, bool originalEchoMode, bool originalLineMode) {
    // Clear the menu lines so terminal looks clean upon selection
    final int linesToMoveUp = itemCount + 2; // items + prompt + tip
    for (int i = 0; i < linesToMoveUp; i++) {
      stdout.write('$_ansiCursorUp$_ansiClearLine');
    }
    _restoreTerminal(originalEchoMode, originalLineMode);
  }

  static void _restoreTerminal(bool originalEchoMode, bool originalLineMode) {
    try {
      stdout.write(_ansiShowCursor);
      stdin.echoMode = originalEchoMode;
      stdin.lineMode = originalLineMode;
    } on Object catch (_) {
      // Ignore if terminal is already closed
    }
  }

  /// ANSI reset code
  static String get ansiReset => _ansiReset;
}
