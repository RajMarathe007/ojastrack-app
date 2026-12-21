import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll;
import '../water/hydration_view.dart';
import '../water/water_controller.dart';

enum FuelView { water, meals }

/// Water now; meals and protein join in Phase 4.
class FuelScreen extends StatefulWidget {
  const FuelScreen({super.key});

  @override
  State<FuelScreen> createState() => _FuelScreenState();
}

class _FuelScreenState extends State<FuelScreen> {
  var _view = FuelView.water;
  final _scroll = ScrollController(initialScrollOffset: devInitialScroll());

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ListView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120),
      children: [
        StaggeredEntrance(index: 0, child: _Header(view: _view, onView: (v) => setState(() => _view = v))),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          child: switch (_view) {
            FuelView.water => const HydrationView(key: ValueKey('water')),
            FuelView.meals => const _MealsSoon(key: ValueKey('meals')),
          },
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.view, required this.onView});

  final FuelView view;
  final ValueChanged<FuelView> onView;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final water = WaterScope.of(context);
    return ListenableBuilder(
      listenable: water,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Fuel', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '${fmtMl(water.todayMl)} of water today · ${water.logsOn(water.today).length} entries',
            style: context.text.bodyMedium?.copyWith(color: k.inkMuted),
          ),
          const SizedBox(height: 14),
          GlassCard(
            radius: 22,
            padding: const EdgeInsets.all(5),
            child: Row(
              children: [
                for (final (v, label, icon, color) in const [
                  (FuelView.water, 'Water', Icons.water_drop_rounded, KColors.water),
                  (FuelView.meals, 'Meals & protein', Icons.restaurant_rounded, KColors.protein),
                ])
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (v == view) return;
                        HapticFeedback.selectionClick();
                        onView(v);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: v == view ? color.withValues(alpha: 0.22) : Colors.transparent,
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 18, color: v == view ? color : k.inkMuted),
                            const SizedBox(width: 6),
                            Text(label,
                                style: context.text.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: v == view ? k.ink : k.inkMuted,
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MealsSoon extends StatelessWidget {
  const _MealsSoon({super.key});

  static const _points = [
    'Type what you ate per meal, with grams of protein',
    'Daily, weekly and monthly protein totals and averages',
    'Protein & calorie calculator from your weight and goal',
    'Saved meals for one-tap logging',
  ];

  @override
  Widget build(BuildContext context) => GlassCard(
        tint: KColors.protein,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconBubble(icon: Icons.restaurant_rounded, color: KColors.protein, size: 52),
            const SizedBox(height: 14),
            Text('Meals arrive in Phase 4',
                style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final p in _points)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check_circle_rounded, size: 18, color: KColors.protein),
                    const SizedBox(width: 10),
                    Expanded(child: Text(p, style: context.text.bodyMedium)),
                  ],
                ),
              ),
          ],
        ),
      );
}
