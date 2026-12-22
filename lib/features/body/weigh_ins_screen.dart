import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/body.dart';
import '../../domain/body_types.dart';
import '../../domain/schedule_types.dart';
import '../prep/prep_widgets.dart' show sectionLabel;
import 'body_controller.dart';
import 'body_widgets.dart';
import 'weigh_in_sheet.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// One weigh-in in a list: when, the weight and its change on the day
/// before, measurements, the note and where it came from. Tap to edit,
/// swipe left to delete (with undo).
class WeighInRow extends StatelessWidget {
  const WeighInRow({super.key, required this.log});

  final BodyLogRow log;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final body = BodyScope.of(context);
    final counts = body.counts(log);
    final change = counts ? body.changeFromDayBefore(log.id) : null;
    final extras = [
      if (log.waistCm != null) 'Waist ${_short(log.waistCm!)} cm',
      if (log.bodyFatPct != null) 'Body fat ${_short(log.bodyFatPct!)}%',
      ?log.note,
    ].join(' · ');
    final day = parseDateKey(log.day);
    return Dismissible(
      key: ValueKey('weigh-in-${log.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(
          color: KColors.danger.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      onDismissed: (_) {
        body.remove(log.id);
        showKSnack(context, 'Removed ${fmtKg(log.weightKg)}',
            icon: Icons.delete_outline_rounded, onAction: () => body.restore(log.id));
      },
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showWeighInSheet(context, entry: log),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 92,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dayLabel(day, body.today),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text(fmtTime(log.loggedAt), style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          fmtKg(log.weightKg),
                          style: context.text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: counts ? k.ink : k.inkMuted,
                          ),
                        ),
                        if (change != null)
                          Text(fmtKgChange(change, unit: ''),
                              style: context.text.labelMedium?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600)),
                        if (!counts)
                          Text('not in the trend',
                              style: context.text.labelSmall?.copyWith(color: k.inkMuted, fontStyle: FontStyle.italic)),
                        if (log.source == BodySource.health) const HealthMark(),
                      ],
                    ),
                    if (extras.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(extras,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: k.inkMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  static String _short(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// Every weigh-in, newest first, by month.
class WeighInsScreen extends StatelessWidget {
  const WeighInsScreen({super.key});

  static Route<void> route() => bodyRoute((_) => const WeighInsScreen());

  @override
  Widget build(BuildContext context) {
    final body = BodyScope.of(context);
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: ListenableBuilder(
          listenable: body,
          builder: (context, _) {
            final months = <String, List<BodyLogRow>>{};
            for (final l in body.logs.reversed) {
              (months[l.day.substring(0, 7)] ??= []).add(l);
            }
            final keys = months.keys.toList();
            return ListView.builder(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 20, pad.bottom + 32),
              itemCount: keys.length + 1 + (keys.isEmpty ? 1 : 0),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: BodyTopBar(title: 'Weigh-ins'),
                  );
                }
                if (keys.isEmpty) {
                  return GlassCard(
                    child: Text('No weigh-ins yet.',
                        style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
                  );
                }
                final key = keys[i - 1];
                final rows = months[key]!;
                final month = _months[int.parse(key.substring(5, 7)) - 1];
                final year = key.substring(0, 4);
                final days = dailyWeights(rows);
                final avg = days.isEmpty ? null : days.fold(0.0, (s, d) => s + d.weightKg) / days.length;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: StaggeredEntrance(
                    index: (i - 1).clamp(0, 6),
                    child: GlassCard(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: sectionLabel(
                                  context,
                                  '${month.toUpperCase()}${year == '${body.today.year}' ? '' : ' $year'}',
                                  maxLines: 1,
                                ),
                              ),
                              if (avg != null)
                                Text('average ${fmtKg(avg)}',
                                    style: context.text.labelMedium?.copyWith(color: context.k.inkMuted)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          for (final l in rows) WeighInRow(log: l),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
