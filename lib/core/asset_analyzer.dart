import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'config.dart';
import 'models/asset_info.dart';
import 'models/smartpub_config.dart';

/// Analyzer that scans Flutter asset directories, `pubspec.yaml` declarations,
/// and Dart source files to detect unused assets and undeclared asset references.
class AssetAnalyzer {
  AssetAnalyzer({
    this.projectPath = '.',
    this.config = const SmartpubConfig(),
  });

  /// Root directory of the project.
  final String projectPath;

  /// User configuration settings.
  final SmartpubConfig config;

  /// Known asset file extensions.
  static const Set<String> assetExtensions = <String>{
    '.png',
    '.jpg',
    '.jpeg',
    '.svg',
    '.gif',
    '.webp',
    '.bmp',
    '.ico',
    '.json',
    '.ttf',
    '.otf',
    '.woff',
    '.woff2',
    '.mp3',
    '.wav',
    '.ogg',
    '.mp4',
    '.mov',
    '.avi',
    '.webm',
    '.flv',
    '.rive',
    '.riv',
  };

  /// Non-asset files to ignore when traversing asset folders.
  static const Set<String> _ignoredFilenames = <String>{
    '.ds_store',
    '.gitkeep',
    '.gitignore',
    'readme.md',
    'license',
    'license.md',
    'license.txt',
  };

  /// Regex pattern for resolution variants directory (e.g. `2.0x`, `3.0x`, `1.5x`).
  static final RegExp _variantDirRegex = RegExp(r'^\d+(\.\d+)?x$');

  /// Regex matching string literals in Dart code.
  static final RegExp _stringLiteralRegex = RegExp(
    r"""(?:r?'''(?:[\s\S]*?)'''|r?"""
    r'"""(?:[\s\S]*?)"""'
    r"""|r?'(?:[^'\\]|\\.)*'|r?"(?:[^"\\]|\\.)*")""",
    multiLine: true,
  );

  /// Regex matching Dart string interpolation placeholders (${...} or $var).
  static final RegExp _interpolationRegex =
      RegExp(r'\$\{[^}]+\}|\$[a-zA-Z0-9_]+');

  /// Suffixes indicating auto-generated Dart files to ignore.
  static const List<String> _generatedSuffixes = <String>[
    '.g.dart',
    '.freezed.dart',
    '.mocks.dart',
    'generated_plugin_registrant.dart',
  ];

  /// Run asset analysis on the project.
  Future<AssetScanResult> analyze() async {
    final List<Glob> excludeGlobs =
        config.exclude.map((String pattern) => Glob(pattern)).toList();
    final List<Glob> assetExcludeGlobs =
        config.excludeAssets.map((String pattern) => Glob(pattern)).toList();

    // 1. Parse pubspec.yaml for flutter.assets declarations
    final List<String> declaredPatterns = _extractDeclaredAssets();
    final bool hasFlutterSection = _hasFlutterSection();

    // 2. Discover asset files on disk
    final Map<String, AssetItem> discoveredAssets = <String, AssetItem>{};
    await _discoverAssetsOnDisk(
      discoveredAssets,
      declaredPatterns,
      excludeGlobs,
      assetExcludeGlobs,
    );

    // Also include any explicitly declared single-file assets from pubspec that might be missing on disk
    for (final String pattern in declaredPatterns) {
      if (!pattern.endsWith('/') && !pattern.startsWith('packages/')) {
        final String normalized = _normalizePath(pattern);
        if (!discoveredAssets.containsKey(normalized)) {
          final File f = File(p.join(projectPath, normalized));
          discoveredAssets[normalized] = AssetItem(
            logicalPath: normalized,
            relativePath: normalized,
            sizeBytes: f.existsSync() ? f.lengthSync() : 0,
            existsOnDisk: f.existsSync(),
            isDeclaredInPubspec: true,
          );
        }
      }
    }

    // 3. Scan Dart source files for string literals and references
    final Map<String, List<AssetReference>> codeStringOccurrences =
        await _scanCodeForStringLiterals(excludeGlobs);
    _extractPubspecIconReferences(codeStringOccurrences);

    final Map<String, String> fontAssetToFamily = _extractFontAssetToFamily();

    // 4. Match asset files against code string references
    for (final MapEntry<String, AssetItem> entry in discoveredAssets.entries) {
      final String logicalPath = entry.key;
      final AssetItem item = entry.value;

      final String? fontFamily = fontAssetToFamily[logicalPath];
      final List<AssetReference> matched = _findReferencesForAsset(
          logicalPath, codeStringOccurrences,
          fontFamily: fontFamily);
      item.references.addAll(matched);
    }

    // 5. Detect missing asset declarations (used in code, but absent from pubspec.yaml)
    final List<MissingAssetDeclaration> missingDeclarations =
        <MissingAssetDeclaration>[];

    if (hasFlutterSection) {
      final Set<String> checkedCodeStrings = <String>{};

      for (final MapEntry<String, List<AssetReference>> entry
          in codeStringOccurrences.entries) {
        final String rawStr = entry.key;
        final String normalizedCandidate = _normalizePath(rawStr);

        if (checkedCodeStrings.contains(normalizedCandidate)) {
          continue;
        }
        checkedCodeStrings.add(normalizedCandidate);

        // Check if string looks like an asset reference
        if (_isLikelyAssetReference(normalizedCandidate)) {
          // Standard Flutter SDK assets/fonts are bundled by the SDK
          if (normalizedCandidate == 'fonts/MaterialIcons-Regular.otf' ||
              normalizedCandidate == 'fonts/MaterialIcons-Regular.ttf' ||
              normalizedCandidate ==
                  'packages/cupertino_icons/assets/CupertinoIcons.ttf') {
            continue;
          }

          // Check if declared in pubspec.yaml directly or as a subpath under assets/
          final bool isCovered =
              _isCoveredByPubspec(normalizedCandidate, declaredPatterns) ||
                  _isCoveredByPubspec(
                      'assets/$normalizedCandidate', declaredPatterns) ||
                  declaredPatterns.any((String p) =>
                      p == normalizedCandidate ||
                      p == 'assets/$normalizedCandidate' ||
                      p.endsWith('/$normalizedCandidate'));

          if (!isCovered) {
            // Only report missing declarations for assets referenced in Dart code
            final bool isReferencedInDartCode = entry.value.any(
              (AssetReference r) =>
                  r.filePath.endsWith(FileConfig.dartExtension),
            );
            if (!isReferencedInDartCode) {
              continue;
            }

            // Check if every reference was an absolute URL or path starting with slash
            final bool isAbsoluteUrlOrPath = entry.value.every(
              (AssetReference r) =>
                  r.rawString.startsWith('/') || r.rawString.startsWith(r'\'),
            );
            if (isAbsoluteUrlOrPath) {
              continue;
            }

            final File diskFile =
                File(p.join(projectPath, normalizedCandidate));
            final bool exists = diskFile.existsSync();

            // If the asset does not exist on disk, only report it if it was referenced
            // in application code (lib/ or bin/). Non-existent strings only in test/
            // are almost always mock URL paths or fake test fixtures.
            final bool isUsedInAppCode = entry.value.any(
              (AssetReference r) =>
                  r.filePath.startsWith('lib/') ||
                  r.filePath.startsWith('bin/'),
            );
            if (!exists && !isUsedInAppCode) {
              continue;
            }

            missingDeclarations.add(
              MissingAssetDeclaration(
                assetPath: normalizedCandidate,
                references: entry.value,
                existsOnDisk: exists,
              ),
            );
          }
        }
      }
    }

    // Sort outputs
    final List<AssetItem> allAssetsList = discoveredAssets.values.toList()
      ..sort(
          (AssetItem a, AssetItem b) => a.logicalPath.compareTo(b.logicalPath));

    final List<AssetItem> unusedList =
        allAssetsList.where((AssetItem item) => !item.isUsed).toList();

    missingDeclarations.sort(
        (MissingAssetDeclaration a, MissingAssetDeclaration b) =>
            a.assetPath.compareTo(b.assetPath));

    return AssetScanResult(
      allAssets: allAssetsList,
      unusedAssets: unusedList,
      missingDeclarations: missingDeclarations,
    );
  }

  /// Check if pubspec has a `flutter:` section
  bool _hasFlutterSection() {
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return false;
    }
    try {
      final YamlNode doc = loadYamlNode(file.readAsStringSync());
      if (doc is YamlMap && doc.containsKey('flutter')) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Parse pubspec.yaml and extract flutter: assets: paths
  List<String> _extractDeclaredAssets() {
    final List<String> declared = <String>[];
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return declared;
    }

    try {
      final YamlNode doc = loadYamlNode(file.readAsStringSync());
      if (doc is! YamlMap) {
        return declared;
      }

      final dynamic flutter = doc['flutter'];
      if (flutter is! YamlMap) {
        return declared;
      }

      final dynamic assets = flutter['assets'];
      if (assets is YamlList) {
        for (final dynamic item in assets) {
          if (item is String) {
            declared.add(_normalizePath(item));
          } else if (item is YamlMap && item.containsKey('path')) {
            declared.add(_normalizePath(item['path'].toString()));
          }
        }
      }

      final dynamic fonts = flutter['fonts'];
      if (fonts is YamlList) {
        for (final dynamic fontGroup in fonts) {
          if (fontGroup is YamlMap) {
            final dynamic fontList = fontGroup['fonts'];
            if (fontList is YamlList) {
              for (final dynamic fontItem in fontList) {
                if (fontItem is YamlMap && fontItem.containsKey('asset')) {
                  declared.add(_normalizePath(fontItem['asset'].toString()));
                } else if (fontItem is String) {
                  declared.add(_normalizePath(fontItem));
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    return declared;
  }

  /// Parse pubspec.yaml and extract font asset to family name mappings
  Map<String, String> _extractFontAssetToFamily() {
    final Map<String, String> mapping = <String, String>{};
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return mapping;
    }

    try {
      final YamlNode doc = loadYamlNode(file.readAsStringSync());
      if (doc is YamlMap && doc['flutter'] is YamlMap) {
        final dynamic fonts = doc['flutter']['fonts'];
        if (fonts is YamlList) {
          for (final dynamic fontGroup in fonts) {
            if (fontGroup is YamlMap && fontGroup.containsKey('family')) {
              final String family = fontGroup['family'].toString().trim();
              final dynamic fontList = fontGroup['fonts'];
              if (fontList is YamlList) {
                for (final dynamic fontItem in fontList) {
                  if (fontItem is YamlMap && fontItem.containsKey('asset')) {
                    mapping[_normalizePath(fontItem['asset'].toString())] =
                        family;
                  } else if (fontItem is String) {
                    mapping[_normalizePath(fontItem)] = family;
                  }
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    return mapping;
  }

  /// Extracts icon asset paths configured in pubspec.yaml for launcher icons
  /// (e.g. flutter_icons, flutter_launcher_icons).
  void _extractPubspecIconReferences(
    Map<String, List<AssetReference>> occurrences,
  ) {
    final File file = File(p.join(projectPath, FileConfig.pubspecFile));
    if (!file.existsSync()) {
      return;
    }

    try {
      final YamlNode doc = loadYamlNode(file.readAsStringSync());
      if (doc is! YamlMap) {
        return;
      }

      void checkIconMap(dynamic iconConfig) {
        if (iconConfig is YamlMap) {
          for (final MapEntry<dynamic, dynamic> entry in iconConfig.entries) {
            final dynamic val = entry.value;
            if (val is String &&
                (val.contains('/') ||
                    assetExtensions.contains(p.extension(val).toLowerCase()))) {
              occurrences.putIfAbsent(val, () => <AssetReference>[]).add(
                    AssetReference(
                      filePath: FileConfig.pubspecFile,
                      lineNumber: 1,
                      rawString: val,
                    ),
                  );
            }
          }
        }
      }

      checkIconMap(doc['flutter_icons']);
      checkIconMap(doc['flutter_launcher_icons']);
    } catch (_) {}
  }

  /// Discovers asset files on disk in assets/ directory and any declared directories.
  Future<void> _discoverAssetsOnDisk(
    Map<String, AssetItem> discoveredAssets,
    List<String> declaredPatterns,
    List<Glob> excludeGlobs,
    List<Glob> assetExcludeGlobs,
  ) async {
    final Set<String> targetDirs = <String>{'assets'};
    final List<String> singleFiles = <String>[];

    for (final String pattern in declaredPatterns) {
      if (pattern.startsWith('packages/')) {
        continue;
      }
      if (pattern.endsWith('/')) {
        targetDirs.add(pattern.substring(0, pattern.length - 1));
      } else {
        singleFiles.add(pattern);
      }
    }

    final Set<String> visitedPaths = <String>{};

    for (final String filePattern in singleFiles) {
      final File f = File(p.join(projectPath, filePattern));
      if (!f.existsSync()) {
        continue;
      }

      final String canonicalPath = f.resolveSymbolicLinksSync();
      if (!visitedPaths.add(canonicalPath)) {
        continue;
      }

      final String relPath = _toNormalizedRelative(f.path);
      final String fileName = p.basename(relPath).toLowerCase();

      if (_ignoredFilenames.contains(fileName) ||
          relPath.endsWith(FileConfig.dartExtension)) {
        continue;
      }

      if (_isExcluded(relPath, excludeGlobs) ||
          _isExcluded(relPath, assetExcludeGlobs)) {
        continue;
      }

      final int fileSize = f.lengthSync();
      discoveredAssets[relPath] = AssetItem(
        logicalPath: relPath,
        relativePath: relPath,
        sizeBytes: fileSize,
        existsOnDisk: true,
        isDeclaredInPubspec: true,
      );
    }

    for (final String dirName in targetDirs) {
      final Directory d = Directory(p.join(projectPath, dirName));
      if (!d.existsSync()) {
        continue;
      }

      await for (final FileSystemEntity entity in d.list(recursive: true)) {
        if (entity is! File) {
          continue;
        }

        final String canonicalPath = entity.resolveSymbolicLinksSync();
        if (!visitedPaths.add(canonicalPath)) {
          continue;
        }

        final String relPath = _toNormalizedRelative(entity.path);
        final String fileName = p.basename(relPath).toLowerCase();

        if (_ignoredFilenames.contains(fileName) ||
            relPath.endsWith(FileConfig.dartExtension)) {
          continue;
        }

        if (_isExcluded(relPath, excludeGlobs) ||
            _isExcluded(relPath, assetExcludeGlobs)) {
          continue;
        }

        final int fileSize = entity.lengthSync();

        // Check if this file is a resolution variant (e.g. assets/icons/2.0x/star.png)
        final String parentDirName = p.basename(p.dirname(relPath));
        if (_variantDirRegex.hasMatch(parentDirName)) {
          // It's a variant!
          final String grandParent = p.dirname(p.dirname(relPath));
          final String logicalPath =
              p.posix.join(grandParent, p.basename(relPath));

          final AssetItem item = discoveredAssets.putIfAbsent(
            logicalPath,
            () => AssetItem(
              logicalPath: logicalPath,
              relativePath: logicalPath,
              sizeBytes: 0,
              existsOnDisk: File(p.join(projectPath, logicalPath)).existsSync(),
              isDeclaredInPubspec:
                  _isCoveredByPubspec(logicalPath, declaredPatterns),
            ),
          );

          item.variants.add(
            AssetVariant(
              path: relPath,
              relativePath: relPath,
              sizeBytes: fileSize,
              ratio: parentDirName,
            ),
          );
        } else {
          // Primary asset
          final AssetItem existing = discoveredAssets[relPath] ??
              AssetItem(
                logicalPath: relPath,
                relativePath: relPath,
                sizeBytes: fileSize,
                existsOnDisk: true,
                isDeclaredInPubspec:
                    _isCoveredByPubspec(relPath, declaredPatterns),
              );

          discoveredAssets[relPath] = AssetItem(
            logicalPath: relPath,
            relativePath: relPath,
            sizeBytes: fileSize,
            existsOnDisk: true,
            isDeclaredInPubspec: existing.isDeclaredInPubspec,
            variants: existing.variants,
          );
        }
      }
    }
  }

  /// Scans Dart source files and returns map of extracted string literals to occurrences.
  Future<Map<String, List<AssetReference>>> _scanCodeForStringLiterals(
    List<Glob> excludeGlobs,
  ) async {
    final Map<String, List<AssetReference>> occurrences =
        <String, List<AssetReference>>{};

    for (final String dirName in const <String>['lib', 'bin', 'test', 'tool']) {
      final Directory d = Directory(p.join(projectPath, dirName));
      if (!d.existsSync()) {
        continue;
      }

      await for (final FileSystemEntity entity in d.list(recursive: true)) {
        if (entity is! File ||
            !entity.path.endsWith(FileConfig.dartExtension)) {
          continue;
        }

        final String relPath = _toNormalizedRelative(entity.path);

        if (_isGeneratedFile(relPath) || _isExcluded(relPath, excludeGlobs)) {
          continue;
        }

        try {
          final String content = await entity.readAsString();
          _extractStringsFromContent(content, relPath, occurrences);
        } catch (_) {}
      }
    }

    return occurrences;
  }

  /// Extracts string literal contents and line numbers from Dart file content.
  void _extractStringsFromContent(
    String content,
    String relPath,
    Map<String, List<AssetReference>> occurrences,
  ) {
    final List<int> lineOffsets = <int>[0];
    for (int i = 0; i < content.length; i++) {
      if (content.codeUnitAt(i) == 10) {
        // \n
        lineOffsets.add(i + 1);
      }
    }

    int getLineNumber(int offset) {
      int low = 0;
      int high = lineOffsets.length - 1;
      while (low <= high) {
        final int mid = (low + high) >> 1;
        if (lineOffsets[mid] <= offset) {
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }
      return low;
    }

    for (final RegExpMatch match in _stringLiteralRegex.allMatches(content)) {
      final String raw = match.group(0)!;
      final String unquoted = _unquote(raw);
      if (unquoted.isEmpty) {
        continue;
      }

      final int lineNum = getLineNumber(match.start);
      final AssetReference ref = AssetReference(
        filePath: relPath,
        lineNumber: lineNum,
        rawString: unquoted,
      );

      occurrences.putIfAbsent(unquoted, () => <AssetReference>[]).add(ref);
    }
  }

  /// Strips quotes and raw string prefixes from a Dart string literal.
  String _unquote(String literal) {
    String s = literal.trim();
    if (s.startsWith('r')) {
      s = s.substring(1);
    }
    if (s.startsWith("'''") && s.endsWith("'''") && s.length >= 6) {
      return s.substring(3, s.length - 3);
    }
    if (s.startsWith('"""') && s.endsWith('"""') && s.length >= 6) {
      return s.substring(3, s.length - 3);
    }
    if (s.startsWith("'") && s.endsWith("'") && s.length >= 2) {
      return s.substring(1, s.length - 1);
    }
    if (s.startsWith('"') && s.endsWith('"') && s.length >= 2) {
      return s.substring(1, s.length - 1);
    }
    return s;
  }

  /// Matches code string references to a given logical asset path.
  List<AssetReference> _findReferencesForAsset(
    String logicalPath,
    Map<String, List<AssetReference>> codeStringOccurrences, {
    String? fontFamily,
  }) {
    final List<AssetReference> refs = <AssetReference>[];
    final String basename = p.basename(logicalPath);

    for (final MapEntry<String, List<AssetReference>> entry
        in codeStringOccurrences.entries) {
      final String raw = entry.key;

      // Font family match: e.g. fontFamily: 'WorkSans' references 'assets/fonts/WorkSans-Bold.ttf'
      if (fontFamily != null &&
          (raw == fontFamily ||
              raw.toLowerCase() == fontFamily.toLowerCase())) {
        refs.addAll(entry.value);
        continue;
      }

      final String normalized = _normalizePath(raw);

      // Exact path match: 'assets/images/logo.png'
      if (normalized == logicalPath) {
        refs.addAll(entry.value);
        continue;
      }

      // Suffix path match: e.g. 'images/logo.png' when logical is 'assets/images/logo.png'
      if (logicalPath.endsWith(normalized) && normalized.contains('/')) {
        refs.addAll(entry.value);
        continue;
      }

      // Package path match: 'packages/<pkg>/assets/images/logo.png'
      if (normalized.endsWith('/$logicalPath')) {
        refs.addAll(entry.value);
        continue;
      }

      // Match exact basename only if it has an asset extension and matches
      if (normalized == basename &&
          assetExtensions.contains(p.extension(basename).toLowerCase())) {
        refs.addAll(entry.value);
        continue;
      }

      // Check for interpolated template matching (e.g. 'pieces/$theme/${piece}_$color.png')
      if (raw.contains(r'$')) {
        if (_matchesInterpolatedTemplate(normalized, logicalPath)) {
          refs.addAll(entry.value);
          continue;
        }
      }
    }

    return refs;
  }

  /// Checks if a dynamic/interpolated code string template matches an asset path.
  bool _matchesInterpolatedTemplate(String template, String logicalPath) {
    if (!template.contains(r'$')) {
      return false;
    }

    // Replace all interpolations with a unique wildcard token
    const String wildcard = '___SP_WILDCARD___';
    final String tokenized = template.replaceAll(_interpolationRegex, wildcard);

    // Escape regex characters
    final String escaped = RegExp.escape(tokenized);
    final String segmentPattern = escaped.replaceAll(wildcard, r'[^/]+');

    // Case 1: Template includes extension or end-of-path match
    // e.g. 'pieces/[^/]+/[^/]+_[^/]+\.png' or 'assets/images/pieces/[^/]+/king_black\.png'
    final RegExp fullOrSuffixRegex =
        RegExp('(?:^|/)$segmentPattern\$', caseSensitive: false);
    if (fullOrSuffixRegex.hasMatch(logicalPath)) {
      return true;
    }

    // Case 2: Template represents a directory path prefix (e.g. 'assets/images/pieces/${...}')
    // Only allow prefix matching if the static prefix has at least 2 directory segments
    // to prevent overly broad matching like 'assets/$foo' or 'images/$bar'.
    final int firstInterpIndex = template.indexOf(r'$');
    final String staticPrefix =
        firstInterpIndex > 0 ? template.substring(0, firstInterpIndex) : '';
    final List<String> segments =
        staticPrefix.split('/').where((String s) => s.isNotEmpty).toList();

    if (segments.length >= 2) {
      final RegExp dirPrefixRegex =
          RegExp('(?:^|/)$segmentPattern(?:/.*)?\$', caseSensitive: false);
      if (dirPrefixRegex.hasMatch(logicalPath)) {
        return true;
      }
    }

    return false;
  }

  /// Checks if a string literal looks like an asset reference.
  bool _isLikelyAssetReference(String str) {
    if (str.startsWith('http://') ||
        str.startsWith('https://') ||
        str.startsWith('package:') ||
        str.startsWith('dart:')) {
      return false;
    }

    if (str.startsWith('../') ||
        str.contains('/../') ||
        str.startsWith('./') ||
        str.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[/\\]').hasMatch(str)) {
      return false;
    }

    if (str.contains(r'$')) {
      return false;
    }

    // Exclude code, scripts, configs, and build artifacts
    if (str.endsWith('.dart') ||
        str.endsWith('.js') ||
        str.endsWith('.mjs') ||
        str.endsWith('.ts') ||
        str.endsWith('.html') ||
        str.endsWith('.css') ||
        str.endsWith('.yaml') ||
        str.endsWith('.yml') ||
        str.endsWith('.lock') ||
        str.endsWith('.wasm') ||
        str.endsWith('.sh') ||
        str.endsWith('.bat')) {
      return false;
    }

    // Exclude source and platform dirs unless prefixed with an asset folder
    if (str.startsWith('test/') ||
        str.startsWith('tool/') ||
        str.startsWith('bin/') ||
        str.startsWith('lib/') ||
        str.startsWith('web/') ||
        str.startsWith('android/') ||
        str.startsWith('ios/') ||
        str.startsWith('macos/') ||
        str.startsWith('linux/') ||
        str.startsWith('windows/')) {
      return false;
    }

    final String ext = p.extension(str).toLowerCase();
    if (ext.isEmpty) {
      return false;
    }

    // If starts with standard asset prefixes
    if (str.startsWith('assets/') ||
        str.startsWith('images/') ||
        str.startsWith('fonts/') ||
        str.startsWith('sounds/') ||
        str.startsWith('audio/') ||
        str.startsWith('icons/')) {
      return true;
    }

    // Or if contains an asset extension, a slash, and exists on disk in the project
    if (assetExtensions.contains(ext) && str.contains('/')) {
      return File(p.join(projectPath, str)).existsSync();
    }

    return false;
  }

  /// Checks whether an asset path is covered by any entry in `pubspec.yaml`'s `flutter: assets:`.
  bool _isCoveredByPubspec(String assetPath, List<String> declaredPatterns) {
    final String normalized = _normalizePath(assetPath);

    for (final String pattern in declaredPatterns) {
      final String normalizedPattern = _normalizePath(pattern);

      // Exact file declaration
      if (normalized == normalizedPattern) {
        return true;
      }

      // Directory declaration ending in /
      if (pattern.endsWith('/')) {
        final String dirPrefix = normalizedPattern.endsWith('/')
            ? normalizedPattern
            : '$normalizedPattern/';

        if (normalized.startsWith(dirPrefix)) {
          final String remaining = normalized.substring(dirPrefix.length);
          // In Flutter, directory inclusion only includes files in that directory,
          // NOT subdirectories (with the exception of resolution variants like 2.0x/).
          if (!remaining.contains('/')) {
            return true;
          }

          // Check if remaining has exactly 1 slash and the segment is a variant (e.g. 2.0x/icon.png)
          final List<String> parts = remaining.split('/');
          if (parts.length == 2 && _variantDirRegex.hasMatch(parts[0])) {
            return true;
          }
        }
      }
    }

    return false;
  }

  /// Checks if file matches any exclude glob.
  bool _isExcluded(String relPath, List<Glob> excludeGlobs) {
    for (final Glob glob in excludeGlobs) {
      if (glob.matches(relPath) || glob.matches(p.basename(relPath))) {
        return true;
      }
    }
    return false;
  }

  /// Checks if file is auto-generated Dart code.
  bool _isGeneratedFile(String relPath) {
    for (final String suffix in _generatedSuffixes) {
      if (relPath.endsWith(suffix)) {
        return true;
      }
    }
    return false;
  }

  /// Normalizes path to forward slashes and trims leading/trailing slashes.
  String _normalizePath(String rawPath) {
    String s = rawPath.replaceAll(r'\', '/').trim();
    while (s.startsWith('./')) {
      s = s.substring(2);
    }
    if (s.startsWith('/')) {
      s = s.substring(1);
    }
    return s;
  }

  /// Converts an absolute or relative path to a normalized relative path from project root.
  String _toNormalizedRelative(String filePath) {
    final String rel = p.relative(filePath, from: projectPath);
    return rel.replaceAll(r'\', '/');
  }
}
