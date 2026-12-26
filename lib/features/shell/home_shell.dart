import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/alerts.dart';
import '../../domain/schedule_types.dart' show parseDateKey;
import '../alerts/alert_service.dart';
import '../alerts/reminder_sheet.dart' show showReminderSheet;
import '../dev/time_preview_sheet.dart' show kShowTimePreview;
import '../fuel/fuel_screen.dart';
import '../interviews/application_screen.dart';
import '../lock/lock_service.dart';
import '../meals/meal_sheets.dart' show showMealEntrySheet;
import '../plan/plan_screen.dart';
import '../prep/focus_screen.dart' show openFocus;
import '../prep/prep_controller.dart';
import '../prep/prep_screen.dart';
import '../prep/revision_screen.dart' show openRevision;
import '../progress/progress_screen.dart';
import '../quotes/quote_gate.dart';
import '../review/review_flow_screen.dart' show openWeekReview;
import '../today/today_screen.dart';
import '../train/session_screen.dart' show openWorkout;
import '../train/train_screen.dart';
import '../train/training_controller.dart';
import '../voice/voice_sheet.dart' show showVoiceSheet;
import '../water/water_sheets.dart' show showWaterEntrySheet;
import '../widget/home_widget_service.dart';
import '../widget/widget_snapshot.dart' show QuickAction;
import 'quick_add.dart';
import 'whats_new.dart';
import 'when_open.dart';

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
  _Tab(Icons.insights_rounded, 'Progress', KColors.progress, ProgressScreen()),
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

  AlertService? _alerts;
  HomeWidgetService? _widget;

  /// Holds a quick action from a tile, shortcut or widget until the app is
  /// in front and unlocked.
  final _whenOpen = WhenOpen();

  /// Whether a quick action came on this start: What's new waits for
  /// another start, rather than open over it.
  bool _quickCame = false;

  @override
  void initState() {
    super.initState();
    // News after an update, once the first frame is up. A dev preview link
    // that opens a screen goes straight there instead.
    final q = Uri.base.queryParameters;
    if (kShowTimePreview && q['open'] == 'whatsnew') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showWhatsNew(context);
      });
    } else if (!(kShowTimePreview && q.containsKey('open'))) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // The opening quote first, when one is due, then the news.
        await QuoteGate.settled(context);
        if (mounted && !_quickCame) maybeShowWhatsNew(context);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final alerts = AlertScope.maybeOf(context);
    if (alerts == _alerts) return;
    _alerts?.taps.removeListener(_onAlertTap);
    _alerts = alerts?..taps.addListener(_onAlertTap);
    // An alert may have opened the app before this screen was ready.
    if (alerts?.taps.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onAlertTap());
    final widget = HomeWidgetScope.maybeOf(context);
    if (widget != _widget) {
      _widget?.opens.removeListener(_onWidgetTap);
      _widget = widget?..opens.addListener(_onWidgetTap);
      if (widget?.opens.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onWidgetTap());
    }
    _whenOpen.lock = LockScope.maybeOf(context);
  }

  @override
  void dispose() {
    _alerts?.taps.removeListener(_onAlertTap);
    _widget?.opens.removeListener(_onWidgetTap);
    _whenOpen.dispose();
    super.dispose();
  }

  /// A tap on a home-screen widget opens Today (or the tab it names). A
  /// quick-panel tile, an app shortcut or a widget button may also come to
  /// do something at once (its QuickAction): say something, log a meal. A
  /// screen that refuses to close keeps its place, and the tap does nothing.
  void _onWidgetTap() {
    final open = _widget?.opens.value;
    if (open == null || !mounted) return;
    _widget!.opens.value = null;
    final action = open.action;
    if (action != null) _quickCame = true;
    if (!backToTabs(context)) return;
    if (action == QuickAction.meal) FuelScreen.view.value = FuelView.meals;
    if (action == QuickAction.water || action == QuickAction.waterDay) FuelScreen.view.value = FuelView.water;
    _goTo(open.tab ?? _tabFor(action));
    if (action != null) _whenOpen.run(() => _open(action));
  }

  static int _tabFor(QuickAction? action) => switch (action) {
        QuickAction.meal || QuickAction.water || QuickAction.waterDay => HomeTab.fuel,
        QuickAction.focus => HomeTab.prep,
        QuickAction.say || QuickAction.remind || null => HomeTab.today,
      };

  /// Opens what a quick action asks for.
  void _open(QuickAction action) {
    if (!mounted) return;
    switch (action) {
      case QuickAction.say:
        showVoiceSheet(context, addWhenHeard: true);
      case QuickAction.meal:
        showMealEntrySheet(context);
      case QuickAction.water:
        showWaterEntrySheet(context);
      case QuickAction.focus:
        openFocus(context);
      case QuickAction.remind:
        showReminderSheet(context);
      case QuickAction.waterDay:
        // The water view is all it asks for.
        break;
    }
  }

  /// A tapped alert opens where it points.
  void _onAlertTap() {
    final alerts = _alerts;
    final tap = alerts?.taps.value;
    if (tap == null || !mounted) return;
    alerts!.taps.value = null;
    if (!backToTabs(context)) return;
    switch (tap.alert.kind) {
      case AlertKind.water:
        FuelScreen.view.value = FuelView.water;
        _goTo(HomeTab.fuel);
      case AlertKind.protein:
        FuelScreen.view.value = FuelView.meals;
        _goTo(HomeTab.fuel);
      case AlertKind.revision:
        _goTo(HomeTab.prep);
        openRevision(context);
      case AlertKind.focusEnd || AlertKind.breakEnd:
        if (PrepScope.of(context).live != null) {
          openFocus(context);
        } else {
          _goTo(HomeTab.prep);
        }
      case AlertKind.restEnd:
        if (TrainingScope.of(context).active != null) {
          openWorkout(context);
        } else {
          _goTo(HomeTab.train);
        }
      case AlertKind.interview:
        final id = tap.alert.activityId;
        _goTo(HomeTab.prep);
        if (id != null) Navigator.of(context).push(ApplicationScreen.route(id));
      case AlertKind.review:
        final week = tap.alert.day;
        _goTo(HomeTab.today);
        openWeekReview(context, week: week == null ? null : parseDateKey(week));
      case AlertKind.activity || AlertKind.test:
        _goTo(HomeTab.today);
    }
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

/// Closes what is open above the tabs, as a tap on an alert or the widget
/// does, but never a screen that refuses to close (a mock interview under
/// way, a restore that is running): Navigator.popUntil alone would close
/// those without asking. Returns whether the tabs are on top now.
bool backToTabs(BuildContext context) {
  final nav = Navigator.of(context);
  nav.popUntil((r) => r.isFirst || r.popDisposition == RoutePopDisposition.doNotPop);
  var onTop = true;
  nav.popUntil((r) {
    onTop = r.isFirst;
    return true;
  });
  return onTop;
}
