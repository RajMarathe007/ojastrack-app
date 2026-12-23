import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/features/alerts/alert_bridge.dart';

Future<void> delivered() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  test('the app hears alert buttons again after another copy of it took the name', () async {
    var heard = 0;
    final app = AlertChanges(() => heard++);
    addTearDown(app.stop);
    tellAppAlertsChanged();
    await delivered();
    expect(heard, 1);

    // Another copy of the app registers its own port, then dies without
    // letting go of the name.
    final other = ReceivePort();
    IsolateNameServer.removePortNameMapping('ojastrack.alerts');
    IsolateNameServer.registerPortWithName(other.sendPort, 'ojastrack.alerts');
    other.close();
    tellAppAlertsChanged();
    await delivered();
    expect(heard, 1);

    // Coming back to the front claims the name again.
    app.claim();
    tellAppAlertsChanged();
    await delivered();
    expect(heard, 2);
  });
}
