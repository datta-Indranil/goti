import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/app_info.dart';

void main() {
  test('AppInfo matches the version in pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line, 'version: ${AppInfo.version}+${AppInfo.build}');
  });

  test('CHANGELOG has a section for this version (release notes)', () {
    final headings = File('CHANGELOG.md')
        .readAsLinesSync()
        .where((l) => l.startsWith('## '))
        .toList();
    expect(headings, isNotEmpty);
    // Newest first, and the heading the release workflow looks for.
    expect(headings.first, startsWith('## ${AppInfo.version} '));
  });

  test('the env template lists every key the app reads', () {
    final keys = (jsonDecode(
      File('env/env.example.json').readAsStringSync(),
    ) as Map<String, dynamic>).keys.toSet();
    final source = File('lib/core/config/app_config.dart').readAsStringSync();
    final read = RegExp(r"fromEnvironment\(\s*'([A-Z_]+)'")
        .allMatches(source)
        .map((m) => m.group(1)!)
        .toSet();
    expect(read, isNotEmpty);
    expect(keys, containsAll(read));
  });
}
