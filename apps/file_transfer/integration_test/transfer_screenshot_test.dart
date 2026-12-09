import 'dart:io';

import 'package:file_transfer/main.dart' as ulash;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const shouldCapture = bool.fromEnvironment('ULASH_CAPTURE_TRANSFER');
  testWidgets(
    'Capture the Transfer screen after completing onboarding',
    (tester) async {
      ulash.main();
      final skip = find.byKey(const Key('onboarding-skip'));
      await waitForWidget(tester, skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();

      final next = find.byKey(const Key('onboarding-next'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await waitForWidget(tester, find.byKey(const Key('choose-files')));
      await tester.pump(const Duration(seconds: 1));

      final temporary = Directory.systemTemp.path;
      final ready = File('$temporary/ulash-transfer-screen-ready');
      final captured = File('$temporary/ulash-transfer-screen-captured');
      await ready.writeAsString('Transfer screen', flush: true);
      for (var attempt = 0; attempt < 120; attempt++) {
        if (await captured.exists()) return;
        await tester.pump(const Duration(seconds: 1));
      }
      fail('The simulator did not acknowledge the screenshot.');
    },
    skip: !shouldCapture,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

Future<void> waitForWidget(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 60; attempt++) {
    await tester.pump(const Duration(milliseconds: 500));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsWidgets);
}
