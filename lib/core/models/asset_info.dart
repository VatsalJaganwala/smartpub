import 'dart:io';

/// Represents a source code location where an asset is referenced.
class AssetReference {
  const AssetReference({
    required this.filePath,
    required this.lineNumber,
    required this.rawString,
  });

  /// Path to the Dart file containing the reference (relative to project root).
  final String filePath;

  /// Line number in the Dart file (1-based).
  final int lineNumber;

  /// The exact string literal matching the asset.
  final String rawString;

  @override
  String toString() => '$filePath:$lineNumber';
}

/// Represents a resolution variant of an asset (e.g. `2.0x/icon.png`).
class AssetVariant {
  const AssetVariant({
    required this.path,
    required this.relativePath,
    required this.sizeBytes,
    required this.ratio,
  });

  /// Full or normalized relative path to the variant file.
  final String path;

  /// Relative path within the project root.
  final String relativePath;

  /// Size in bytes of this variant file.
  final int sizeBytes;

  /// Ratio string (e.g. "2.0x", "3.0x").
  final String ratio;
}

/// Information about an asset in the project.
class AssetItem {
  AssetItem({
    required this.logicalPath,
    required this.relativePath,
    this.sizeBytes = 0,
    this.existsOnDisk = false,
    this.isDeclaredInPubspec = false,
    List<AssetVariant>? variants,
    List<AssetReference>? references,
  })  : variants = variants ?? <AssetVariant>[],
        references = references ?? <AssetReference>[];

  /// Logical asset path used in code/pubspec (e.g. `assets/images/logo.png`).
  final String logicalPath;

  /// Path relative to project root on disk (e.g. `assets/images/logo.png`).
  final String relativePath;

  /// Size in bytes of the primary asset file.
  final int sizeBytes;

  /// Whether the file exists on the local filesystem.
  final bool existsOnDisk;

  /// Whether this asset or its directory is declared under `flutter: assets:`.
  final bool isDeclaredInPubspec;

  /// Resolution variants of this asset (e.g., `2.0x`, `3.0x`).
  final List<AssetVariant> variants;

  /// Locations where this asset is referenced in Dart code.
  final List<AssetReference> references;

  /// Whether this asset is referenced anywhere in code.
  bool get isUsed => references.isNotEmpty;

  /// Total size in bytes of the base asset and all its variants.
  int get totalSizeBytes {
    int total = sizeBytes;
    for (final AssetVariant variant in variants) {
      total += variant.sizeBytes;
    }
    return total;
  }

  /// Formatted size string for display.
  String get formattedSize => formatBytes(totalSizeBytes);

  /// Helper to format byte counts into human readable strings.
  static String formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
  }

  /// Delete this asset and all its variants from disk.
  Future<int> deleteFromDisk(String projectRoot) async {
    int deletedCount = 0;
    final File primary = File('$projectRoot/$relativePath');
    if (primary.existsSync()) {
      await primary.delete();
      deletedCount++;
    }
    for (final AssetVariant variant in variants) {
      final File variantFile = File('$projectRoot/${variant.relativePath}');
      if (variantFile.existsSync()) {
        await variantFile.delete();
        deletedCount++;
      }
    }
    return deletedCount;
  }
}

/// Represents an asset referenced in Dart code but not declared in `pubspec.yaml`.
class MissingAssetDeclaration {
  const MissingAssetDeclaration({
    required this.assetPath,
    required this.references,
    required this.existsOnDisk,
  });

  /// The asset path referenced in code (e.g. `assets/icons/alarm.svg`).
  final String assetPath;

  /// Code locations referencing this asset.
  final List<AssetReference> references;

  /// Whether the asset file exists on disk despite not being declared in pubspec.yaml.
  final bool existsOnDisk;
}

/// Result of an asset analysis scan.
class AssetScanResult {
  const AssetScanResult({
    required this.allAssets,
    required this.unusedAssets,
    required this.missingDeclarations,
  });

  /// All assets discovered on disk or declared in pubspec.
  final List<AssetItem> allAssets;

  /// Assets that are never referenced in code.
  final List<AssetItem> unusedAssets;

  /// Code asset references missing from `pubspec.yaml`'s `flutter: assets:`.
  final List<MissingAssetDeclaration> missingDeclarations;

  /// Total count of assets discovered.
  int get totalAssetCount => allAssets.length;

  /// Total size of all discovered assets.
  int get totalSizeBytes {
    return allAssets.fold<int>(
        0, (int sum, AssetItem item) => sum + item.totalSizeBytes);
  }

  /// Total bytes that can be saved by removing unused assets.
  int get potentialSavingsBytes {
    return unusedAssets.fold<int>(
        0, (int sum, AssetItem item) => sum + item.totalSizeBytes);
  }

  /// Formatted total size.
  String get formattedTotalSize => AssetItem.formatBytes(totalSizeBytes);

  /// Formatted potential savings size.
  String get formattedSavings => AssetItem.formatBytes(potentialSavingsBytes);

  /// Whether any asset hygiene violations exist.
  bool get hasViolations =>
      unusedAssets.isNotEmpty || missingDeclarations.isNotEmpty;
}
