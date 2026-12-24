import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../dev/time_preview_sheet.dart' show devInitialScroll, kShowTimePreview;
import '../meals/meal_controller.dart';
import '../meals/meals_view.dart';
import '../water/hydration_view.dart';
import '../water/water_controller.dart';

enum FuelView { water, meals }

/// Water, and meals & protein.
class FuelScreen extends StatefulWidget {
  const FuelScreen({super.key});

  /// The view Fuel opens on. It remembers your last choice, and other screens
  /// set it before switching here (the Today protein card opens meals).
  /// Debug builds can start on meals with `?view=meals`.
  static final view = ValueNotifier<FuelView>(
    kShowTimePreview && Uri.base.queryParameters['view'] == 'meals' ? FuelView.meals : FuelView.water,
  );

  @override
  State<FuelScreen> createState() => _FuelScreenState();
}

class _FuelScreenState extends State<FuelScreen> {
  FuelView get _view => FuelScreen.view.value;
  final _scroll = ScrollController(initialScrollOffset: devInitialScroll());

  @override
  void initState() {
    super.initState();
    FuelScreen.view.addListener(_onView);
  }

  void _onView() => setState(() {});

  @override
  void dispose() {
    FuelScreen.view.removeListener(_onView);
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
        StaggeredEntrance(index: 0, child: _Header(view: _view, onView: (v) => FuelScreen.view.value = v)),
        const SizedBox(height: 18),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          child: switch (_view) {
            FuelView.water => const HydrationView(key: ValueKey('water')),
            FuelView.meals => const MealsView(key: ValueKey('meals')),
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
    final meals = MealScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([water, meals]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Fuel', style: context.text.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '${fmtMl(water.todayMl)} of water · ${meals.todayProteinG} g protein today',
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
                            // Two lines at large text: "Meals &" over "protein".
                            Flexible(
                              child: Text(label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.text.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: v == view ? k.ink : k.inkMuted,
                                  )),
                            ),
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
