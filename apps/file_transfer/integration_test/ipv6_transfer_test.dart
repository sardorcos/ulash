import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/controller_integration_test.dart' show verifyRealTransfer;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('IPv6 HTTPS pairing, consent and file transfer on iOS', (
    _,
  ) async {
    await verifyRealTransfer(InternetAddress.loopbackIPv6);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
