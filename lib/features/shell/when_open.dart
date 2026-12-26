import 'package:material_ui/material_ui.dart';

import '../lock/lock_service.dart';

/// Holds something to open until the app is in front and unlocked, then
/// opens it after the next frame.
///
/// A quick-panel tile, an app shortcut or a widget can open the app to do
/// something at once (say something, log a meal). The microphone mustn't
/// start behind the lock screen, nor while the app is still on its way back.
class WhenOpen {
  WhenOpen() {
    _life = AppLifecycleListener(onResume: _try);
  }

  late final AppLifecycleListener _life;
  LockService? _lock;
  VoidCallback? _waiting;

  /// The app lock to wait for; null where there is none.
  set lock(LockService? lock) {
    if (lock == _lock) return;
    _lock?.removeListener(_try);
    _lock = lock?..addListener(_try);
  }

  /// Whether something is waiting to open.
  bool get waiting => _waiting != null;

  /// Opens [open] once the app is in front and unlocked. A newer one
  /// replaces one still waiting.
  void run(VoidCallback open) {
    _waiting = open;
    _try();
  }

  void _try() {
    final open = _waiting;
    if (open == null) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if ((_lock?.locked ?? false) || (life != null && life != AppLifecycleState.resumed)) return;
    _waiting = null;
    // After this frame: the lock may say it opened while it is being drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() {
    _waiting = null;
    _lock?.removeListener(_try);
    _life.dispose();
  }
}
