import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/health_stats.dart';
import '../../state/app_state.dart';
import '../lock/lock_service.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import 'health_look.dart';
import 'health_service.dart';
import 'health_source.dart';

/// "On" or "Off", for the Samsung Health row in Settings.
String healthStatusLabel(HealthService? health) => health != null && health.on ? 'On' : 'Off';

/// Samsung Health through Health Connect: whether it's connected and when
/// it was last read, what it reads and why, the goals for steps and sleep,
/// how to set up Samsung Health, and the way out. Every change saves at once.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const HealthScreen(),
        transitionsBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved),
              child: child,
            ),
          );
        },
      );

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  @override
  void initState() {
    super.initState();
    // Access may have changed in Health Connect since the app last looked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) HealthScope.of(context).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    final profile = AppScope.watch(context).profile;
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    final ready = h.availability == HealthAvailability.ready;
    bool? allowed(bool Function(HealthAccess a) of) => h.on && h.accessChecked ? of(h.access) : null;

    final sections = <Widget>[
      Row(
        children: [
          Semantics(
            button: true,
            label: 'Back',
            child: GlassCard(
              radius: 22,
              padding: const EdgeInsets.all(11),
              onTap: () => Navigator.pop(context),
              child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Samsung Health',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      const _ConnectionCard(),
      _Group('What it reads', [
        _ReadRow(
          icon: healthIcon(HealthMetric.steps),
          color: healthAccent(HealthMetric.steps),
          title: 'Steps',
          why: 'Your total for each day, counted once even when your phone and watch both count them. '
              'For the Steps card, its goal and streak.',
          allowed: allowed((a) => a.steps),
        ),
        _ReadRow(
          icon: healthIcon(HealthMetric.sleep),
          color: healthAccent(HealthMetric.sleep),
          title: 'Sleep',
          why: 'When you fell asleep and woke up, and the time asleep. Last night counts for today.',
          allowed: allowed((a) => a.sleep),
        ),
        _ReadRow(
          icon: Icons.monitor_weight_rounded,
          color: KColors.routine,
          title: 'Weight',
          why: 'New weigh-ins join your weight log. A weight you type in yourself always wins on its day.',
          allowed: allowed((a) => a.weight),
        ),
        const _Note(
          'Read only: OjasTrack never writes to Samsung Health or Health Connect. '
          'Steps and sleep keep their own goals and streaks and don’t count in your Day Score.',
        ),
      ]),
      _Group('Goals', [
        _GoalRow(
          icon: healthIcon(HealthMetric.steps),
          color: healthAccent(HealthMetric.steps),
          title: 'Steps',
          note: 'Days that reach it join your streak',
          value: '${fmtInt(h.stepsGoal)} a day',
          onTap: () => _stepsGoalSheet(context),
        ),
        _GoalRow(
          icon: healthIcon(HealthMetric.sleep),
          color: healthAccent(HealthMetric.sleep),
          title: 'Sleep',
          note: h.sleepGoalFromProfile && profile != null
              ? 'From your sleep times, ${fmtMinutes(profile.sleepMin)} to ${fmtMinutes(profile.wakeMin)}'
              : 'Set by you',
          value: '${fmtMins(h.sleepGoalMin)} a night',
          onTap: () => _sleepGoalSheet(context),
        ),
      ]),
      _Group('Set up Samsung Health', const [
        _SetupStep(1, 'In Samsung Health, tap ⋮ at the top, then Settings › Health Connect.'),
        _SetupStep(2, 'Let Samsung Health share steps, sleep and weight with Health Connect.'),
        _SetupStep(3, 'Come back here, tap Connect and allow Steps, Sleep and Weight.'),
        _Note(
          'A Galaxy Watch syncs to Samsung Health first, so new steps and sleep can take a few minutes '
          'to reach OjasTrack. It reads again each time you open the app.',
        ),
      ]),
      GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconBubble(icon: Icons.lock_rounded, color: KColors.success, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'What OjasTrack reads is kept like the rest of your data: on this phone, and in your own '
                'backups and sync if you use them. It’s never sent to Samsung, Google or anyone else.',
                style: context.text.bodySmall?.copyWith(color: k.ink),
              ),
            ),
          ],
        ),
      ),
      // Disconnect stays within reach even when Health Connect has gone.
      if (ready || h.on)
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (ready)
              PillButton(
                label: 'Open Health Connect',
                icon: Icons.open_in_new_rounded,
                color: KColors.focus,
                onTap: () => _openHealthConnect(context),
              ),
            if (h.on)
              PillButton(
                label: 'Disconnect',
                icon: Icons.link_off_rounded,
                color: KColors.danger,
                onTap: () => confirmDisconnect(context),
              ),
          ],
        ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
          children: [
            for (final (i, w) in sections.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: StaggeredEntrance(index: i, child: w),
              ),
          ],
        ),
      ),
    );
  }
}

/// Whether Samsung Health is connected, when it was last read and what to
/// do next: connect, install Health Connect, read now or reconnect.
class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard();

  @override
  Widget build(BuildContext context) {
    final h = HealthScope.watch(context);
    final clock = ClockScope.of(context);
    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, _, _) {
        final k = context.k;
        final a = h.availability;
        final last = h.lastRead;
        final lastText = last == null ? 'Not read yet.' : 'Last read ${readAgo(last, clock.now)}.';
        final lost = h.on && h.accessChecked && !h.access.any;
        final (icon, color, title, body) = switch (a) {
          null => (Icons.monitor_heart_rounded, KColors.success, 'Samsung Health', 'Looking for Health Connect…'),
          HealthAvailability.unsupported => (
              Icons.phonelink_off_rounded,
              KColors.focus,
              kIsWeb ? 'In the phone app' : 'Not on this phone',
              kIsWeb
                  ? 'Samsung Health connects in OjasTrack on your phone, through Health Connect.'
                  : 'Samsung Health shares through Health Connect, which this phone doesn’t have.',
            ),
          HealthAvailability.needsInstall => (
              Icons.system_update_rounded,
              KColors.protein,
              'Health Connect needed',
              'Samsung Health shares through Health Connect. Install or update it from the Play Store, '
                  'then come back and connect.',
            ),
          HealthAvailability.ready when !h.on => (
              Icons.monitor_heart_rounded,
              KColors.success,
              'Not connected',
              'Connect to bring in your steps, sleep and weight from Samsung Health.',
            ),
          HealthAvailability.ready when h.reading => (
              Icons.monitor_heart_rounded,
              KColors.success,
              'Reading…',
              lastText,
            ),
          HealthAvailability.ready when h.error != null => (
              Icons.sync_problem_rounded,
              KColors.protein,
              lost ? 'Access removed' : 'Connected',
              h.error!,
            ),
          HealthAvailability.ready => (
              Icons.monitor_heart_rounded,
              KColors.success,
              'Connected',
              '$lastText It reads again when you open the app.',
            ),
        };
        final actions = <Widget>[
          if (a == HealthAvailability.needsInstall)
            PillButton(
              label: 'Open Play Store',
              icon: Icons.system_update_rounded,
              color: KColors.protein,
              filled: true,
              onTap: () => LockScope.suspendForLaunch(context, h.installHealthConnect()),
            ),
          if (a == HealthAvailability.ready && (!h.on || lost))
            PillButton(
              label: h.on ? 'Reconnect' : 'Connect',
              icon: Icons.add_link_rounded,
              color: KColors.success,
              filled: true,
              onTap: () => connectHealth(context),
            ),
          if (a == HealthAvailability.ready && h.on && !lost)
            PillButton(
              label: 'Read now',
              icon: Icons.refresh_rounded,
              color: KColors.success,
              onTap: () {
                if (!h.reading) _readNow(context);
              },
            ),
        ];
        return GlassCard(
          tint: color,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconBubble(icon: icon, color: color, size: 52),
                      if (h.reading) Positioned(right: -6, top: -6, child: PulsingDot(color: color, size: 8)),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        healthLabel(context, 'CONNECTION'),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(body, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
              if (h.source.isDemo) ...[
                const SizedBox(height: 6),
                Text(
                  'Sample data in this preview.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted, fontStyle: FontStyle.italic),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: healthLabel(context, title.toUpperCase()),
          ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Text(text, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
      );
}

/// Something read, why, and (once known) whether Health Connect allows it.
class _ReadRow extends StatelessWidget {
  const _ReadRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.why,
    required this.allowed,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String why;

  /// Null while off or not yet asked.
  final bool? allowed;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final ok = allowed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBubble(icon: icon, color: color, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(title, style: context.text.titleSmall)),
                    if (ok != null) ...[
                      const SizedBox(width: 8),
                      _Allowed(ok),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(why, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Allowed extends StatelessWidget {
  const _Allowed(this.allowed);

  final bool allowed;

  @override
  Widget build(BuildContext context) {
    final color = allowed ? KColors.success : KColors.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(allowed ? Icons.check_rounded : Icons.block_rounded, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            allowed ? 'Allowed' : 'Not allowed',
            style: context.text.labelSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.note,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String note;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            IconBubble(icon: icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleSmall),
                  Text(note, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Icon(Icons.chevron_right_rounded, color: k.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// A numbered step of the setup. A "⋮" in [text] shows as the three-dot
/// menu icon, which the app's font has no character for.
class _SetupStep extends StatelessWidget {
  const _SetupStep(this.n, this.text);

  final int n;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium;
    final parts = text.split('⋮');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: KColors.success.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Text('$n', style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text.rich(
                TextSpan(children: [
                  for (final (i, part) in parts.indexed) ...[
                    if (i > 0)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          Icons.more_vert_rounded,
                          size: (style?.fontSize ?? 14) * 1.25,
                          color: context.k.ink,
                          semanticLabel: 'the three dots',
                        ),
                      ),
                    TextSpan(text: part),
                  ],
                ]),
                style: style,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Flows shared by Today and this screen ----

/// Connects Samsung Health from a button: Health Connect asks what OjasTrack
/// may read, the last 30 days are read, and a message says how it went.
Future<HealthConnectResult> connectHealth(BuildContext context) async {
  final h = HealthScope.of(context);
  // The card that asked goes away once connected; the navigator stays.
  final host = Navigator.of(context).context;
  HapticFeedback.mediumImpact();
  final result = await LockScope.suspendWhile(context, h.connect());
  if (!host.mounted) return result;
  switch (result) {
    case HealthConnectResult.connected:
      final a = h.access;
      final missing = [if (!a.steps) 'steps', if (!a.sleep) 'sleep', if (!a.weight) 'weight'];
      if (h.error case final e?) {
        showKSnack(host, e, icon: Icons.sync_problem_rounded);
      } else if (missing.isNotEmpty) {
        showKSnack(
          host,
          'Connected without ${missing.join(' or ')}. Allow ${missing.length == 1 ? 'it' : 'them'} '
          'in Health Connect any time.',
          icon: Icons.check_circle_rounded,
          actionLabel: 'Open',
          onAction: () => LockScope.suspendForLaunch(host, h.openHealthConnect()),
        );
      } else {
        showKSnack(host, 'Samsung Health connected', icon: Icons.check_circle_rounded);
      }
    case HealthConnectResult.needsInstall:
      await _messageSheet(
        host,
        icon: Icons.system_update_rounded,
        color: KColors.protein,
        title: 'Health Connect needed',
        body: 'Samsung Health shares steps, sleep and weight through Health Connect. Install or update it '
            'from the Play Store, then tap Connect again.',
        action: 'Open Play Store',
        onAction: () => LockScope.suspendForLaunch(host, h.installHealthConnect()),
      );
    case HealthConnectResult.unsupported:
      showKSnack(
        host,
        kIsWeb ? 'Samsung Health connects in the phone app' : 'Health Connect isn’t available on this phone',
        icon: Icons.phonelink_off_rounded,
      );
    case HealthConnectResult.denied:
      await _messageSheet(
        host,
        icon: Icons.block_rounded,
        color: KColors.danger,
        title: 'Nothing was allowed',
        body: 'OjasTrack reads only what you allow. If no request appeared, the phone may be holding it back '
            'after an earlier no: open Health Connect, then App permissions › OjasTrack, and allow Steps, '
            'Sleep and Weight there.',
        action: 'Open Health Connect',
        actionColor: KColors.focus,
        onAction: () => _openHealthConnect(host),
      );
  }
  return result;
}

/// Asks first, then stops reading Samsung Health. What was read stays; how
/// to remove OjasTrack's access in Health Connect too is explained, with a
/// way there.
Future<void> confirmDisconnect(BuildContext context) async {
  final h = HealthScope.of(context);
  // The message and its Open button outlast this screen; the navigator stays.
  final host = Navigator.of(context).context;
  final yes = await showGlassSheet<bool>(
    context,
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Disconnect Samsung Health?', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'OjasTrack stops reading. The steps, sleep and weigh-ins it has read stay here.',
            style: context.text.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text(
            'Health Connect still lets OjasTrack read until you remove that too: in Health Connect, open '
            'App permissions › OjasTrack and turn everything off.',
            style: context.text.bodySmall?.copyWith(color: context.k.inkMuted),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              const SizedBox(width: 8),
              PillButton(
                label: 'Disconnect',
                icon: Icons.link_off_rounded,
                color: KColors.danger,
                filled: true,
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  if (yes != true || !host.mounted) return;
  HapticFeedback.mediumImpact();
  await h.disconnect();
  if (!host.mounted) return;
  showKSnack(
    host,
    'Disconnected. Remove OjasTrack in Health Connect too?',
    icon: Icons.link_off_rounded,
    actionLabel: 'Open',
    onAction: () => _openHealthConnect(host),
  );
}

Future<void> _readNow(BuildContext context) async {
  final h = HealthScope.of(context);
  HapticFeedback.selectionClick();
  await h.sync(force: true);
  if (!context.mounted) return;
  final e = h.error;
  showKSnack(context, e ?? 'Read just now', icon: e == null ? Icons.check_circle_rounded : Icons.sync_problem_rounded);
}

Future<void> _openHealthConnect(BuildContext context) async {
  final h = HealthScope.of(context);
  if (await LockScope.suspendForLaunch(context, h.openHealthConnect()) || !context.mounted) return;
  showKSnack(
    context,
    h.source.isDemo
        ? 'Health Connect opens on the phone'
        : 'Couldn’t open Health Connect. Search for it in your phone’s Settings.',
    icon: Icons.open_in_new_rounded,
  );
}

/// Why connecting stopped and the one thing to do about it; [color] marks
/// the icon, and [actionColor] (else [color]) the button.
Future<void> _messageSheet(
  BuildContext context, {
  required IconData icon,
  required Color color,
  required String title,
  required String body,
  required String action,
  required VoidCallback onAction,
  Color? actionColor,
}) =>
    showGlassSheet<void>(
      context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Row(
              children: [
                IconBubble(icon: icon, color: color, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(body, style: context.text.bodyMedium),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Not now')),
                const SizedBox(width: 8),
                PillButton(
                  label: action,
                  color: actionColor ?? color,
                  filled: true,
                  onTap: () {
                    Navigator.pop(context);
                    onAction();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );

// ---- Goals ----

Future<void> _stepsGoalSheet(BuildContext context) => showGlassSheet<void>(
      context,
      builder: (context) {
        final h = HealthScope.watch(context);
        final goal = h.stepsGoal;
        const color = KColors.success;
        return _GoalSheet(
          title: 'Steps goal',
          note: 'A day joins your streak once its steps reach this.',
          value: fmtInt(goal),
          unit: 'steps a day',
          color: color,
          onLess: goal > minStepsGoal ? () => h.setStepsGoal(goal - 500) : null,
          onMore: goal < maxStepsGoal ? () => h.setStepsGoal(goal + 500) : null,
          choices: PillChoice<int>(
            options: const [5000, 6000, 7000, 8000, 10000, 12000],
            selected: goal,
            label: fmtInt,
            color: color,
            onSelected: h.setStepsGoal,
          ),
        );
      },
    );

Future<void> _sleepGoalSheet(BuildContext context) => showGlassSheet<void>(
      context,
      builder: (context) {
        final h = HealthScope.watch(context);
        final p = AppScope.watch(context).profile;
        final goal = h.sleepGoalMin;
        final follows = h.sleepGoalFromProfile;
        const color = KColors.focus;
        return _GoalSheet(
          title: 'Sleep goal',
          note: 'A night joins your streak once your time asleep reaches this. Awake time doesn’t count.',
          value: fmtMins(goal),
          unit: 'asleep a night',
          color: color,
          onLess: goal > minSleepGoalMin ? () => h.setSleepGoal(goal - 15) : null,
          onMore: goal < maxSleepGoalMin ? () => h.setSleepGoal(goal + 15) : null,
          choices: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PillChoice<int>(
                options: const [360, 390, 420, 450, 480, 510, 540],
                selected: follows ? -1 : goal,
                label: fmtMins,
                color: color,
                onSelected: h.setSleepGoal,
              ),
              const SizedBox(height: 12),
              PillButton(
                label: p == null
                    ? 'Follow my sleep times'
                    : 'Follow my sleep times: ${fmtMins(profileSleepGoal(p.sleepMin, p.wakeMin))}',
                icon: follows ? Icons.check_rounded : Icons.bedtime_rounded,
                color: color,
                filled: follows,
                onTap: () {
                  HapticFeedback.selectionClick();
                  h.setSleepGoal(null);
                },
              ),
            ],
          ),
        );
      },
    );

class _GoalSheet extends StatelessWidget {
  const _GoalSheet({
    required this.title,
    required this.note,
    required this.value,
    required this.unit,
    required this.color,
    required this.onLess,
    required this.onMore,
    required this.choices,
  });

  final String title;
  final String note;
  final String value;
  final String unit;
  final Color color;
  final VoidCallback? onLess;
  final VoidCallback? onMore;
  final Widget choices;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(note, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
            const SizedBox(height: 18),
            Row(
              children: [
                _RoundButton(icon: Icons.remove_rounded, label: 'Less', color: color, onTap: onLess),
                Expanded(
                  child: Column(
                    children: [
                      Text(value, style: numberStyle(context, 34)),
                      Text(unit, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                    ],
                  ),
                ),
                _RoundButton(icon: Icons.add_rounded, label: 'More', color: color, onTap: onMore),
              ],
            ),
            const SizedBox(height: 18),
            choices,
          ],
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    return Tooltip(
      message: label,
      child: Material(
        color: color.withValues(alpha: tap == null ? 0.07 : 0.18),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: tap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  tap();
                },
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: tap == null ? context.k.inkMuted : context.k.ink),
          ),
        ),
      ),
    );
  }
}
