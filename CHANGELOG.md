# 📄 Changelog
---

### **[1.5.0] – 2026-12-06**

#### ✨ What’s New

* **100% Offline Client-Side ML Dependency Grouping (`smartpub group`)**:
  * Replaced external FlutterGems web-scraping API calls with a pure-Dart **TF-IDF + Multinomial Naive Bayes** classifier (`tool/train_ml_model.dart`, `LocalMlClassifier`).
  * **Multi-Signal Context Extraction (`PackageContextExtractor`)**: Reads local `.dart_tool/package_config.json` and `$PUB_CACHE` `pubspec.yaml` metadata (`description`, `topics`, `dependencies`) alongside project usage signals (import counts, directory tokens, co-imported neighbors).
  * **Adaptive Grouping & Internal KPIs (`AdaptiveGroupClusterer`)**: Adjusts group granularity (`compact` `< 8`, `standard` `8–17`, `detailed` `>= 18` imported dependencies) and consolidates sparse singletons while preserving explicit `group-overrides.yaml` entries.
  * **Local Override Learning**: Overrides from `smartpub group --interactive` persist to `~/.smartpub/local_model_priors.json` so the client model adapts locally without third-party servers.

#### 🗑️ Removed

* Removed the external Cloudflare Worker / FlutterGems scraping client (`ApiService` and `CATEGORIZATION_BACKEND_API.md`); `GemsIntegration` is deprecated in favor of `LocalCategorizer`.

---

### **[1.4.0] – 2026-12-06**

#### ✨ What’s New

* **Transitive Dependency Visibility (`smartpub why <pkg>` & `smartpub transitives`)**:
  * Trace dependency resolution chains from root `pubspec.yaml` through `pubspec.lock` to see why any package is present in your project.
  * Scan source code for undeclared transitive dependencies imported directly without a `pubspec.yaml` entry.
* **Dead Code & Unused Declarations (`smartpub deadcode` & `check --declarations`)**:
  * Detect unused functions, variables, private fields, and unreachable code across the project using Dart analyzer diagnostics.

#### 🐛 Bug Fixes

* **Conditional Import/Export Stubs**: Fixed `DependencyAnalyzer` and `TransitiveAnalyzer` so packages referenced only inside conditional `if (dart.library.*) 'package:...'` clauses (such as platform-specific stubs) are correctly detected as used.

---

### **[1.3.0] – 2026-12-06**

#### ✨ What’s New

* **Unused Dart Files Detection (`smartpub files`)**:
  * Performs reachability graph analysis from project entrypoints (`main.dart`, `lib/<pkg>.dart`, `bin/`, `test/`, Flutter plugin metadata, and custom `entrypoints` in `smartpub.yaml`) to detect unreachable dead `.dart` files in `lib/`.
  * Handles `part`/`part of`, conditional imports/exports, generated files (`*.g.dart`, `*.freezed.dart`), and circular imports safely.
  * Supports `smartpub files --delete` to safely remove dead files from disk.
* **Unused & Missing Assets Scanner (`smartpub assets`)**:
  * Performs two-way asset hygiene scanning between `pubspec.yaml` `flutter.assets` declarations, files on disk, and code references.
  * Handles resolution variants (`2.0x`, `3.0x`) and `exclude_assets` configuration in `smartpub.yaml`.
  * Supports `smartpub assets --delete` to safely remove unreferenced assets and reports potential bundle size savings.

---

### **[1.2.0] – 2026-12-06**

#### ✨ What’s New

* **Interactive Menu & CLI Polish**:
  * Added interactive menu mode and strict type safety improvements across core analyzers.
* **Monorepo & Pub Workspace Support**:
  * Added `-C` / `--directory` command-line option to target sub-packages or subdirectories directly.
  * Added automated Dart/Flutter Pub Workspace detection at root `pubspec.yaml` (`workspace: [...]`).
  * Running `smartpub check` at the workspace root automatically analyzes the root package and traverses all member packages, aggregating violation reports.
  * Running `smartpub clean` at the workspace root automatically applies fixes and safety backups across all workspace member packages.
  * Added fallback configuration inheritance: sub-packages without their own `smartpub.yaml` automatically inherit root workspace configuration settings.

---

### **[1.1.1] – 2026-07-06**

#### ✨ What’s New

* **Missing Dependency Detection**: Added support for detecting packages imported or exported in source code but missing from `pubspec.yaml` (critical for preventing hidden transitive dependency breaks).
* **Animated Spinners & CLI Loaders**: Added live animated spinners and progress feedback for slow dependency grouping/categorization tasks.

---
### **[1.1.0] – 2026-07-05**

#### ✨ What’s New

* **Misplaced Dependency Detection**: Added support for detecting over-promoted packages (used only in tests/tools but declared in dependencies) and under-promoted packages (used in core libraries but declared in dev_dependencies) and automatically or interactively relocating them during cleanup.
* **Persistent Configuration (`smartpub.yaml`)**: Added support for team-shareable project configuration files to define directory exclusions (using globs), package ignore lists, and selection check toggles.
* **Setup Initialization Command (`init`)**: Added the `smartpub init` command to safely initialize a fully commented default config template in the project root.
* **Export Scanning**: Expanded the scanner engine to parse and verify `export` statements alongside imports, resolving false-positive unused warnings for exported library packages.

---
### **[1.0.8] – 2026-03-15**

#### ✨ What’s New

* **CI Integration Support:** SmartPub now returns standard Unix exit codes (`0` for success, `1` for violations found, `2` for tool errors, `3` for invalid arguments), making it perfect for CI/CD pipelines (GitHub Actions, GitLab CI, Bitrise).
* Added `--no-fail-on-violations` flag to run in "warn-only" mode (always exits `0`), which is helpful during initial CI migration.
---

### **[1.0.7] – 2026-03-08**

#### 🐛 Bug Fixes

* Fixed `flutter` SDK being incorrectly detected as unused during `clean` and `group` commands.
* Ensured `flutter` SDK is always placed at the top of `pubspec.yaml` when running `smartpub group --apply`.

---

## [1.0.6] – 2026-02-22

### 🐛 Bug Fixes

* Fixed a bug where the update notification could appear even if the tool was up-to-date.

---
## [1.0.4] – 2026-02-09

### 📚 Documentation

* Updated example documentation with comprehensive usage scenarios
* Added interactive mode examples with sample outputs
* Included category override examples with `group-overrides.yaml`
* Updated CI/CD integration examples to use new command syntax
* Improved quick start guide with all available commands

---

## [1.0.3] – 2026-02-09

### 🐛 Bug Fixes

* Fixed "Category not found" error causing app crashes when API returns error responses
* Improved null safety across all JSON parsing operations
* Enhanced error handling to gracefully handle malformed API responses and missing data fields

### 🔄 Improvements

* Better resilience when categorization API is unavailable or returns unexpected data
* Application continues execution with safe defaults instead of crashing on data errors

---

## [1.0.2] – 2026-02-08

### ✨ What’s New

* New **simplified CLI commands**: `check`, `clean`, `group`, `restore`, `update`
* **Preview-first workflows** for both unused dependency detection and categorization
* **Interactive categorization** with clearer prompts and progress indicators
* Visual confirmation when keeping suggested categories during interactive grouping

### 🔄 What Changed

* `check` is now the **default command** when no arguments are provided
* Categorization is faster and more reliable with automatic caching
* Help output is clearer and easier to understand for new users


### 🚀 Improvements

* Faster categorization performance
* Clearer error messages for invalid command usage
* Safer workflows with restore guidance after changes

---

## [1.0.1] – 2025-10-20

### 🔄 Improvements

* Dev dependencies are no longer incorrectly flagged as unused
* Smarter detection of when dependencies should move between sections
* Reduced false positives for build tools and linters

---

## [1.0.0] – 2025-10-18

### 🎉 Initial Release

* Detect unused dependencies in Flutter and Dart projects
* Automatically remove unused and misplaced dependencies
* Interactive cleanup mode with confirmations
* Automatic backup and restore support
* Works across all Flutter platforms

---
