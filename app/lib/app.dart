import 'package:material_ui/material_ui.dart';

import 'core/theme/theme.dart';
import 'core/time/kadence_clock.dart';
import 'core/widgets/phone_preview_frame.dart';
import 'features/dev/time_preview_sheet.dart';
import 'features/shell/home_shell.dart';
import 'features/today/data/today_controller.dart';

class KadenceApp extends StatefulWidget {
  const KadenceApp({super.key});

  @override
  State<KadenceApp> createState() => _KadenceAppState();
}

class _KadenceAppState extends State<KadenceApp> {
  final _clock = KadenceClock();
  final _today = TodayController();

  @override
  void initState() {
    super.initState();
    // Chrome preview: open at a given time with ?time=18:20 (debug builds only).
    final time = Uri.base.queryParameters['time']?.split(':');
    if (kShowTimePreview && time != null && time.length == 2) {
      final h = int.tryParse(time[0]), m = int.tryParse(time[1]);
      if (h != null && m != null) _clock.previewAt((h * 60 + m).clamp(0, 1439));
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _today.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClockScope(
        clock: _clock,
        child: TodayScope(
          controller: _today,
          // The theme follows the time of day and blends between phases.
          child: ValueListenableBuilder(
            valueListenable: _clock.phase,
            builder: (context, phase, _) => MaterialApp(
              title: 'Kadence',
              debugShowCheckedModeBanner: false,
              theme: kadenceTheme(phase),
              themeAnimationDuration: const Duration(milliseconds: 1200),
              themeAnimationCurve: Curves.easeInOut,
              builder: (context, child) => PhonePreviewFrame(child: child!),
              home: const HomeShell(),
            ),
          ),
        ),
      );
}
