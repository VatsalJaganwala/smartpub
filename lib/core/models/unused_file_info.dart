/// Unused File Information Models
///
/// Contains models for tracking unreferenced (dead) Dart files and analysis results.
library;

/// Represents a single unused or unreferenced Dart file.
class UnusedFileInfo {
  const UnusedFileInfo({
    required this.path,
    required this.lineCount,
    required this.byteSize,
    required this.lastModified,
  });

  /// Relative path to the file from project root (e.g. `lib/screens/old_screen.dart`)
  final String path;

  /// Number of lines of code in the file
  final int lineCount;

  /// File size in bytes
  final int byteSize;

  /// Last modification timestamp
  final DateTime lastModified;

  /// Human-readable file size (e.g. 1.2 KB, 340 B)
  String get formattedSize {
    if (byteSize < 1024) {
      return '$byteSize B';
    } else if (byteSize < 1024 * 1024) {
      return '${(byteSize / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(byteSize / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
  }
}

/// Container for the unused files analysis results.
class UnusedFilesResult {
  const UnusedFilesResult({
    required this.unusedFiles,
    required this.scannedFiles,
    required this.entrypoints,
    required this.totalFilesScanned,
    required this.totalDeadLines,
    required this.totalDeadBytes,
  });

  /// List of files that are unreachable from any entrypoint
  final List<UnusedFileInfo> unusedFiles;

  /// All Dart file paths scanned in lib/
  final List<String> scannedFiles;

  /// Entrypoint file paths used as reachability roots
  final List<String> entrypoints;

  /// Total number of files scanned in lib/
  final int totalFilesScanned;

  /// Total lines of code across all unused files
  final int totalDeadLines;

  /// Total byte size across all unused files
  final int totalDeadBytes;

  /// Whether any unused files were detected
  bool get hasUnusedFiles => unusedFiles.isNotEmpty;

  /// Human-readable total dead size
  String get formattedDeadSize {
    if (totalDeadBytes < 1024) {
      return '$totalDeadBytes B';
    } else if (totalDeadBytes < 1024 * 1024) {
      return '${(totalDeadBytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(totalDeadBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
  }
}
