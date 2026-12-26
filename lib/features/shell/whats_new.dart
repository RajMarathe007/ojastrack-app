import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../state/app_state.dart';

/// The version this news belongs to.
const kWhatsNewVersion = '1.5.0';

/// Setting: the last version whose news was shown.
const kWhatsNewKey = 'whats_new_seen';

class WhatsNewItem {
  const WhatsNewItem(this.icon, this.color, this.title, this.body);

  final IconData icon;
  final Color color;
  final String title;
  final String body;
}

/// One version's news.
class WhatsNewVersion {
  const WhatsNewVersion(this.version, this.items);

  /// Like `1.2.0`.
  final String version;
  final List<WhatsNewItem> items;

  /// The version without its last part, like `1.2`.
  String get short => version.substring(0, version.lastIndexOf('.'));
}

/// The news of the newest version.
const whatsNew = <WhatsNewItem>[
  WhatsNewItem(Icons.mic_rounded, KColors.routine, 'Say it, from anywhere',
      'A Say it widget, quick-panel tile and app shortcut open OjasTrack listening. Say “had 2 eggs and a roti” or “remind me to call mom at 8 pm”, and it goes in by itself after a short countdown, with Undo.'),
  WhatsNewItem(Icons.widgets_rounded, KColors.water, 'More widgets',
      'Water, with a button for your usual glass, and a quick bar for Say it, water, a meal, focus and a reminder. Add them in Profile & Settings, under Widgets and tiles.'),
  WhatsNewItem(Icons.toggle_on_rounded, KColors.success, 'Quick-panel tiles',
      'Water adds your usual glass and shows how far you are, like 1.2 of 3 L. Now ticks off what’s on. Say it opens the app listening.'),
  WhatsNewItem(Icons.touch_app_rounded, KColors.progress, 'App shortcuts',
      'Touch and hold the OjasTrack icon for Say it, Log water, Log meal, Remind me and Focus.'),
];

const _news14 = <WhatsNewItem>[
  WhatsNewItem(Icons.crop_rounded, KColors.focus, 'Frame your picture',
      'Tap your picture in Profile & Settings and choose Crop or rotate: drag, pinch or turn it in the circle. The whole photo is kept, so you can frame it again any time.'),
  WhatsNewItem(Icons.music_note_rounded, KColors.water, 'A sound for each alert',
      'Seven OjasTrack tones, like Water drop for water and Bell for revision. Pick one for each kind in Alerts, under Sounds, and hear it first. Vibrate only is there too.'),
];

const _news13 = <WhatsNewItem>[
  WhatsNewItem(Icons.record_voice_over_rounded, KColors.water, 'Voice that understands you',
      'Words the phone mishears are put right, Hindi and Marathi words like “do glass paani” work, sports like badminton and cricket count as workouts, and a long press on what you said shows what the phone heard.'),
  WhatsNewItem(Icons.event_available_rounded, KColors.focus, 'Plan by voice',
      'Say “remind me to call mom at 7” or “meeting tomorrow at 10 for 30 minutes”: it goes into your plan, with an alert on time. Said without a time, it asks you for one.'),
  WhatsNewItem(Icons.task_alt_rounded, KColors.success, 'Done, said simply',
      '“Gym done” or “meditated for 15 minutes” ticks off today’s plan, or adds it when it wasn’t planned.'),
  WhatsNewItem(Icons.directions_run_rounded, KColors.progress, 'A new icon',
      'Your whole day as a 24-hour dial in the app’s colours, with a sun at noon, a moon at midnight and a runner at its centre, plus a version for Samsung’s themed icons.'),
];

const _news12 = <WhatsNewItem>[
  WhatsNewItem(Icons.menu_book_rounded, KColors.protein, 'Masters',
      'The lists the app picks from, yours to shape. Find them in Profile & Settings, under Your lists.'),
  WhatsNewItem(Icons.restaurant_rounded, KColors.success, '105 foods, with carbs, fat and calories',
      'Change or hide any of them, or add your own; typing and voice know them all.'),
  WhatsNewItem(Icons.bento_rounded, KColors.waterDeep, 'My meals',
      'The foods you eat together, logged in one tap.'),
  WhatsNewItem(Icons.fitness_center_rounded, KColors.workout, 'Your exercises and workout plans',
      'Add exercises with their muscles and starting targets, and reorder, copy or tidy your workouts.'),
  WhatsNewItem(Icons.event_repeat_rounded, KColors.routine, 'Activity types and routines',
      'Start a new activity from a type, or add a whole routine to the days you pick.'),
  WhatsNewItem(Icons.local_drink_rounded, KColors.water, 'Water sizes',
      'Your own glasses and bottles, and the size one-tap water adds.'),
  WhatsNewItem(Icons.format_quote_rounded, KColors.focus, 'A line to begin',
      'A short quote greets you each time you open the app. Tap it to go straight in.'),
];

const _news11 = <WhatsNewItem>[
  WhatsNewItem(Icons.monitor_weight_rounded, KColors.progress, 'Weight trend and progress photos',
      'A smooth trend through the daily ups and downs, and before-and-after photos.'),
  WhatsNewItem(Icons.directions_walk_rounded, KColors.success, 'Steps, sleep and weight from Samsung Health',
      'Read only, through Health Connect: steps and sleep with their own goals and streaks, weigh-ins in your weight trend.'),
  WhatsNewItem(Icons.event_note_rounded, KColors.routine, 'Sunday review',
      'Look back at the week and pick one focus for the next.'),
  WhatsNewItem(Icons.work_outline_rounded, KColors.focus, 'Interviews',
      'Applications, rounds and mock interviews, next to your prep.'),
  WhatsNewItem(Icons.mic_rounded, KColors.water, 'Voice logging',
      'Tap the mic and say what you drank, ate, lifted or studied, or your weight.'),
  WhatsNewItem(Icons.accessibility_new_rounded, KColors.workout, 'Moving exercise pictures',
      'Every exercise shows how it moves and the muscles it works; foods and activities get pictures too.'),
  WhatsNewItem(Icons.photo_camera_rounded, KColors.protein, 'Your photos',
      'A profile picture, meal photos and exercise photos. They stay on this phone.'),
  WhatsNewItem(Icons.lock_rounded, KColors.study, 'App lock',
      'Open OjasTrack with your fingerprint, face or a PIN.'),
  WhatsNewItem(Icons.save_alt_rounded, KColors.waterDeep, 'Backup and export',
      'Save everything to one file, restore it, or export CSV and JSON.'),
  WhatsNewItem(Icons.cloud_sync_rounded, KColors.focus, 'Cloud sync',
      'Optional: keep a copy on your own server.'),
  WhatsNewItem(Icons.widgets_rounded, KColors.progress, 'Home-screen widget',
      'Day Score, now and next, and water in one tap.'),
  WhatsNewItem(Icons.notifications_active_rounded, KColors.danger, 'Alerts ring and buzz',
      'And Alerts says what keeps them quiet when the phone does.'),
];

/// Every version's news, newest first. After an update the sheet shows each
/// version newer than the last one whose news was shown, so an update that
/// skips a version still tells what that version brought.
const whatsNewVersions = <WhatsNewVersion>[
  WhatsNewVersion(kWhatsNewVersion, whatsNew),
  WhatsNewVersion('1.4.0', _news14),
  WhatsNewVersion('1.3.0', _news13),
  WhatsNewVersion('1.2.0', _news12),
  WhatsNewVersion('1.1.0', _news11),
];

/// The versions whose news is new to someone who last saw [seen]'s: all of
/// them when [seen] is null (news was never shown, or it was 1.0, which had
/// none) or can't be read.
List<WhatsNewVersion> whatsNewSince(String? seen) {
  final last = _parts(seen);
  if (last == null) return whatsNewVersions;
  return [
    for (final v in whatsNewVersions)
      if (_compare(_parts(v.version)!, last) > 0) v,
  ];
}

List<int>? _parts(String? version) {
  final parts = version?.split('.').map(int.tryParse).toList();
  if (parts == null || parts.isEmpty || parts.contains(null)) return null;
  return parts.cast<int>();
}

int _compare(List<int> a, List<int> b) {
  for (var i = 0; i < a.length || i < b.length; i++) {
    final d = (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Shows the news once after an update. Someone who has only just set up
/// the app has nothing to compare with, so they skip it.
Future<void> maybeShowWhatsNew(BuildContext context, {DateTime? now}) async {
  final app = AppScope.read(context);
  final profile = app.profile;
  if (!app.loaded || profile == null) return;
  final seen = app.settings.raw[kWhatsNewKey];
  if (seen == kWhatsNewVersion) return;
  await app.setSetting(kWhatsNewKey, kWhatsNewVersion);
  final fresh = (now ?? DateTime.now()).difference(profile.createdAt) < const Duration(hours: 1);
  if (fresh || !context.mounted) return;
  await showWhatsNew(context, since: seen);
}

/// The news of every version newer than [since], or of all of them.
Future<void> showWhatsNew(BuildContext context, {String? since}) {
  var versions = whatsNewSince(since);
  if (versions.isEmpty) versions = whatsNewVersions.take(1).toList();
  return showGlassSheet<void>(
    context,
    tall: true,
    builder: (context) => _WhatsNewSheet(versions: versions),
  );
}

class _WhatsNewSheet extends StatelessWidget {
  const _WhatsNewSheet({required this.versions});

  /// Newest first; the first one's items come without a heading.
  final List<WhatsNewVersion> versions;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final rows = <Widget>[
      for (final (i, v) in versions.indexed) ...[
        if (i > 0) _VersionHeading(version: v),
        for (final item in v.items) _Row(item: item),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(top: 10), child: SheetHandle()),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(colors: [KColors.routine, KColors.water]),
                ),
                child: Text(
                  versions.first.short,
                  style: context.text.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 10),
              Text("What's new", style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text(
            'Make the app’s lists your own. Everything still works offline and stays on this phone unless you '
            'turn on sync.',
            style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            itemCount: rows.length,
            itemBuilder: (context, i) => StaggeredEntrance(index: i.clamp(0, 8), child: rows[i]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Align(
            alignment: Alignment.centerRight,
            child: PillButton(
              label: 'Got it',
              icon: Icons.check_rounded,
              color: KColors.routine,
              filled: true,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.pop(context);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// "New in 1.1": where an older version's news starts.
class _VersionHeading extends StatelessWidget {
  const _VersionHeading({required this.version});

  final WhatsNewVersion version;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
        child: Semantics(
          header: true,
          child: Text(
            'New in ${version.short}',
            style: context.text.labelLarge?.copyWith(color: context.k.inkMuted, fontWeight: FontWeight.w800),
          ),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.item});

  final WhatsNewItem item;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(icon: item.icon, color: item.color, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(item.body, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                ],
              ),
            ),
          ],
        ),
      );
}
