# SmartPub Agent Quality Contract

Welcome, agent! When working on SmartPub, you **must** strictly adhere to our Quality Gate.

See full specification in [.agents/rules/quality-gate.md](file:///.agents/rules/quality-gate.md).

## Quick Verification Command
Whenever you add or change any code, run:
```bash
dart run tool/verify.dart
```

This ensures:
1. `dart format` succeeds without changes
2. `dart analyze --fatal-infos` returns 0 issues with strict typing
3. `dart test` passes 100% of tests

## Definition of Done (Task Checklist)
All AI agents operating in this workspace must follow the mandatory 5-phase Definition of Done:
1. **Spec & Edge Cases**: Formulate failure modes before coding.
2. **Test-First**: Write unit/fixture tests in `test/`.
3. **Implementation**: Enforce strict types and safe guards.
4. **Automated Verification**: Run `dart run tool/verify.dart` and pass with code 0.
5. **Self-Audit**:
   - [ ] Are all public APIs cleanly documented?
   - [ ] Did `dart run tool/verify.dart` exit with code 0?
   - [ ] Were temporary artifacts or scratch files cleaned up?

## Mandatory Code-Simplification Contract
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
