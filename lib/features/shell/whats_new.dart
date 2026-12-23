import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../state/app_state.dart';

/// The version this news belongs to.
const kWhatsNewVersion = '1.1.0';

/// Setting: the last version whose news was shown.
const kWhatsNewKey = 'whats_new_seen';

class WhatsNewItem {
  const WhatsNewItem(this.icon, this.color, this.title, this.body);

  final IconData icon;
  final Color color;
  final String title;
  final String body;
}

const whatsNew = <WhatsNewItem>[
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

/// Shows the news once after an update. Someone who has only just set up
/// the app has nothing to compare with, so they skip it.
Future<void> maybeShowWhatsNew(BuildContext context, {DateTime? now}) async {
  final app = AppScope.read(context);
  final profile = app.profile;
  if (!app.loaded || profile == null) return;
  if (app.settings.raw[kWhatsNewKey] == kWhatsNewVersion) return;
  await app.setSetting(kWhatsNewKey, kWhatsNewVersion);
  final fresh = (now ?? DateTime.now()).difference(profile.createdAt) < const Duration(hours: 1);
  if (fresh || !context.mounted) return;
  await showWhatsNew(context);
}

Future<void> showWhatsNew(BuildContext context) => showGlassSheet<void>(
      context,
      tall: true,
      builder: (context) => const _WhatsNewSheet(),
    );

class _WhatsNewSheet extends StatelessWidget {
  const _WhatsNewSheet();

  @override
  Widget build(BuildContext context) {
    final k = context.k;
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
                  kWhatsNewVersion.substring(0, kWhatsNewVersion.lastIndexOf('.')),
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
            'A bigger OjasTrack. Everything still works offline and stays on this phone unless you turn on sync.',
            style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            itemCount: whatsNew.length,
            itemBuilder: (context, i) => StaggeredEntrance(index: i.clamp(0, 8), child: _Row(item: whatsNew[i])),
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
