import 'package:material_ui/material_ui.dart';

import '../../core/art/emoji_art.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../interviews/interview_widgets.dart' show InterviewLabel;
import '../meals/meal_controller.dart';
import '../prep/track_screen.dart' show prepRoute;
import '../train/training_controller.dart';
import 'activity_types_screen.dart';
import 'exercises_screen.dart';
import 'foods_screen.dart';
import 'masters_controller.dart';
import 'masters_widgets.dart';
import 'my_meals_screen.dart';
import 'routines_screen.dart';
import 'water_sizes_screen.dart';
import 'workout_plans_screen.dart';

/// One list in Masters as the hub shows it: a card with a picture, what
/// the list holds, a live count, and the screen it opens.
class MasterLink {
  const MasterLink({
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.open,
    this.picture,
    this.count,
    this.listen,
  });

  final String title;

  /// One line on what the list holds.
  final String description;

  /// Shown when there is no [picture].
  final IconData icon;
  final Color color;

  /// A key from the bundled pictures.
  final String? picture;

  /// The live count, such as "105 built in · 3 yours"; null leaves it out.
  final String? Function(BuildContext context)? count;

  /// What the count follows, so the card changes with it.
  final Listenable? Function(BuildContext context)? listen;

  /// The list's screen.
  final Route<void> Function() open;
}

/// The hub's groups in their order, each with its lists. Another list is
/// one more [MasterLink] here.
final masterGroups = <(String, List<MasterLink>)>[
  (
    'Food',
    [
      MasterLink(
        title: 'Foods',
        description: 'Built-in foods and your own, with protein, carbs, fat and calories',
        icon: Icons.restaurant_rounded,
        color: KColors.protein,
        picture: 'apple',
        count: (context) {
          final book = MastersScope.maybeOf(context)?.foodBook;
          if (book == null) return null;
          final changed = book.changedCount;
          return [
            '${book.builtInCount} built in',
            '${book.yoursCount} yours',
            if (changed > 0) '$changed changed',
          ].join(' · ');
        },
        listen: MastersScope.maybeOf,
        open: FoodsScreen.route,
      ),
      MasterLink(
        title: 'My meals',
        description: 'Meals you eat often, made of foods or with their totals, to log in one tap',
        icon: Icons.star_rounded,
        color: KColors.protein,
        picture: 'bento',
        count: (context) {
          final meals = MealScope.maybeOf(context);
          if (meals == null) return null;
          final saved = meals.saved.length;
          final masters = MastersScope.maybeOf(context);
          final made = masters == null ? 0 : meals.saved.where((s) => masters.partsOf(s.id).isNotEmpty).length;
          return [
            saved == 0 ? 'None yet' : '$saved saved',
            if (made > 0) '$made made of foods',
          ].join(' · ');
        },
        listen: MealScope.maybeOf,
        open: MyMealsScreen.route,
      ),
    ],
  ),
  (
    'Training',
    [
      MasterLink(
        title: 'Exercises',
        description: 'Built-in exercises and your own, with their muscles, figures and starting targets',
        icon: Icons.fitness_center_rounded,
        color: KColors.workout,
        picture: 'biceps',
        count: (context) {
          final book = MastersScope.maybeOf(context)?.exerciseBook;
          if (book == null) return null;
          final changed = book.changedCount;
          return [
            '${book.builtInCount} built in',
            '${book.yoursCount} yours',
            if (changed > 0) '$changed changed',
          ].join(' · ');
        },
        listen: MastersScope.maybeOf,
        open: ExercisesScreen.route,
      ),
      MasterLink(
        title: 'Workout plans',
        description: 'Your workouts in your order, to copy, delete or open',
        icon: Icons.event_note_rounded,
        color: KColors.workout,
        picture: 'lifting',
        count: (context) {
          final training = TrainingScope.maybeOf(context);
          if (training == null) return null;
          final n = training.plans.length;
          return n == 0 ? 'None yet' : '$n ${n == 1 ? 'workout' : 'workouts'}';
        },
        listen: TrainingScope.maybeOf,
        open: WorkoutPlansScreen.route,
      ),
    ],
  ),
  (
    'Day',
    [
      MasterLink(
        title: 'Activity types',
        description: 'What the activity editor and Remind me offer, with the words that pick them as you type',
        icon: Icons.category_rounded,
        color: KColors.routine,
        picture: 'sparkles',
        count: (context) {
          final book = MastersScope.maybeOf(context)?.activityTypeBook;
          if (book == null) return null;
          final changed = book.changedCount;
          return [
            '${book.builtInCount} built in',
            '${book.yoursCount} yours',
            if (changed > 0) '$changed changed',
          ].join(' · ');
        },
        listen: MastersScope.maybeOf,
        open: ActivityTypesScreen.route,
      ),
      MasterLink(
        title: 'Routines',
        description: 'Day templates to add to your plan in one go, on the days you choose or on one date',
        icon: Icons.view_day_rounded,
        color: KColors.routine,
        picture: 'calendar',
        count: (context) {
          final masters = MastersScope.maybeOf(context);
          if (masters == null) return null;
          final n = masters.routines.length;
          return ['Starter built in', n == 0 ? 'none of yours yet' : '$n yours'].join(' · ');
        },
        listen: MastersScope.maybeOf,
        open: RoutinesScreen.route,
      ),
    ],
  ),
  (
    'Water',
    [
      MasterLink(
        title: 'Water sizes',
        description: 'The glasses and bottles you log water with, and the one one-tap water adds',
        icon: Icons.local_drink_rounded,
        color: KColors.water,
        picture: 'droplet',
        count: (context) {
          final sizes = MastersScope.maybeOf(context)?.waterSizes;
          if (sizes == null) return null;
          return [
            '${sizes.builtInCount} built in',
            '${sizes.yoursCount} yours',
            'one tap ${fmtMl(sizes.oneTapMl)}',
          ].join(' · ');
        },
        listen: MastersScope.maybeOf,
        open: WaterSizesScreen.route,
      ),
    ],
  ),
];

/// Masters: the lists the app picks from (foods, your meals and more), each
/// with a live count. Tap a card to open its list.
class MastersScreen extends StatelessWidget {
  const MastersScreen({super.key});

  static Route<void> route() => prepRoute(const MastersScreen());

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final listen = [
      for (final (_, links) in masterGroups)
        for (final l in links) l.listen?.call(context),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge(listen),
          builder: (context, _) {
            final items = <(Widget, double)>[
              (
                const MasterHeader(title: 'Masters', subtitle: 'The lists your logs pick from, ready to change'),
                18,
              ),
              for (final (group, links) in masterGroups) ...[
                (InterviewLabel(group), 0),
                for (final l in links) (_MasterCard(link: l), 10),
                (const SizedBox.shrink(), 8),
              ],
            ];
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(16, pad.top + 12, 16, pad.bottom + 40),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final (item, gap) = items[i];
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: i < 8 ? StaggeredEntrance(index: i, child: item) : item,
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _MasterCard extends StatelessWidget {
  const _MasterCard({required this.link});

  final MasterLink link;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final count = link.count?.call(context);
    // Large text keeps the whole description instead of cutting it at three
    // lines.
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    return Semantics(
      button: true,
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        onTap: () => Navigator.of(context).push(link.open()),
        child: Row(
          children: [
            EmojiArt(link.picture, size: 48, backdrop: link.color, fallback: link.icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    link.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    link.description,
                    maxLines: large ? null : 3,
                    overflow: large ? null : TextOverflow.ellipsis,
                    style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                  ),
                  if (count != null) ...[
                    const SizedBox(height: 6),
                    _Count(count, color: link.color),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: k.inkMuted),
          ],
        ),
      ),
    );
  }
}

/// A card's count in ink after a dot in the list's colour. The bright
/// colours are too faint for small text on the light glass, so they only
/// mark it.
class _Count extends StatelessWidget {
  const _Count(this.count, {required this.color});

  final String count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = context.text.labelMedium?.copyWith(color: context.k.ink, fontWeight: FontWeight.w800);
    final size = style?.fontSize ?? 12;
    final scaled = MediaQuery.textScalerOf(context).scale(size);
    // The dot and the gap grow at half the pace of the text.
    final dot = 8 * (1 + (scaled / size - 1) / 2);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One line tall, so the dot stays by the first line when the count
        // wraps.
        SizedBox(
          height: scaled * (style?.height ?? 1.33),
          child: Center(
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ),
        ),
        SizedBox(width: dot * 0.75),
        Flexible(child: Text(count, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
      ],
    );
  }
}
