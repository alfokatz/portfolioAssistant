import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:portfolio_assistant/config/legal/legal_links.dart';

void main() {
  test('the Google Play listing is the one of the published app', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final id = RegExp(r'applicationId = "([^"]+)"').firstMatch(gradle)!.group(1);
    expect(StoreLinks.androidPackage, id);
  });
}
