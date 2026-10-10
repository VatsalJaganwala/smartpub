# AI Agent Quality Gate & Verification Protocol

This document defines the mandatory development contract for any AI agent implementing features or fixing bugs in the **SmartPub** codebase.

## 🎯 Definition of Done (DoD)

An AI agent **MUST NOT** declare a feature or bug fix complete until ALL five phases of this protocol have been satisfied:

```
[Phase 1: Spec & Edge Cases] ➡️ [Phase 2: Test-First Harness] ➡️ [Phase 3: Implementation] ➡️ [Phase 4: Verification Gate] ➡️ [Phase 5: Self-Audit]
```

---

### Phase 1: Specification & Edge Case Analysis
Before writing or modifying any implementation code:
1. **Identify Failure Modes:** What happens with missing files, invalid YAML, unexpected SDK dependencies, or offline network state?
2. **Define Invariants:** Ensure backwards compatibility, non-destructive defaults (e.g. `--dry-run`), and safety backups (`.bak`).

---

### Phase 2: Test Creation (Unit & Fixture-Driven)
Every feature or bug fix **must** be accompanied by tests in `test/`:
1. **Isolated Filesystem Tests:** Use `TestFixture` in [test/helpers/test_fixture.dart](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/test/helpers/test_fixture.dart) to create temporary sandboxes.
2. **Network Isolation:** Never make real network requests in automated tests. Mock HTTP responses using `MockClient` from `package:http/testing.dart`.
3. **Deterministic Execution:** Keep `concurrency: 1` in `dart_test.yaml` to ensure process-global directories remain isolated during test runs.

---

### Phase 3: Expert Dart & Flutter Implementation
When writing Dart code:
1. **Strict Type Safety:** All code must conform to:
   - `strict-casts: true`
   - `strict-inference: true`
   - `strict-raw-types: true`
   Never use raw `Map` or `List` types without explicit generic type arguments.
2. **Standard Lint Rules:** Adhere to `package:lints/recommended.yaml` as calibrated in [analysis_options.yaml](file:///Users/vatsaljaganwala/Documents/Flutter%20Projects/smartpub_v2/analysis_options.yaml).
3. **No Unchecked Casts:** Safely validate `jsonDecode` and `loadYaml` results using type guards before casting.

---

### Phase 4: Automated Verification Gate Execution
The agent **must execute** the unified verification gate before reporting completion:

```bash
dart run tool/verify.dart
```

This single command automatically validates:
1. **Code Formatting:** `dart format --output=none --set-exit-if-changed .`
2. **Zero Analyzer Warnings/Infos:** `dart analyze --fatal-infos`
3. **100% Test Suite Pass:** `dart test`

If any step fails, the agent must fix the issue and re-run until all 3 steps pass with exit code `0`.

---

### Phase 5: Self-Audit Checklist
Before handing work back to the user:
- [ ] Are all public APIs cleanly documented?
- [ ] Did `dart run tool/verify.dart` exit with code 0?
- [ ] Were temporary artifacts or scratch files cleaned up?

---

### Phase 6: Mandatory Code-Simplification Review
The simplification review is a mandatory final step for every task, including bug fixes, refactoring, and new features.

Before declaring any task complete, the agent must:
- [ ] Question whether every piece of newly written logic is genuinely necessary.
- [ ] Look for simpler implementations that preserve the same behavior.
- [ ] Identify and eliminate redundant conditions, duplicate logic, unnecessary variables, abstractions, functions, and classes.
- [ ] Reuse existing utilities and functionality wherever appropriate.
- [ ] Preserve readability, correctness, security, edge-case handling, and maintainability. Never sacrifice these qualities just to reduce line count.
- [ ] Retain complexity when it is genuinely justified.
- [ ] Run relevant tests, formatting, and static analysis after making changes.
- [ ] Verify that simplifications have not introduced regressions.

