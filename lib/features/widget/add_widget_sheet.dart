import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_sheet.dart';
import '../lock/lock_service.dart';
import 'home_widget_service.dart' show HomeWidgetService;
import 'widget_snapshot.dart';

/// Adds quick-panel tiles (QuickChannel.kt).
const quickChannel = MethodChannel('com.ojastrack.app/quick');

/// Something the sheet offers to add: a home-screen widget ([id] is its
/// Android class) or a quick-panel tile ([id] is its name in QuickChannel.kt).
typedef _Offer = ({String id, IconData icon, Color color, String name, String about});

const _widgets = <_Offer>[
  (
    id: kWidgetProvider,
    icon: Icons.blur_circular_rounded,
    color: KColors.routine,
    name: 'Today',
    about: 'Your Day Score, what’s on now and next, water and protein',
  ),
  (
    id: kWaterWidgetProvider,
    icon: Icons.water_drop_rounded,
    color: KColors.water,
    name: 'Water',
    about: 'Today’s water, and a button that adds your usual glass',
  ),
  (
    id: kSayWidgetProvider,
    icon: Icons.mic_rounded,
    color: KColors.focus,
    name: 'Say it',
    about: 'Tap and speak: meals, water, workouts, plans and reminders go straight in',
  ),
  (
    id: kQuickWidgetProvider,
    icon: Icons.bolt_rounded,
    color: KColors.progress,
    name: 'Quick bar',
    about: 'Say it, water, a meal, focus and a reminder, one tap each',
  ),
];

const _tiles = <_Offer>[
  (
    id: 'water',
    icon: Icons.water_drop_rounded,
    color: KColors.water,
    name: 'Water',
    about: 'Adds your usual glass and shows how far you are, like 1.2 of 3 L',
  ),
  (
    id: 'now',
    icon: Icons.check_circle_rounded,
    color: KColors.success,
    name: 'Now',
    about: 'Shows what’s on now and ticks it off',
  ),
  (
    id: 'say',
    icon: Icons.mic_rounded,
    color: KColors.focus,
    name: 'Say it',
    about: 'Opens OjasTrack listening',
  ),
];

/// Offers the home-screen widgets and the quick-panel tiles, each added
/// with a tap where the phone allows it, and says how to add them by hand
/// where it doesn't.
Future<void> addHomeWidget(BuildContext context) async {
  if (!HomeWidgetService.supported) {
    showKSnack(context, 'Widgets and tiles are for the phone app', icon: Icons.phone_android_rounded);
    return;
  }
  await showGlassSheet<void>(context, tall: true, builder: (_) => const AddWidgetSheet());
}

/// The sheet [addHomeWidget] opens; public for tests.
class AddWidgetSheet extends StatefulWidget {
  const AddWidgetSheet({super.key});

  @override
  State<AddWidgetSheet> createState() => _AddWidgetSheetState();
}

class _AddWidgetSheetState extends State<AddWidgetSheet> {
  /// What the last Add did, or how to do it by hand.
  String? _note;

  void _say(String? note) {
    if (mounted) setState(() => _note = note);
  }

  Future<void> _pin(_Offer offer) async {
    HapticFeedback.selectionClick();
    var asked = false;
    // The launcher's "Add widget" dialog is the app's own screen for app lock.
    final lock = LockScope.maybeOf(context);
    try {
      if (await HomeWidget.isRequestPinWidgetSupported() ?? false) {
        final pin = HomeWidget.requestPinWidget(qualifiedAndroidName: offer.id);
        await (lock == null ? pin : lock.suspendForLaunch(pin));
        asked = true;
      }
    } on Object catch (e) {
      debugPrint('Pinning the widget failed: $e');
    }
    _say(asked ? null : 'Touch and hold your home screen, tap Widgets, then find OjasTrack');
  }

  Future<void> _addTile(_Offer tile) async {
    HapticFeedback.selectionClick();
    String? answer;
    try {
      // The phone asks in a dialog of its own, and answers once it's closed.
      answer = await LockScope.suspendWhile(context, quickChannel.invokeMethod<String>('addTile', {'tile': tile.id}));
    } on Object catch (e) {
      debugPrint('Adding the tile failed: $e');
    }
    _say(switch (answer) {
      'added' => '${tile.name} is in your quick panel',
      'already' => '${tile.name} is already in your quick panel',
      'declined' => null,
      _ => 'Swipe down twice, tap the pencil, then drag ${tile.name} from OjasTrack into the panel',
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final note = _note;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 14),
                Text('Widgets and tiles', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  'Log and tick things off without opening the app',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
                const SizedBox(height: 16),
                const _Label('On your home screen'),
                for (final w in _widgets) _OfferRow(offer: w, onAdd: () => _pin(w)),
                const SizedBox(height: 14),
                const _Label('In the quick panel'),
                for (final t in _tiles) _OfferRow(offer: t, onAdd: () => _addTile(t)),
                const SizedBox(height: 12),
                Text(
                  'Touch and hold the OjasTrack icon for Say it, Log meal, Log water, Focus and Remind me.',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
              ],
            ),
          ),
        ),
        Semantics(
          container: true,
          liveRegion: true,
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: note == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: KColors.progress.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 20, color: KColors.progress),
                            const SizedBox(width: 10),
                            Expanded(child: Text(note, style: context.text.bodyMedium)),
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

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 6),
        child: Text(
          text.toUpperCase(),
          style: context.text.labelMedium?.copyWith(
            color: context.k.inkMuted,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
          ),
        ),
      );
}

class _OfferRow extends StatelessWidget {
  const _OfferRow({required this.offer, required this.onAdd});

  final _Offer offer;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            IconBubble(icon: offer.icon, color: offer.color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(offer.name, style: context.text.titleSmall),
                  Text(offer.about, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            PillButton(
              label: 'Add',
              icon: Icons.add_rounded,
              color: offer.color,
              semanticLabel: 'Add ${offer.name}',
              onTap: onAdd,
            ),
          ],
        ),
      );
}
