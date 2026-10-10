import 'dart:io';
import 'package:path/path.dart' as path;

/// Test helper providing isolated temporary directories for file system operations.
class TestFixture {
  late Directory tempDir;

  Future<void> init() async {
    tempDir = await Directory.systemTemp.createTemp('smartpub_test_');
  }

  Future<void> dispose() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }

  /// Create a file with relative [filePath] and [content] inside the test directory.
  File createFile(String filePath, String content) {
    final fullPath = path.join(tempDir.path, filePath);
    final file = File(fullPath);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return file;
  }

  /// Create a sample pubspec.yaml file inside the fixture.
  File createPubspec({
    String name = 'sample_app',
    Map<String, String> dependencies = const <String, String>{},
    Map<String, String> devDependencies = const <String, String>{},
  }) {
    final buffer = StringBuffer()
      ..writeln('name: $name')
      ..writeln('environment:')
      ..writeln("  sdk: '>=3.0.0 <4.0.0'")
      ..writeln()
      ..writeln('dependencies:');

    if (dependencies.isEmpty) {
      buffer.writeln('  # none');
    } else {
      dependencies.forEach((String key, String val) {
        buffer.writeln('  $key: $val');
      });
    }

    buffer
      ..writeln()
      ..writeln('dev_dependencies:');
    if (devDependencies.isEmpty) {
      buffer.writeln('  # none');
    } else {
      devDependencies.forEach((String key, String val) {
        buffer.writeln('  $key: $val');
      });
    }

    return createFile('pubspec.yaml', buffer.toString());
  }
}
