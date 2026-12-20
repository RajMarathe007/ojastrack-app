import 'package:material_ui/material_ui.dart';

import 'core/theme/theme.dart';
import 'core/time/kadence_clock.dart';
import 'core/widgets/ambient_background.dart';
import 'core/widgets/phone_preview_frame.dart';
import 'data/db/database.dart';
import 'features/dev/time_preview_sheet.dart';
import 'features/profile/onboarding_screen.dart';
import 'features/profile/profile_inputs.dart';
import 'features/shell/home_shell.dart';
import 'features/today/data/today_controller.dart';
import 'state/app_state.dart';

class KadenceApp extends StatefulWidget {
  const KadenceApp({super.key, this.database});

  /// Injected in tests; the real app opens the on-device database.
  final KadenceDatabase? database;

  @override
  State<KadenceApp> createState() => _KadenceAppState();
}

class _KadenceAppState extends State<KadenceApp> {
  final _clock = KadenceClock();
  final _today = TodayController();
  late final _app = AppState(widget.database ?? KadenceDatabase());
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // Living Sky follows the saved city.
    _app.addListener(() => _clock.setPlace(_app.settings.place));
    applyDevUrlParams(_app, _clock, _navigator);
  }

  @override
  void dispose() {
    _clock.dispose();
    _today.dispose();
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClockScope(
        clock: _clock,
        child: AppScope(
          state: _app,
          child: TodayScope(
            controller: _today,
            child: ListenableBuilder(
              listenable: _app,
              // The theme follows the sun (or the chosen pack) and blends between looks.
              builder: (context, _) => ValueListenableBuilder(
                valueListenable: _clock.phase,
                builder: (context, phase, _) => MaterialApp(
                  navigatorKey: _navigator,
                  title: 'Kadence',
                  debugShowCheckedModeBanner: false,
                  theme: kadenceTheme(_app.settings.pack, phase),
                  themeAnimationDuration: const Duration(milliseconds: 1200),
                  themeAnimationCurve: Curves.easeInOut,
                  builder: (context, child) => PhonePreviewFrame(child: child!),
                  home: const _Root(),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Splash while the database opens, then onboarding or the app.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.watch(context);
    final Widget child = !app.loaded
        ? const _Splash()
        : app.needsOnboarding
            ? const OnboardingScreen()
            : const HomeShell();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 700),
      switchInCurve: Curves.easeOutCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(anim), child: child),
      ),
      child: KeyedSubtree(key: ValueKey(child.runtimeType), child: child),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackground(child: Center(child: KadenceLogo(size: 110))),
      );
}
