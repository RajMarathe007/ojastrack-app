import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/app_version.dart';

void main() {
  test('kAppVersion matches the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([0-9.]+)\+(\d+)\s*$', multiLine: true).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml needs a version like 1.2.3+4');
    expect(match!.group(1), kAppVersion);
  });
}
