import 'dart:async';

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
import '../../domain/alerts.dart';
import '../../domain/settings.dart';
import '../../domain/week_review.dart' show ReviewPrefs;
import '../../state/app_state.dart';
import '../lock/lock_service.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import 'alert_engine.dart';
import 'alert_service.dart';

/// Icon and color for each kind of alert.
(IconData, Color) alertLook(AlertKind kind) => switch (kind) {
      AlertKind.activity => (Icons.event_available_rounded, KColors.routine),
      AlertKind.water => (Icons.water_drop_rounded, KColors.water),
      AlertKind.protein => (Icons.restaurant_rounded, KColors.protein),
      AlertKind.revision => (Icons.replay_rounded, KColors.study),
      AlertKind.review => (Icons.auto_awesome_rounded, KColors.progress),
      AlertKind.focusEnd => (Icons.timer_rounded, KColors.study),
      AlertKind.breakEnd => (Icons.coffee_rounded, KColors.study),
      AlertKind.restEnd => (Icons.fitness_center_rounded, KColors.workout),
      AlertKind.interview => (Icons.work_outline_rounded, KColors.focus),
      AlertKind.test => (Icons.notifications_active_rounded, KColors.routine),
    };

/// Icon and color for each kind of alert sound.
(IconData, Color) channelLook(AlertChannel channel) => switch (channel) {
      AlertChannel.activities => (Icons.event_available_rounded, KColors.routine),
      AlertChannel.water => (Icons.water_drop_rounded, KColors.water),
      AlertChannel.protein => (Icons.restaurant_rounded, KColors.protein),
      AlertChannel.study => (Icons.replay_rounded, KColors.study),
      AlertChannel.timers => (Icons.timer_rounded, KColors.workout),
      AlertChannel.quiet => (Icons.bedtime_rounded, KColors.focus),
    };

String _lead(int m) => m == 0 ? 'At start' : m < 60 ? '$m min' : fmtMins(m);

/// What rings, when, and what is coming up. Every change saves instantly.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const AlertsScreen(),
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
  Widget build(BuildContext context) {
    final app = AppScope.watch(context);
    final alerts = AlertScope.watch(context);
    final s = app.settings;
    final p = s.alerts;
    final review = ReviewPrefs.of(s);
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);

    Future<void> set(String key, Object value) {
      HapticFeedback.selectionClick();
      return app.setAlertPref(key, value);
    }

    final options = [
      _Group('What to alert', [
        _ToggleRow(
          icon: Icons.event_available_rounded,
          color: KColors.routine,
          title: 'Activities',
          subtitle: p.leadMin == 0
              ? 'As each planned activity starts'
              : '${_lead(p.leadMin)} before each planned activity',
          value: p.activities,
          onChanged: (v) => set(AlertPrefs.keyActivities, v),
          onTap: () => _choiceSheet<int>(
            context,
            title: 'Alert before activities',
            note: 'An activity can pick its own time in its editor.',
            options: AlertPrefs.leadChoices,
            selected: (p) => p.leadMin,
            label: _lead,
            color: KColors.routine,
            onSelected: (v) => set(AlertPrefs.keyLead, v),
          ),
        ),
        _ToggleRow(
          icon: Icons.water_drop_rounded,
          color: KColors.water,
          title: 'Water',
          subtitle: 'Every ${fmtMins(p.waterEveryMin)} while you’re behind pace',
          value: p.water,
          onChanged: (v) => set(AlertPrefs.keyWater, v),
          onTap: () => _choiceSheet<int>(
            context,
            title: 'Check water every',
            note: 'Only when you’d be behind your pace. Logging a glass moves the next one.',
            options: AlertPrefs.waterEveryChoices,
            selected: (p) => p.waterEveryMin,
            label: fmtMins,
            color: KColors.water,
            onSelected: (v) => set(AlertPrefs.keyWaterEvery, v),
          ),
        ),
        _ToggleRow(
          icon: Icons.restaurant_rounded,
          color: KColors.protein,
          title: 'Protein',
          subtitle: p.proteinTimes.isEmpty
              ? 'Add a check-in time'
              : '${p.proteinTimes.map(fmtMinutes).join(' and ')} if you’re behind',
          value: p.protein,
          onChanged: (v) => set(AlertPrefs.keyProtein, v),
          onTap: () => _proteinTimesSheet(context),
        ),
        _ToggleRow(
          icon: Icons.replay_rounded,
          color: KColors.study,
          title: 'Revision',
          subtitle: '${fmtMinutes(p.revisionAtMin)} when lessons are due',
          value: p.revision,
          onChanged: (v) => set(AlertPrefs.keyRevision, v),
          onTap: () async {
            final m = await _pickTime(context, p.revisionAtMin);
            if (m != null) await set(AlertPrefs.keyRevisionAt, m);
          },
        ),
        _ToggleRow(
          icon: Icons.auto_awesome_rounded,
          color: KColors.progress,
          title: 'Weekly review',
          subtitle: 'Sundays at ${fmtMinutes(review.atMin)} until it’s done',
          value: review.on,
          onChanged: (v) => set(ReviewPrefs.keyOn, v),
          onTap: () async {
            final m = await _pickTime(context, review.atMin);
            if (m != null) await set(ReviewPrefs.keyAt, m);
          },
        ),
        _ToggleRow(
          icon: Icons.timer_rounded,
          color: KColors.workout,
          title: 'Timers',
          subtitle: 'When focus blocks, breaks and rest end',
          value: p.timers,
          onChanged: (v) => set(AlertPrefs.keyTimers, v),
        ),
      ]),
      _Group('Sounds', [
        for (final c in AlertChannel.values)
          if (p.toneFor(c) case final tone?) _SoundRow(channel: c, tone: tone),
        _Note(alerts.engine.supported
            ? 'Each kind rings with its own sound. In quiet hours, only timers make a sound.'
            : 'Each kind rings with its own sound on your phone. Tap one to hear the choices.'),
      ]),
      _Group('Quiet hours', [
        _ToggleRow(
          icon: Icons.bedtime_rounded,
          color: KColors.focus,
          title: '${fmtMinutes(s.quietStartMin)} – ${fmtMinutes(s.quietEndMin)}',
          subtitle: 'Tap to change the hours',
          value: p.quietOn,
          onChanged: (v) => set(AlertPrefs.keyQuietOn, v),
          onTap: () async {
            final start = await _pickTime(context, s.quietStartMin);
            if (start == null || !context.mounted) return;
            final end = await _pickTime(context, s.quietEndMin);
            if (end != null) await app.setQuietHours(start, end);
          },
        ),
        _Note('Activity alerts arrive without sound, water check-ins wait until morning, and timers you start always ring.'),
      ]),
      _Group('Snooze', [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: PillChoice<int>(
            options: AlertPrefs.snoozeChoices,
            selected: p.snoozeMin,
            label: (m) => '$m min',
            color: KColors.focus,
            onSelected: (m) => set(AlertPrefs.keySnooze, m),
          ),
        ),
        _Note('The Snooze button on an alert brings it back this much later.'),
      ]),
    ];

    final sections = <Widget>[
      Row(
        children: [
          GlassCard(
            radius: 22,
            padding: const EdgeInsets.all(9),
            onTap: () => Navigator.pop(context),
            child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
          ),
          const SizedBox(width: 14),
          Text('Alerts', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
      // The sound check sits with these, so it leaves no gap when all is well.
      Column(
        children: [
          const _NextAlertCard(),
          if (_AccessCard.needed(alerts)) const Padding(padding: EdgeInsets.only(top: 16), child: _AccessCard()),
          if (alerts.engine.supported) const _SoundCard(),
        ],
      ),
      _Group(null, [
        _ToggleRow(
          icon: p.on ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
          color: KColors.routine,
          title: 'Alerts',
          subtitle: p.on ? 'On for everything you pick below' : 'Off: nothing will ring',
          value: p.on,
          onChanged: (v) => set(AlertPrefs.keyOn, v),
        ),
      ]),
      AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: p.on ? 1 : 0.45,
        child: IgnorePointer(
          ignoring: !p.on,
          child: Column(
            children: [
              for (final (i, w) in options.indexed)
                Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 16), child: w),
            ],
          ),
        ),
      ),
      const _ComingUp(),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            alerts.engine.supported
                ? 'On Samsung phones, set Battery to Unrestricted for OjasTrack (Settings › Apps › OjasTrack › Battery) so alerts are never held back. '
                    'Test sends one now; In 10 s gives you time to lock the phone and see how it arrives.'
                : 'Alerts ring on your phone. This preview plans them the same way.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final (label, icon, after) in [
                ('Test', Icons.send_rounded, Duration.zero),
                ('In 10 s', Icons.lock_clock_rounded, const Duration(seconds: 10)),
              ]) ...[
                const SizedBox(width: 8),
                PillButton(
                  label: label,
                  icon: icon,
                  color: KColors.routine,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (!alerts.engine.supported) {
                      showKSnack(context, 'Test alerts work in the phone app', icon: Icons.phone_android_rounded);
                      return;
                    }
                    alerts.sendTest(after: after);
                    showKSnack(
                      context,
                      after == Duration.zero ? 'Test alert sent' : 'Test alert in 10 seconds: lock your phone now',
                      icon: Icons.notifications_active_rounded,
                    );
                  },
                ),
              ],
            ],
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

/// The next alert with a live countdown, and what the week holds.
class _NextAlertCard extends StatelessWidget {
  const _NextAlertCard();

  @override
  Widget build(BuildContext context) {
    final alerts = AlertScope.watch(context);
    final on = AppScope.watch(context).settings.alerts.on;
    final clock = ClockScope.of(context);
    final k = context.k;
    return ValueListenableBuilder(
      valueListenable: clock.minutes,
      builder: (context, now, _) {
        final coming = [for (final a in alerts.upcoming) if (a.at.isAfter(now)) a];
        final next = coming.firstOrNull;
        final (icon, color) = next == null
            ? (on ? Icons.notifications_none_rounded : Icons.notifications_off_rounded, KColors.routine)
            : alertLook(next.kind);
        final counts = <AlertKind, int>{};
        for (final a in coming) {
          counts[a.kind] = (counts[a.kind] ?? 0) + 1;
        }
        final todayCount = coming.where((a) => alertDayLabel(a.at, now) == 'Today').length;
        return GlassCard(
          tint: color,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      IconBubble(icon: icon, color: color, size: 52),
                      if (next != null) Positioned(right: -6, top: -6, child: PulsingDot(color: color, size: 8)),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('NEXT ALERT',
                            style: context.text.labelMedium?.copyWith(
                                color: k.inkMuted, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          child: Text(
                            next?.title ?? (on ? 'Nothing planned' : 'Alerts are off'),
                            key: ValueKey(next?.key),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          next == null
                              ? (on ? 'Add activities or turn on check-ins.' : 'Turn them on below.')
                              : '${alertDayLabel(next.at, now)} ${fmtTime(next.at)} · '
                                  'in ${fmtDuration(next.at.difference(now) + const Duration(seconds: 59))}',
                          style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (coming.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _Chip(icon: Icons.today_rounded, color: KColors.routine, label: '$todayCount today'),
                    for (final kind in AlertKind.values)
                      if (counts[kind] case final n?)
                        _Chip(icon: alertLook(kind).$1, color: alertLook(kind).$2, label: '$n'),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.color, required this.label});

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(label, style: context.text.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
          ],
        ),
      );
}

/// Shown when the phone holds alerts back, with the fix.
class _AccessCard extends StatelessWidget {
  const _AccessCard();

  static bool needed(AlertService a) =>
      !a.engine.supported || !a.access.notifications || !a.access.exact;

  @override
  Widget build(BuildContext context) {
    final alerts = AlertScope.watch(context);
    final a = alerts.access;
    final (icon, color, title, body, action, exact) = !alerts.engine.supported
        ? (
            Icons.phone_android_rounded,
            KColors.focus,
            'Preview',
            'Alerts ring in the phone app. Here you can still set them up and see what’s coming.',
            null,
            false,
          )
        : !a.notifications
            ? (
                Icons.notifications_off_rounded,
                KColors.danger,
                'Notifications are off',
                'OjasTrack can’t alert you until you allow notifications.',
                'Allow',
                false,
              )
            : (
                Icons.schedule_rounded,
                KColors.protein,
                'Alerts may come a few minutes late',
                'Allow exact timing so they ring on the minute.',
                'Allow',
                true,
              );
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          IconBubble(icon: icon, color: color, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text(body, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 10),
            PillButton(
              label: action,
              color: color,
              filled: true,
              onTap: () => LockScope.suspendForLaunch(context, alerts.requestAccess(exact: exact)),
            ),
          ],
        ],
      ),
    );
  }
}

/// What keeps alerts from ringing right now (silent mode, Do not disturb,
/// alert kinds muted in Android settings, quiet hours), each with its fix.
/// Hidden when nothing does.
class _SoundCard extends StatefulWidget {
  const _SoundCard();

  @override
  State<_SoundCard> createState() => _SoundCardState();
}

class _SoundCardState extends State<_SoundCard> {
  @override
  void initState() {
    super.initState();
    // The sound mode may have changed since the app last looked.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AlertScope.of(context).refreshAccess();
    });
  }

  @override
  Widget build(BuildContext context) {
    final alerts = AlertScope.watch(context);
    final s = AppScope.watch(context).settings;
    final now = ClockScope.of(context).now;
    final sound = alerts.sound;
    final quietNow = s.alerts.on && s.isQuiet(now.hour * 60 + now.minute);
    String names(List<AlertChannel> c) => c.length == 1
        ? c.single.label
        : '${c.sublist(0, c.length - 1).map((x) => x.label).join(', ')} and ${c.last.label}';
    final issues = <(IconData, Color, String, String, String?, VoidCallback?)>[
      if (sound.ringer == Ringer.silent)
        (
          Icons.volume_off_rounded,
          KColors.danger,
          'Your phone is on silent',
          'Alerts can’t ring or buzz. Turn the sound up with the volume keys; timers still ring.',
          null,
          null,
        ),
      if (sound.ringer == Ringer.vibrate)
        (
          Icons.vibration_rounded,
          KColors.protein,
          'Your phone is on vibrate',
          'Alerts buzz without a sound. Timers still ring.',
          null,
          null,
        ),
      if (sound.doNotDisturb)
        (
          Icons.do_not_disturb_on_rounded,
          KColors.danger,
          'Do not disturb is on',
          'Alerts stay silent until it’s off. Samsung’s sleep mode turns it on at night.',
          'Settings',
          () => LockScope.suspendForLaunch(context, alerts.openSettings(doNotDisturb: true)),
        ),
      if (sound.muted.isNotEmpty)
        (
          Icons.notifications_paused_rounded,
          KColors.danger,
          '${names(sound.muted)} ${sound.muted.length == 1 ? 'is' : 'are'} muted',
          'Android shows ${sound.muted.length == 1 ? 'it' : 'them'} without a sound or pop-up. Set ${sound.muted.length == 1 ? 'it' : 'them'} to Alert in settings.',
          'Fix',
          () => LockScope.suspendForLaunch(context, alerts.openSettings(channel: sound.muted.first)),
        ),
      if (quietNow)
        (
          Icons.bedtime_rounded,
          KColors.routine,
          'Quiet hours until ${fmtMinutes(s.quietEndMin)}',
          'Activity alerts arrive without sound right now and check-ins wait until morning. Timers still ring.',
          null,
          null,
        ),
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      child: issues.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 16),
              child: GlassCard(
                tint: issues.first.$2,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  children: [
                    for (final (i, (icon, color, title, body, action, onAction)) in issues.indexed) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Row(
                        children: [
                          IconBubble(icon: icon, color: color, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                Text(body, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                              ],
                            ),
                          ),
                          if (action != null) ...[
                            const SizedBox(width: 10),
                            PillButton(label: action, color: color, filled: true, onTap: onAction!),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// The next alerts, by day.
class _ComingUp extends StatelessWidget {
  const _ComingUp();

  static const _shown = 8;

  @override
  Widget build(BuildContext context) {
    final alerts = AlertScope.watch(context);
    final now = ClockScope.of(context).now;
    final k = context.k;
    final list = [for (final a in alerts.upcoming) if (a.at.isAfter(now)) a];
    final rows = <Widget>[];
    String? lastDay;
    for (final a in list.take(_shown)) {
      final day = alertDayLabel(a.at, now);
      if (day != lastDay) {
        rows.add(Padding(
          padding: EdgeInsets.fromLTRB(14, lastDay == null ? 10 : 14, 14, 2),
          child: Text(day, style: context.text.labelLarge?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w700)),
        ));
        lastDay = day;
      }
      rows.add(_AlertRow(alert: a));
    }
    return _Group('Coming up', [
      if (list.isEmpty)
        _Note(AppScope.watch(context).settings.alerts.on
            ? 'Nothing to alert yet. Add activities to your plan, or turn on check-ins.'
            : 'Alerts are off.'),
      ...rows,
      if (list.length > _shown)
        _Note('And ${list.length - _shown} more over the next ${alertDays - 1} days. The app plans again as your day changes.'),
    ]);
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({required this.alert});

  final PlannedAlert alert;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = alertLook(alert.kind);
    final k = context.k;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 74,
            child: Text(fmtTime(alert.at), style: numberStyle(context, 15)),
          ),
          IconBubble(icon: icon, color: color, size: 32),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(alert.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                Text(alert.body.split('\n').first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          if (alert.channel == AlertChannel.quiet)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Tooltip(
                message: 'Quiet hours: no sound',
                child: Icon(Icons.bedtime_rounded, size: 16, color: k.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// A kind of alert and the sound it rings with; opens the choices.
class _SoundRow extends StatelessWidget {
  const _SoundRow({required this.channel, required this.tone});

  final AlertChannel channel;
  final AlertTone tone;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = channelLook(channel);
    return InkWell(
      onTap: () => _toneSheet(context, channel),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
        child: Row(
          children: [
            IconBubble(icon: icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(channel.label, style: context.text.titleSmall),
                  Text(tone.label, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                ],
              ),
            ),
            Icon(tone.rings ? Icons.music_note_rounded : Icons.vibration_rounded, size: 18, color: color),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: context.k.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// The sounds [channel] can ring with: tap one to pick it and hear it.
Future<void> _toneSheet(BuildContext context, AlertChannel channel) {
  final alerts = AlertScope.of(context);
  return showGlassSheet<void>(context, tall: true, builder: (_) => _ToneSheet(channel: channel))
      .whenComplete(alerts.stopTone);
}

class _ToneSheet extends StatefulWidget {
  const _ToneSheet({required this.channel});

  final AlertChannel channel;

  @override
  State<_ToneSheet> createState() => _ToneSheetState();
}

class _ToneSheetState extends State<_ToneSheet> {
  AlertTone? _playing;
  Timer? _done;

  /// Why nothing may be heard, or what changed.
  String? _note;

  /// The sounds before "Use for all", while its Undo is offered.
  Map<AlertChannel, AlertTone>? _before;

  @override
  void dispose() {
    _done?.cancel();
    super.dispose();
  }

  Future<void> _play(AlertTone tone) async {
    final alerts = AlertScope.of(context);
    _done?.cancel();
    if (_playing == tone) {
      setState(() => _playing = null);
      await alerts.stopTone();
      return;
    }
    setState(() {
      _playing = tone;
      _note = null;
      _before = null;
    });
    final result = await alerts.playTone(tone, widget.channel);
    // Another tap since: that one is what shows.
    if (!mounted || _playing != tone) return;
    final phone = alerts.engine.supported;
    final timers = widget.channel == AlertChannel.timers;
    // A muted sound still plays, unheard; a held-back buzz doesn't start.
    final stopped = result == TonePlay.unavailable || (result == TonePlay.muted && !tone.rings);
    setState(() {
      _note = switch (result) {
        TonePlay.playing => null,
        TonePlay.muted => switch ((tone.rings, timers)) {
            (true, true) =>
              'Nothing will be heard right now: the alarm volume is off, or Do not disturb lets nothing through.',
            (true, false) =>
              'Nothing will be heard right now: your phone is on silent or vibrate, Do not disturb is on, or the notification volume is off.',
            (false, true) =>
              'It won’t buzz right now: your phone is on silent, or Do not disturb is set to alarms only or total silence.',
            (false, false) => 'It won’t buzz right now: your phone is on silent, or Do not disturb is on.',
          },
        TonePlay.unavailable => tone.rings
            ? (phone ? 'This sound couldn’t play. Try again in a moment.' : 'This sound couldn’t play here.')
            : (phone ? 'This phone can’t buzz.' : 'Vibrate only buzzes on the phone, with no sound.'),
      };
      if (stopped) _playing = null;
    });
    if (!stopped) {
      final ms = tone.rings ? tone.ms : widget.channel.buzzMs;
      _done = Timer(Duration(milliseconds: ms), () {
        if (mounted && _playing == tone) setState(() => _playing = null);
      });
    }
  }

  Future<void> _pick(AlertTone tone) async {
    HapticFeedback.selectionClick();
    await AppScope.read(context).setAlertPref('${AlertPrefs.keyTone}${widget.channel.name}', tone.name);
    if (!mounted) return;
    // "Use for all"'s Undo would take this pick back too: it goes.
    if (_before != null) {
      setState(() {
        _before = null;
        _note = null;
      });
    }
    if (_playing != tone) await _play(tone);
  }

  Future<void> _useForAll(AlertTone tone) async {
    HapticFeedback.mediumImpact();
    final app = AppScope.read(context);
    // Tapped again while Undo is offered: Undo still goes back to the
    // sounds from before the first tap.
    final before = _before ?? {for (final c in AlertChannel.values) c: ?app.settings.alerts.toneFor(c)};
    if (before.values.every((t) => t == tone)) {
      setState(() => _note = 'Every kind of alert already rings with ${tone.label}.');
      return;
    }
    await _setAll({for (final c in before.keys) c: tone});
    if (mounted) {
      setState(() {
        _note = 'Every kind of alert now rings with ${tone.label}.';
        _before = before;
      });
    }
  }

  Future<void> _undoAll() async {
    final before = _before;
    if (before == null) return;
    HapticFeedback.selectionClick();
    await _setAll(before);
    if (mounted) {
      setState(() {
        _note = 'Each kind rings with its own sound again.';
        _before = null;
      });
    }
  }

  Future<void> _setAll(Map<AlertChannel, AlertTone> tones) => AppScope.read(context).setAlertPrefs({
        for (final MapEntry(key: c, value: tone) in tones.entries) '${AlertPrefs.keyTone}${c.name}': tone.name,
      });

  @override
  Widget build(BuildContext context) {
    final c = widget.channel;
    final selected = AppScope.watch(context).settings.alerts.toneFor(c)!;
    final (_, color) = channelLook(c);
    final k = context.k;
    final note = _note;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The sounds scroll, so very large text on a small phone still fits.
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Center(child: SheetHandle()),
                    const SizedBox(height: 14),
                    Text('${c.label} sound', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(c.description, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              for (final tone in AlertTone.values)
                _ToneRow(
                  tone: tone,
                  color: color,
                  selected: tone == selected,
                  playing: tone == _playing,
                  onPick: () => _pick(tone),
                  onPlay: () => _play(tone),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: PillButton(
                    label: 'Use ${selected.label} for all',
                    icon: Icons.done_all_rounded,
                    color: color,
                    wrap: true,
                    onTap: () => _useForAll(selected),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Below the list, in sight however far it has scrolled, and read
        // out on its own as it changes, so the reason reaches TalkBack too.
        Semantics(
          container: true,
          liveRegion: true,
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: note == null
                ? const SizedBox(width: double.infinity, height: 8)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(12, 10, _before == null ? 12 : 4, 10),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline_rounded, size: 18, color: color),
                            const SizedBox(width: 8),
                            Expanded(child: Text(note, style: context.text.bodySmall)),
                            if (_before != null)
                              TextButton(
                                onPressed: _undoAll,
                                style: TextButton.styleFrom(foregroundColor: color),
                                child: const Text('Undo'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _ToneRow extends StatelessWidget {
  const _ToneRow({
    required this.tone,
    required this.color,
    required this.selected,
    required this.playing,
    required this.onPick,
    required this.onPlay,
  });

  final AlertTone tone;
  final Color color;
  final bool selected;
  final bool playing;
  final VoidCallback onPick;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 10, 4),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  key: ValueKey(selected),
                  color: selected ? color : k.inkMuted,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tone.label,
                        style: context.text.titleSmall?.copyWith(fontWeight: selected ? FontWeight.w700 : null)),
                    Text(tone.description, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              IconButton(
                tooltip: playing ? 'Stop ${tone.label}' : 'Play ${tone.label}',
                onPressed: onPlay,
                icon: Icon(
                  playing
                      ? Icons.stop_circle_rounded
                      : tone.rings
                          ? Icons.play_circle_outline_rounded
                          : Icons.vibration_rounded,
                  color: playing ? color : k.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(title!.toUpperCase(),
                  style: context.text.labelMedium?.copyWith(
                    color: context.k.inkMuted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  )),
            ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Opens the options; without it the row just flips the switch.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap ?? () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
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
                        if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: context.k.inkMuted),
                      ],
                    ),
                    Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                  ],
                ),
              ),
              Switch(value: value, activeThumbColor: color, onChanged: onChanged),
            ],
          ),
        ),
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

Future<int?> _pickTime(BuildContext context, int minute) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

/// A sheet with one row of choices; picking one saves and closes.
Future<void> _choiceSheet<T>(
  BuildContext context, {
  required String title,
  required String note,
  required List<T> options,
  required T Function(AlertPrefs p) selected,
  required String Function(T) label,
  required Color color,
  required Future<void> Function(T) onSelected,
}) =>
    showGlassSheet<void>(
      context,
      builder: (context) => Padding(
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
            const SizedBox(height: 16),
            PillChoice<T>(
              options: options,
              selected: selected(AppScope.watch(context).settings.alerts),
              label: label,
              color: color,
              onSelected: (v) async {
                final nav = Navigator.of(context);
                await onSelected(v);
                nav.pop();
              },
            ),
          ],
        ),
      ),
    );

/// Protein check-in times: remove one, or add another.
Future<void> _proteinTimesSheet(BuildContext context) => showGlassSheet<void>(
      context,
      builder: (context) {
        final app = AppScope.watch(context);
        final times = app.settings.alerts.proteinTimes;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              Text('Protein check-ins', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('At these times, only if you’re behind your target for that point of the day.',
                  style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in times)
                    PillButton(
                      label: fmtMinutes(t),
                      icon: Icons.close_rounded,
                      color: KColors.protein,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        app.setProteinCheckTimes([...times]..remove(t));
                      },
                    ),
                  if (times.length < 4)
                    PillButton(
                      label: 'Add a time',
                      icon: Icons.add_rounded,
                      color: KColors.protein,
                      filled: true,
                      onTap: () async {
                        final m = await _pickTime(context, times.isEmpty ? 13 * 60 : (times.last + 180) % 1440);
                        if (m != null && !times.contains(m)) await app.setProteinCheckTimes([...times, m]);
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
