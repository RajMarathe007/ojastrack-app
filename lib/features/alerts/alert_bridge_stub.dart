/// Hears when an alert button changed data in the background: never, in
/// the browser.
class AlertChanges {
  AlertChanges(void Function() onChange);

  void claim() {}

  void stop() {}
}

void tellAppAlertsChanged() {}
