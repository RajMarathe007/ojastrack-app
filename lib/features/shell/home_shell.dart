import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/glass_card.dart';
import '../common/coming_soon_screen.dart';
import '../dev/time_preview_sheet.dart' show kShowTimePreview;
import '../fuel/fuel_screen.dart';
import '../plan/plan_screen.dart';
import '../prep/prep_screen.dart';
import '../today/today_screen.dart';
import '../train/train_screen.dart';
import 'quick_add.dart';

class _Tab {
  const _Tab(this.icon, this.label, this.color, this.page);

  final IconData icon;
  final String label;
  final Color color;
  final Widget page;
}

const _tabs = [
  _Tab(Icons.blur_circular_rounded, 'Today', KColors.routine, TodayScreen()),
  _Tab(Icons.calendar_month_rounded, 'Plan', KColors.focus, PlanScreen()),
  _Tab(Icons.restaurant_rounded, 'Fuel', KColors.protein, FuelScreen()),
  _Tab(Icons.fitness_center_rounded, 'Train', KColors.workout, TrainScreen()),
  _Tab(Icons.school_rounded, 'Prep', KColors.study, PrepScreen()),
  _Tab(
    Icons.insights_rounded,
    'Progress',
    KColors.water,
    ComingSoonScreen(
      title: 'Progress',
      phase: 'Phase 8',
      icon: Icons.insights_rounded,
      color: KColors.water,
      points: [
        'Daily, weekly and monthly completion for every area',
        'Streaks and target hit rates',
        'Monthly consistency heatmap',
        'Charts for protein, water and workouts',
      ],
    ),
  ),
];

/// The tabs, by position.
abstract final class HomeTab {
  static const today = 0, plan = 1, fuel = 2, train = 3, prep = 4, progress = 5;
}

/// Lets any screen switch tabs, e.g. the Today water card opening Fuel.
class HomeTabs extends InheritedWidget {
  const HomeTabs({super.key, required this.goTo, required super.child});

  final ValueChanged<int> goTo;

  static void go(BuildContext context, int tab) =>
      context.getInheritedWidgetOfExactType<HomeTabs>()?.goTo(tab);

  @override
  bool updateShouldNotify(HomeTabs oldWidget) => false;
}

/// App frame: ambient background, the current tab, a floating glass
/// navigation bar and the quick-add button.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  /// Debug builds can open a tab from the URL: `?tab=plan`.
  int _index = kShowTimePreview
      ? _tabs
            .indexWhere(
              (t) => t.label.toLowerCase() == Uri.base.queryParameters['tab'],
            )
            .clamp(0, _tabs.length - 1)
      : 0;

  void _goTo(int i) {
    if (i == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return HomeTabs(
      goTo: _goTo,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: AmbientBackground(
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.97, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_index),
                    child: _tabs[_index].page,
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 12 + bottom,
                child: Row(
                  children: [
                    Expanded(
                      child: _NavBar(index: _index, onChanged: _goTo),
                    ),
                    const SizedBox(width: 12),
                    const QuickAddButton(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => GlassCard(
    radius: 30,
    blur: 24,
    padding: const EdgeInsets.all(6),
    // Six tabs fit a phone; narrower screens shrink the bar a little.
    child: LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < _tabs.length; i++)
                _NavItem(
                  tab: _tabs[i],
                  selected: i == index,
                  onTap: () => onChanged(i),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: selected ? 10 : 8,
            vertical: 11,
          ),
          decoration: BoxDecoration(
            color: selected
                ? tab.color.withValues(alpha: 0.20)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                tab.icon,
                size: 22,
                color: selected ? tab.color : k.inkMuted,
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          tab.label,
                          style: context.text.labelLarge?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: k.ink,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
