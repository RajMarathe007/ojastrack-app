import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_version.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/sky.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/profile_enums.dart';
import '../../domain/settings.dart';
import '../../domain/targets.dart';
import '../../state/app_state.dart';
import '../alerts/alerts_screen.dart';
import '../backup/backup_screen.dart';
import '../backup/backup_service.dart';
import '../body/body_screen.dart';
import '../health/health_screen.dart';
import '../health/health_service.dart';
import '../lock/lock_service.dart';
import '../lock/lock_settings_screen.dart';
import '../masters/masters_screen.dart';
import '../meals/targets_sheet.dart';
import '../photos/profile_avatar.dart';
import '../sync/sync_screen.dart';
import '../sync/sync_service.dart';
import '../widget/add_widget_sheet.dart';
import 'profile_inputs.dart';

/// Everything about you and the app. Every change saves instantly.
class ProfileSettingsScreen extends StatelessWidget {
  const ProfileSettingsScreen({super.key});

  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const ProfileSettingsScreen(),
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
    final p = app.profile;
    if (p == null) return const SizedBox.shrink();
    final k = context.k;
    final t = app.targets()!;
    final s = app.settings;
    final pad = MediaQuery.paddingOf(context);

    Future<void> save(ProfilesCompanion c) {
      HapticFeedback.selectionClick();
      return app.updateProfile(c);
    }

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
          Text('You', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
      _ProfileHero(profile: p, onEditName: () async {
        final name = await _textSheet(context, 'Your name', p.name);
        if (name != null && name.trim().isNotEmpty) await save(ProfilesCompanion(name: Value(name.trim())));
      }),
      _Section('Body', [
        _Row(Icons.monitor_weight_rounded, KColors.routine, 'Weight', '${_num(p.weightKg)} kg',
            () => Navigator.push(context, BodyScreen.route())),
        _Row(Icons.height_rounded, KColors.water, 'Height', p.heightCm == null ? 'Not set' : '${_num(p.heightCm!)} cm', () async {
          final v = await _numberSheet(context, 'Height', p.heightCm ?? 170, 120, 220, 1, 'cm');
          if (v != null) await save(ProfilesCompanion(heightCm: Value(v)));
        }),
        _Row(Icons.cake_rounded, KColors.protein, 'Age',
            p.birthYear == null ? 'Not set' : '${DateTime.now().year - p.birthYear!} years', () async {
          final age = p.birthYear == null ? 28.0 : (DateTime.now().year - p.birthYear!).toDouble();
          final v = await _numberSheet(context, 'Age', age, 13, 90, 1, 'years');
          if (v != null) await save(ProfilesCompanion(birthYear: Value(DateTime.now().year - v.round())));
        }),
        _Row(Icons.wc_rounded, KColors.focus, 'Sex', p.sex?.label ?? 'Not set', () async {
          final v = await _choiceSheet<Sex?>(context, 'Sex', const [Sex.male, Sex.female, null], p.sex,
              (s) => s?.label ?? 'Prefer not to say');
          if (v != null) await save(ProfilesCompanion(sex: Value(v.$1)));
        }),
      ]),
      _Section('Goal', [
        _Row(goalIcon(p.goal), KColors.workout, 'Goal', p.goal.label, () async {
          final v = await _choiceSheet<Goal>(context, 'Goal', Goal.values, p.goal, (g) => g.label,
              subtitle: (g) => g.description, icon: goalIcon);
          if (v != null) await save(ProfilesCompanion(goal: Value(v.$1)));
        }),
        _Row(activityIcon(p.activityLevel), KColors.routine, 'Activity', p.activityLevel.label, () async {
          final v = await _choiceSheet<ActivityLevel>(context, 'Activity level', ActivityLevel.values,
              p.activityLevel, (a) => a.label, subtitle: (a) => a.description, icon: activityIcon);
          if (v != null) await save(ProfilesCompanion(activityLevel: Value(v.$1)));
        }),
      ]),
      _Section('Daily targets', [
        _TargetRow(Icons.restaurant_rounded, KColors.protein, 'Protein', '${t.proteinG} g', t.proteinIsCustom,
            () async {
          final auto = TargetCalculator.protein(weightKg: p.weightKg, goal: p.goal, activity: p.activityLevel);
          final v = await _numberSheet(context, 'Protein target', t.proteinG.toDouble(), 40, 300, 5, 'g',
              autoValue: auto.toDouble());
          if (v != null) await save(ProfilesCompanion(proteinOverrideG: Value(v.isNaN ? null : v.round())));
        }),
        _TargetRow(Icons.water_drop_rounded, KColors.water, 'Water', fmtMl(t.baseWaterMl), t.waterIsCustom,
            () async {
          final auto = TargetCalculator.water(weightKg: p.weightKg);
          final v = await _numberSheet(context, 'Water target', t.baseWaterMl.toDouble(), 1000, 6000, 250, 'ml',
              autoValue: auto.toDouble());
          if (v != null) await save(ProfilesCompanion(waterOverrideMl: Value(v.isNaN ? null : v.round())));
        }),
        _TargetRow(Icons.local_fire_department_rounded, KColors.workout, 'Calories',
            t.caloriesKcal == null ? 'Add height & age' : '${fmtMl(t.caloriesKcal!).replaceAll(' ml', '')} kcal',
            t.caloriesIsCustom, () async {
          final auto = TargetCalculator.calories(
            weightKg: p.weightKg,
            heightCm: p.heightCm,
            age: p.birthYear == null ? null : DateTime.now().year - p.birthYear!,
            sex: p.sex,
            goal: p.goal,
            activity: p.activityLevel,
          );
          final v = await _numberSheet(context, 'Calorie target', (t.caloriesKcal ?? 2000).toDouble(), 1000, 5000,
              10, 'kcal', autoValue: auto?.toDouble());
          if (v != null) await save(ProfilesCompanion(caloriesOverride: Value(v.isNaN ? null : v.round())));
        }),
        _Row(Icons.school_rounded, KColors.study, 'Study', '${fmtMins(p.studyTargetMin)} a day', () async {
          final v = await _numberSheet(context, 'Daily study target', p.studyTargetMin.toDouble(), 15, 480, 15, 'min');
          if (v != null && !v.isNaN) await save(ProfilesCompanion(studyTargetMin: Value(v.round())));
        }),
        _Row(Icons.calculate_rounded, KColors.protein, 'Protein & macro calculator',
            t.carbsG == null ? 'kg or lb' : '${t.carbsG} g carbs · ${t.fatG} g fat',
            () => showNutritionTargetsSheet(context)),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
          child: Text(
            'Weekly and monthly targets are 7 and 30 times these. Training days add water automatically.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
      ]),
      _Section('Rhythm', [
        _Row(Icons.wb_twilight, KColors.protein, 'Wake up', fmtMinutes(p.wakeMin), () async {
          final m = await _pickTime(context, p.wakeMin);
          if (m != null) await save(ProfilesCompanion(wakeMin: Value(m)));
        }),
        _Row(Icons.bedtime_rounded, KColors.routine, 'Sleep', fmtMinutes(p.sleepMin), () async {
          final m = await _pickTime(context, p.sleepMin);
          if (m != null) await save(ProfilesCompanion(sleepMin: Value(m)));
        }),
        _Row(
          s.alerts.on ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
          KColors.focus,
          'Alerts & quiet hours',
          s.alerts.on ? 'On' : 'Off',
          () => Navigator.push(context, AlertsScreen.route()),
        ),
      ]),
      _Section('Your lists', [
        _Row(Icons.menu_book_rounded, KColors.protein, 'Masters', '', () => Navigator.push(context, MastersScreen.route()),
            subtitle: 'Foods, meals, exercises, plans, routines'),
      ]),
      _Section('Appearance', [
        Padding(
          padding: const EdgeInsets.all(8),
          child: _ThemePicker(selected: s.pack, onSelected: app.setThemePack),
        ),
        _Row(Icons.widgets_rounded, KColors.progress, 'Widgets and tiles', 'Add', () => addHomeWidget(context),
            subtitle: 'Home screen, quick panel'),
      ]),
      _Section('Living Sky', [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Text('Your city sets sunrise, sunset and golden hour. No GPS used.',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: PillChoice<SkyPlace>(
            options: skyPlaces,
            selected: s.place,
            label: (pl) => pl.name,
            color: KColors.water,
            onSelected: app.setPlace,
          ),
        ),
        Builder(builder: (context) {
          final clock = ClockScope.of(context);
          final sun = clock.solarDay(clock.now);
          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Text(
              'Today in ${s.place.name}: sunrise ${fmtTime(sun.sunrise)} · sunset ${fmtTime(sun.sunset)} · '
              '${fmtDuration(sun.daylight)} of daylight',
              style: context.text.bodySmall?.copyWith(color: k.inkMuted),
            ),
          );
        }),
      ]),
      _Section('Data', [
        _Row(Icons.lock_rounded, KColors.success, 'Stored on this phone',
            (SyncScope.maybeWatch(context)?.signedIn ?? false) ? 'And your server' : 'Private', null),
        _Row(Icons.fingerprint_rounded, KColors.routine, 'App lock', (LockScope.maybeWatch(context)?.enabled ?? false) ? 'On' : 'Off',
            () => Navigator.push(context, LockSettingsScreen.route())),
        _Row(Icons.settings_backup_restore_rounded, KColors.focus, 'Backup & export', _lastBackup(context),
            () => Navigator.push(context, BackupScreen.route())),
        _Row(Icons.cloud_sync_rounded, KColors.water, 'Cloud sync', SyncScope.maybeWatch(context)?.summary ?? 'Off',
            () => Navigator.push(context, SyncScreen.route())),
        _Row(Icons.monitor_heart_rounded, KColors.success, 'Samsung Health', healthStatusLabel(HealthScope.maybeWatch(context)),
            () => Navigator.push(context, HealthScreen.route())),
        _Row(Icons.delete_forever_rounded, KColors.danger, 'Erase all data', '', () => _confirmErase(context, app)),
      ]),
      Center(
        child: TextButton(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: 'OjasTrack',
            applicationVersion: kAppVersion,
          ),
          child: Text('OjasTrack $kAppVersion · Licenses', style: TextStyle(color: k.inkMuted)),
        ),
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

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.profile, required this.onEditName});

  final ProfileRow profile;
  final VoidCallback onEditName;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(18),
        onTap: onEditName,
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Change profile picture',
              child: GestureDetector(
                onTap: () => editProfilePicture(context),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Hero(tag: 'ojas-avatar', child: ProfileAvatar(name: profile.name, size: 64, ring: false)),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: KColors.routine,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const Icon(Icons.photo_camera_rounded, size: 13, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile.name, style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${profile.goal.label} · ${profile.activityLevel.label}',
                      style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
                ],
              ),
            ),
            Icon(Icons.edit_rounded, color: context.k.inkMuted, size: 20),
          ],
        ),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 8),
            child: Text(title.toUpperCase(),
                style: context.text.labelMedium?.copyWith(
                  color: context.k.inkMuted,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                )),
          ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: children),
          ),
        ],
      );
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.color, this.label, this.value, this.onTap, {this.subtitle});

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback? onTap;

  /// A line under the label saying what is behind the row.
  final String? subtitle;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              IconBubble(icon: icon, color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: subtitle == null
                    ? Text(label, style: context.text.titleSmall)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: context.text.titleSmall),
                          Text(subtitle!, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                        ],
                      ),
              ),
              Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (onTap != null) Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
            ],
          ),
        ),
      );
}

class _TargetRow extends StatelessWidget {
  const _TargetRow(this.icon, this.color, this.label, this.value, this.isCustom, this.onTap);

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final bool isCustom;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              IconBubble(icon: icon, color: color, size: 36),
              const SizedBox(width: 12),
              Text(label, style: context.text.titleSmall),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: (isCustom ? KColors.protein : KColors.success).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(isCustom ? 'Custom' : 'Auto',
                    style: context.text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const Spacer(),
              Text(value, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
            ],
          ),
        ),
      );
}

/// Theme pack cards with a live mini preview of each look.
class _ThemePicker extends StatelessWidget {
  const _ThemePicker({required this.selected, required this.onSelected});

  final ThemePack selected;
  final ValueChanged<ThemePack> onSelected;

  @override
  Widget build(BuildContext context) {
    final clock = ClockScope.of(context);
    final now = clock.now;
    final phase = clock.phase.value;
    List<Color> preview(ThemePack pack) => pack == ThemePack.livingSky
        ? SkyPalette.gradient(clock.sunElevation(now),
            morning: now.isBefore(clock.solarDay(now).solarNoon))
        : OjasTokens.forPack(pack, phase).gradient;
    Color label(ThemePack pack) =>
        isDarkTheme(pack, phase) ? Colors.white : const Color(0xFF1F1B2E);

    return GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
        children: [
          for (final pack in ThemePack.values)
            GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                onSelected(pack);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: preview(pack),
                  ),
                  border: Border.all(
                    color: pack == selected ? KColors.routine : Colors.white.withValues(alpha: 0.2),
                    width: pack == selected ? 2.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (pack == ThemePack.aurora)
                          Container(width: 30, height: 6, decoration: BoxDecoration(
                            color: const Color(0xFF2EE6C5).withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(6),
                          )),
                        const Spacer(),
                        if (pack == selected)
                          const Icon(Icons.check_circle_rounded, color: KColors.routine, size: 20),
                      ],
                    ),
                    const Spacer(),
                    Text(pack.label,
                        style: TextStyle(color: label(pack), fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(pack.description,
                        maxLines: 2,
                        style: TextStyle(color: label(pack).withValues(alpha: 0.7), fontSize: 11)),
                  ],
                ),
              ),
            ),
        ],
      );
  }
}

/// When the newest backup was made, for the Backup & export row.
String _lastBackup(BuildContext context) {
  final backup = BackupScope.maybeOf(context) == null ? null : BackupScope.watch(context);
  final latest = backup?.latest;
  if (latest == null) return '';
  return fmtBackupDay(latest.at, now: ClockScope.of(context).now);
}

Future<void> _confirmErase(BuildContext context, AppState app) async {
  final sync = SyncScope.maybeOf(context);
  final backup = BackupScope.maybeOf(context);
  final hasBackups = backup?.list.isNotEmpty ?? false;
  var withBackups = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Erase all data?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This deletes everything OjasTrack keeps on this phone: your profile, plans, logs, '
                'photos and settings, and what you added or changed in Masters. It can’t be undone.'),
            if (sync?.signedIn ?? false) ...[
              const SizedBox(height: 10),
              const Text('Cloud sync turns off first. The copy on your server stays until you delete it '
                  'on the sync screen.'),
            ],
            if (hasBackups)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: withBackups,
                onChanged: (v) => setState(() => withBackups = v ?? false),
                title: const Text('Also delete the backups on this phone'),
                subtitle: const Text('Otherwise you can still restore one.'),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Erase', style: TextStyle(color: KColors.danger)),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  // Sign out of sync first, or the next sync would bring everything back.
  await sync?.signOut();
  await app.eraseEverything();
  // Afterwards, so no automatic backup starts again, and one being written
  // now is finished first and then deleted too.
  if (withBackups && backup != null) await backup.deleteAll();
}

Future<int?> _pickTime(BuildContext context, int minute) async {
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

Future<T?> _sheet<T>(BuildContext context, Widget Function(BuildContext, StateSetter) builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          12 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: GlassCard(
          radius: 28,
          blur: 28,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: StatefulBuilder(builder: builder),
        ),
      ),
    );

Widget _sheetTitle(BuildContext context, String title) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SheetHandle(),
        const SizedBox(height: 14),
        Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
      ],
    );

/// Returns the new value, NaN for "back to auto", or null if dismissed.
Future<double?> _numberSheet(
  BuildContext context,
  String title,
  double initial,
  double min,
  double max,
  double step,
  String unit, {
  double? autoValue,
}) {
  var value = initial.clamp(min, max).toDouble();
  return _sheet<double>(
    context,
    (context, setState) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sheetTitle(context, title),
        NumberSlider(
          label: autoValue == null ? title : 'Auto would be ${_num(autoValue)} $unit',
          value: value,
          min: min,
          max: max,
          step: step,
          unit: unit,
          onChanged: (v) => setState(() => value = v),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (autoValue != null)
              PillButton(
                label: 'Use auto',
                icon: Icons.auto_awesome_rounded,
                color: KColors.success,
                onTap: () => Navigator.pop(context, double.nan),
              ),
            const Spacer(),
            PillButton(
              label: 'Save',
              icon: Icons.check_rounded,
              color: KColors.routine,
              filled: true,
              onTap: () => Navigator.pop(context, value),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Returns the choice wrapped in a record so "null" can be a real choice.
Future<(T,)?> _choiceSheet<T>(
  BuildContext context,
  String title,
  List<T> options,
  T selected,
  String Function(T) label, {
  String Function(T)? subtitle,
  IconData Function(T)? icon,
}) =>
    _sheet<(T,)>(
      context,
      (context, setState) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sheetTitle(context, title),
          Flexible(
            child: SingleChildScrollView(
              child: ChoiceList<T>(
                options: options,
                selected: selected,
                title: label,
                subtitle: subtitle,
                icon: icon,
                dense: true,
                onSelected: (v) => Navigator.pop(context, (v,)),
              ),
            ),
          ),
        ],
      ),
    );

Future<String?> _textSheet(BuildContext context, String title, String initial) {
  final ctrl = TextEditingController(text: initial);
  return _sheet<String>(
    context,
    (context, setState) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sheetTitle(context, title),
        TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          style: context.text.titleLarge,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: PillButton(
            label: 'Save',
            icon: Icons.check_rounded,
            color: KColors.routine,
            filled: true,
            onTap: () => Navigator.pop(context, ctrl.text),
          ),
        ),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}
