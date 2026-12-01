import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:roundtable/config.dart';

void main() {
  test('appBuild matches the build number in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final build = RegExp(r'^version:\s*[\d.]+\+(\d+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appBuild, int.parse(build!), reason: 'Bump appBuild in lib/config.dart together with pubspec.yaml');
  });
}
