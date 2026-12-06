import 'dart:io';

/// SmartPub AI Agent Quality Verification Runner
///
/// Runs the entire 3-tier quality gate:
/// 1. Code formatting check (dart format)
/// 2. Strict static analysis (dart analyze --fatal-infos)
/// 3. Automated test suite (dart test)
void main(List<String> args) async {
  final stopwatch = Stopwatch()..start();
  print('🛡️  SmartPub Agent Quality Verification Gate');
  print('============================================\n');

  final steps = <_VerificationStep>[
    _VerificationStep(
      name: 'Format Check',
      command: 'dart',
      args: <String>['format', '--output=none', '--set-exit-if-changed', '.'],
      fixHint: 'Run `dart format .` to fix formatting issues.',
    ),
    _VerificationStep(
      name: 'Static Analysis',
      command: 'dart',
      args: <String>['analyze', '--fatal-infos'],
      fixHint: 'Resolve all warnings and infos reported by dart analyze.',
    ),
    _VerificationStep(
      name: 'Automated Tests',
      command: 'dart',
      args: <String>['test', '--concurrency=1'],
      fixHint: 'Fix failing unit and integration tests or write missing tests.',
    ),
  ];

  for (var i = 0; i < steps.length; i++) {
    final step = steps[i];
    stdout.write('[${i + 1}/${steps.length}] Running ${step.name}... ');

    final result = await Process.run(step.command, step.args);

    if (result.exitCode == 0) {
      print('✅ PASSED');
    } else {
      print('❌ FAILED\n');
      print('--- Output ---');
      if (result.stdout.toString().isNotEmpty) {
        print(result.stdout);
      }
      if (result.stderr.toString().isNotEmpty) {
        print(result.stderr);
      }
      print('--------------');
      print('💡 Hint: ${step.fixHint}\n');
      exit(result.exitCode);
    }
  }

  stopwatch.stop();
  final elapsed = (stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(2);
  print('\n🎉 All Quality Gates Passed in ${elapsed}s!');
  print('✨ The feature satisfies expert Flutter and Dart standards.');
}

class _VerificationStep {
  const _VerificationStep({
    required this.name,
    required this.command,
    required this.args,
    required this.fixHint,
  });

  final String name;
  final String command;
  final List<String> args;
  final String fixHint;
}
