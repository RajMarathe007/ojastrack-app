import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

const _portName = 'ojastrack.alerts';

/// Calls [onChange] whenever an alert button changed data in the
/// background. Returns a function that stops listening.
void Function() listenForAlertChanges(void Function() onChange) {
  final port = ReceivePort();
  IsolateNameServer.removePortNameMapping(_portName);
  IsolateNameServer.registerPortWithName(port.sendPort, _portName);
  port.listen((_) => onChange());
  return () {
    IsolateNameServer.removePortNameMapping(_portName);
    port.close();
  };
}

/// Tells the open app, if there is one, that data changed.
void tellAppAlertsChanged() => IsolateNameServer.lookupPortByName(_portName)?.send('changed');
