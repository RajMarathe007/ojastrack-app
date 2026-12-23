import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

const _portName = 'ojastrack.alerts';

/// Hears when an alert button changed data in the background.
class AlertChanges {
  /// Calls [onChange] for every change from now on.
  AlertChanges(void Function() onChange) {
    _port.listen((_) => onChange());
    claim();
  }

  final _port = ReceivePort();

  /// Makes this app the one that is told. Another copy of the app, started
  /// and closed again by another app, can leave the name pointing to its
  /// closed port: claiming again when the app comes back fixes that.
  void claim() {
    if (IsolateNameServer.lookupPortByName(_portName) == _port.sendPort) return;
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(_port.sendPort, _portName);
  }

  /// Stops listening.
  void stop() {
    if (IsolateNameServer.lookupPortByName(_portName) == _port.sendPort) {
      IsolateNameServer.removePortNameMapping(_portName);
    }
    _port.close();
  }
}

/// Tells the open app, if there is one, that data changed.
void tellAppAlertsChanged() => IsolateNameServer.lookupPortByName(_portName)?.send('changed');
