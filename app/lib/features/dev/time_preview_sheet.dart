import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../domain/profile_enums.dart';
import '../../domain/settings.dart';
import '../../state/app_state.dart';
import '../profile/profile_settings_screen.dart';

import '../../core/format.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/kadence_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';

/// The time-preview tool is for development only; release builds hide it.
const kShowTimePreview = !kReleaseMode;

/// Debug-only URL parameters for the Chrome preview:
/// `?time=18:20` preview a time, `?demo=1` create a sample profile,
/// `?pack=aurora` pick a theme, `?open=settings` open Profile & Settings.
/// Onboarding also reads `?step=3`.
void applyDevUrlParams(
  AppState app,
  KadenceClock clock,
  GlobalKey<NavigatorState> navigator,
) {
  if (!kShowTimePreview) return;
  final q = Uri.base.queryParameters;
  final time = q['time']?.split(':');
  if (time != null && time.length == 2) {
    final h = int.tryParse(time[0]), m = int.tryParse(time[1]);
    if (h != null && m != null) clock.previewAt((h * 60 + m).clamp(0, 1439));
  }

  var done = false;
  Future<void> onLoaded() async {
    if (done || !app.loaded) return;
    done = true;
    app.removeListener(onLoaded);
    if (q['demo'] == '1' && app.needsOnboarding) {
      await app.createProfile(ProfilesCompanion.insert(
        name: 'Raj',
        weightKg: 72,
        heightCm: const Value(175),
        birthYear: Value(DateTime.now().year - 29),
        sex: const Value(Sex.male),
        goal: Goal.buildMuscle,
        activityLevel: ActivityLevel.moderate,
      ));
    }
    final pack = ThemePack.values.where((p) => p.name == q['pack']).firstOrNull;
    if (pack != null) await app.setThemePack(pack);
    if (q['open'] == 'settings') {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      navigator.currentState?.push(ProfileSettingsScreen.route());
    }
  }

  app.addListener(onLoaded);
}

void showTimePreviewSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      builder: (_) => const _TimePreviewSheet(),
    );

class _TimePreviewSheet extends StatefulWidget {
  const _TimePreviewSheet();

  @override
  State<_TimePreviewSheet> createState() => _TimePreviewSheetState();
}

class _TimePreviewSheetState extends State<_TimePreviewSheet> {
  static const _maxMinute = 1425.0; // 11:45 PM, so the slider steps by 15 min.
  static const _presets = [
    ('Dawn', 400),
    ('Morning', 615),
    ('Afternoon', 905),
    ('Dusk', 1085),
    ('Night', 1335),
  ];

  late double _minute;

  @override
  void initState() {
    super.initState();
    final now = ClockScope.of(context).now;
    _minute = (now.hour * 60 + now.minute).toDouble().clamp(0, _maxMinute);
  }

  void _set(int minute) {
    setState(() => _minute = minute.toDouble());
    ClockScope.of(context).previewAt(minute);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final m = _minute.round();
    final clock = ClockScope.of(context);
    final real = DateTime.now();
    final phase = clock.phaseAt(DateTime(real.year, real.month, real.day, m ~/ 60, m % 60));
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: GlassCard(
        radius: 28,
        blur: 28,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('Preview time of day',
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('See how Kadence adapts through the day. Debug builds only.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(phase.icon, color: k.glow),
                const SizedBox(width: 8),
                Text(phase.label, style: context.text.titleMedium),
                const Spacer(),
                Text(fmtMinutes(m), style: numberStyle(context, 26)),
              ],
            ),
            Slider(
              value: _minute,
              max: _maxMinute,
              divisions: 95,
              onChanged: (v) => _set(v.round()),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, minute) in _presets)
                  PillButton(label: label, color: k.glow, onTap: () => _set(minute)),
                PillButton(
                  label: 'Back to live',
                  icon: Icons.restart_alt_rounded,
                  color: k.glow,
                  filled: true,
                  onTap: () {
                    ClockScope.of(context).resetPreview();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
