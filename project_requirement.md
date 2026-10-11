# 📦 SmartPub — Flutter Dependency Analyzer

> **The smart way to manage Flutter dependencies.**

### Project Requirements & Strategic Roadmap

---

## 📊 Project Status

**Current Status:** Core Requirements Complete & Competitor Parity Achieved (Phase 1 of Roadmap)
**Overall Progress:** 100% Core Engine & Grouping Complete

### ✅ Implemented Features

#### 1. Core Analysis Engine
- ✅ **Context-Based Dependency Detection:** Regex & AST import scanning across `lib/`, `test/`, `bin/`, `tool/`.
- ✅ **Missing Dependency Detection:** Identifies packages imported in code but not declared in `pubspec.yaml` (excluding SDK/self-imports).
- ✅ **Over- and Under-Promoted Detection:** Identifies packages in the wrong section (`dependencies` vs `dev_dependencies`).
- ✅ **Duplicate & Conflict Detection:** Flags dependencies declared in both sections and detects version constraint mismatches.
- ✅ **Multi-line Dependency Support:** Handles path, git, and hosted dependency blocks.

#### 2. CLI, CI/CD & Configuration
- ✅ **Subcommand CLI Architecture:** `smartpub check`, `smartpub clean`, `smartpub group`, `smartpub init`, `smartpub restore`, `smartpub update`.
- ✅ **CI/CD Integration & Exit Codes:**
  - `0` → Clean / violations fixed / warn-only mode.
  - `1` → Violations detected (fails CI pipelines).
  - `2` → Tool error (missing pubspec, I/O error).
  - `3` → Invalid CLI arguments.
- ✅ **Flags:** `--no-color` (plain output), `--no-fail-on-violations` (warn-only mode for CI migration), `--config <path>`.
- ✅ **Configuration System (`smartpub.yaml`):** Persistent ignore list, exclude globs (`lib/generated/**`), check filters, and pin policy.
- ✅ **Programmatic Dart API:** Clean library exports in `lib/smartpub.dart` for tools and IDEs.

#### 3. Operations & Safety
- ✅ **Safety Backup & Restore:** Auto-backup before mutations (`pubspec.yaml.bak`) and single-command restore (`smartpub restore`).
- ✅ **Auto-Apply Mode (`smartpub clean`):** Removes unused and fixes misplaced dependencies automatically.
- ✅ **Interactive Mode (`smartpub clean --interactive`):** Step-by-step confirmation wizard.
- ✅ **In-App Global Update Checker:** Silent background checks with update notification box.

#### 4. Functional Organization (Moat Feature)
- ✅ **Functional Grouping (`smartpub group --apply`):** Automatically organizes dependencies into categorized, commented YAML sections.
- ✅ **FlutterGems Integration:** Cloud categorization via API with offline disk cache (`.smartpub/gems_cache.json`).
- ✅ **Interactive Grouping Overrides (`smartpub group --interactive`):** User category customization saved to `group-overrides.yaml`.

---

## 🧭 Overview

**SmartPub** is a developer tool designed to analyze, clean, and organize dependencies in a Flutter project’s `pubspec.yaml` file.

It replaces and surpasses legacy tools (like `dependency_validator`) by offering not only static violation detection, but also automated fixing, interactive wizards, safety backups, and intelligent semantic categorization.

---

## 🗺️ Roadmap & Implementation Alignment

Comparing against [smartpub_implementation_guide.md](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/smartpub_implementation_guide.md):

| Guide Milestone | Feature | Guide Status | Implementation Status | Location |
| :--- | :--- | :---: | :---: | :--- |
| **Phase 1: Critical Parity** | Non-zero exit codes on violations (exit 1/0/2) | [x] | ✅ Implemented | [smartpub.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/bin/smartpub.dart#L282-L306) |
| | `smartpub.yaml` config file & exclusions | [x] | ✅ Implemented | [config.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/lib/core/config.dart), [smartpub.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/bin/smartpub.dart#L566-L618) |
| | Missing dependency detection | [x] | ✅ Implemented | [analyzer.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/lib/core/analyzer.dart#L117-L160) |
| | Over- and under-promoted detection | [x] | ✅ Implemented | [analyzer.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/lib/core/analyzer.dart#L71-L110) |
| **Phase 2: Moat Features** | Monorepo / Pub Workspace support (`-C <path>`) | [x] | ✅ Implemented | [workspace.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/lib/core/workspace.dart), [smartpub.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/bin/smartpub.dart) |
| | Dependency health scoring (pub.dev API scores) | [ ] | ⏳ Planned | Pending implementation |
| | Version constraint quality analysis (pins, stale bounds) | [ ] | ⏳ Planned | Pending implementation |
| | License compliance scanning (GPL / copyleft check) | [ ] | ⏳ Planned | Pending implementation |
| | Transitive dependency visibility (`package_config.json`) | [ ] | ⏳ Planned | Pending implementation |
| **Phase 3: Ecosystem Integration** | GitHub Actions Marketplace Action (`smartpub-action`) | [ ] | ⏳ Planned | Deployment / CI repo |
| | SARIF output format (`--format=sarif`) | [ ] | ⏳ Planned | Pending CLI formatter |
| | Programmatic Dart API (`lib/smartpub.dart`) | [ ] | ✅ Implemented | [smartpub.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/lib/smartpub.dart) |
| **Phase 4: Trust Infrastructure** | Verified publisher domain on pub.dev | [ ] | ⏳ Release step | External |
| | Test suite with coverage & synthetic fixtures | [ ] | 🚧 In Progress | [test/](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/test) |
| | Release cadence + CHANGELOG discipline | [ ] | 🚧 Ongoing | [CHANGELOG.md](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/CHANGELOG.md) |

---

## 🗂️ Project Structure

```
smartpub/
├── bin/
│   └── smartpub.dart                  # Main CLI entry, routing & exit codes
├── lib/
│   ├── smartpub.dart                  # Public library exports for programmatic API
│   ├── categorization/                # Categorization & grouping module
│   │   ├── gems_integration.dart      # FlutterGems ecosystem mapping
│   │   ├── grouping_service.dart      # Pubspec section & comment generator
│   │   ├── suggestion_service.dart    # Category suggestions
│   │   └── services/                  # API, Cache, Categorizer services
│   ├── core/                          # Core analysis engine
│   │   ├── analyzer.dart              # Usage scanning & dependency validation
│   │   ├── config.dart                # CLI, file constants, and smartpub.yaml parser
│   │   ├── strings.dart               # UI message strings
│   │   └── models/                    # Data models (DependencyInfo, Config, Violations)
│   ├── services/                      # Operations & persistence
│   │   ├── apply_service.dart         # Auto/interactive change applicator
│   │   ├── backup_service.dart        # Backup and restore utilities
│   │   ├── pubspec_manager.dart       # YAML read/write and parser utilities
│   │   └── update_checker.dart        # pub.dev global version update checks
│   └── ui/                            # CLI presentation layer
│       ├── cli_output.dart            # ANSI color & box formatter
│       ├── interactive_service.dart   # Interactive CLI prompts
│       ├── interactive_grouping_service.dart # Interactive category wizard
│       └── loader.dart                # Animated console spinners
└── test/
    ├── analyzer_test.dart
    ├── apply_service_test.dart
    ├── backup_service_test.dart
    └── grouping_service_test.dart
```

---

## 🧰 Tech Stack

- **Language:** Dart (>=3.0.0)
- **Dependencies:**
  - `yaml` → YAML parsing & AST
  - `ansicolor` → CLI color output
  - `args` → Command line argument parsing
  - `glob` & `path` → File resolution and path matching
  - `http` → Remote package categorization & update checking
- **Testing:** `test` package

---

## ⚙️ Command Reference

| Command | Status | Description |
| :--- | :---: | :--- |
| `smartpub` / `smartpub check` | ✅ | Analyze dependencies without modifying files (exits 1 if violations found) |
| `smartpub clean` | ✅ | Automatically remove unused and fix misplaced dependencies |
| `smartpub clean --interactive` | ✅ | Review and apply dependency fixes interactively |
| `smartpub group` | ✅ | Preview functional dependency categorization |
| `smartpub group --apply` | ✅ | Reorganize `pubspec.yaml` into categorized sections with comments |
| `smartpub group --interactive` | ✅ | Interactive wizard to customize and save category overrides |
| `smartpub init` | ✅ | Initialize a default `smartpub.yaml` configuration file |
| `smartpub restore` | ✅ | Restore `pubspec.yaml` from the latest backup (`pubspec.yaml.bak`) |
| `smartpub update` | ✅ | Update globally activated SmartPub to the latest version |
| `--no-color` | ✅ | Disable colored output (for CI logs) |
| `--no-fail-on-violations` | ✅ | Exit 0 even when violations exist (warn-only mode for CI migration) |
| `--config <path>` | ✅ | Custom configuration file path (default: `smartpub.yaml`) |

---

## 📄 License

MIT License

---

## 👥 Author / Maintainer

**Vatsal Jaganwala**  
Flutter Developer & Open Source Contributor
