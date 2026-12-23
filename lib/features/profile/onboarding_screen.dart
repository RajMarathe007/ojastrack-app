import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/art/ojas_mark.dart';
import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/motion.dart';
import '../../data/db/database.dart';
import '../../domain/profile_enums.dart';
import '../../domain/settings.dart';
import '../../domain/sun.dart';
import '../../domain/targets.dart';
import '../../state/app_state.dart';
import '../dev/time_preview_sheet.dart';
import 'profile_inputs.dart';

/// Answers collected during onboarding.
class _Draft {
  String name = '';
  double weightKg = 70;
  double heightCm = 170;
  double age = 28;
  Sex? sex;
  Goal goal = Goal.maintain;
  ActivityLevel activity = ActivityLevel.moderate;
  int wakeMin = 6 * 60 + 30;
  int sleepMin = 22 * 60 + 30;
  SkyPlace place = skyPlaces.first;

  DailyTargets get targets => TargetCalculator.compute(
        weightKg: weightKg,
        heightCm: heightCm,
        age: age.round(),
        sex: sex,
        goal: goal,
        activity: activity,
      );

  ProfilesCompanion toCompanion() => ProfilesCompanion.insert(
        name: name.trim(),
        weightKg: weightKg,
        heightCm: Value(heightCm),
        birthYear: Value(DateTime.now().year - age.round()),
        sex: Value(sex),
        goal: goal,
        activityLevel: activity,
        wakeMin: Value(wakeMin),
        sleepMin: Value(sleepMin),
      );
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const _steps = 5;
  final _draft = _Draft();
  final _nameCtrl = TextEditingController();
  // Debug builds can open a given step with ?step=3 (Chrome preview).
  late int _step = kShowTimePreview
      ? (int.tryParse(Uri.base.queryParameters['step'] ?? '') ?? 0).clamp(0, _steps - 1)
      : 0;
  late final _pages = PageController(initialPage: _step);
  bool _saving = false;

  @override
  void dispose() {
    _pages.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  bool get _canContinue => _step != 0 || _draft.name.trim().isNotEmpty;

  void _go(int step) {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() => _step = step);
    _pages.animateToPage(step,
        duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic);
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    HapticFeedback.heavyImpact();
    final app = AppScope.read(context);
    await app.setPlace(_draft.place);
    await app.createProfile(_draft.toCompanion());
  }

  void _update(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        child: Padding(
          padding: EdgeInsets.only(top: pad.top + 12, bottom: pad.bottom + 16),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    for (var i = 0; i < _steps; i++)
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 400),
                          height: 4,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: i <= _step ? k.ink.withValues(alpha: 0.8) : k.track,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _welcome(context),
                    _body(context),
                    _goal(context),
                    _rhythm(context),
                    _reveal(context),
                  ],
                ),
              ),
              if (_step >= 1 && _step <= 3)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          PulsingDot(color: k.glow, size: 6),
                          Text('Calculating your targets live',
                              style: context.text.labelMedium?.copyWith(color: k.inkMuted)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TargetsPreview(targets: _draft.targets),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    if (_step > 0)
                      TextButton.icon(
                        onPressed: () => _go(_step - 1),
                        icon: Icon(Icons.arrow_back_rounded, color: k.inkMuted),
                        label: Text('Back', style: TextStyle(color: k.inkMuted)),
                      ),
                    const Spacer(),
                    _PrimaryButton(
                      label: _step == _steps - 1 ? 'Start my day' : 'Continue',
                      icon: _step == _steps - 1 ? Icons.wb_sunny_rounded : Icons.arrow_forward_rounded,
                      busy: _saving,
                      enabled: _canContinue,
                      onTap: _step == _steps - 1 ? _finish : () => _go(_step + 1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
        children: [
          for (final (i, c) in children.indexed) StaggeredEntrance(index: i, child: c),
        ],
      );

  Widget _heading(BuildContext context, String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(subtitle, style: context.text.bodyMedium?.copyWith(color: context.k.inkMuted)),
          ],
        ),
      );

  Widget _welcome(BuildContext context) {
    final k = context.k;
    return _page([
      const SizedBox(height: 24),
      const Center(child: LivingOjasMark(size: 150)),
      const SizedBox(height: 24),
      Center(
        child: Text('OjasTrack',
            style: context.text.displayMedium?.copyWith(fontWeight: FontWeight.w700)),
      ),
      Center(
        child: Text('Energy and rhythm, every day.',
            style: context.text.titleMedium?.copyWith(color: k.inkMuted)),
      ),
      const SizedBox(height: 40),
      Text('What should we call you?', style: context.text.titleMedium),
      const SizedBox(height: 10),
      GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: TextField(
          controller: _nameCtrl,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          style: context.text.titleLarge,
          decoration: InputDecoration(
            border: InputBorder.none,
            counterText: '',
            hintText: 'Your name',
            hintStyle: context.text.titleLarge?.copyWith(color: k.inkMuted.withValues(alpha: 0.6)),
          ),
          onChanged: (v) => _update(() => _draft.name = v),
          onSubmitted: (_) => _canContinue ? _go(1) : null,
        ),
      ),
    ]);
  }

  Widget _body(BuildContext context) => _page([
        _heading(context, 'About your body',
            'Used only on this phone to calculate your protein, water and calories.'),
        NumberSlider(
          label: 'Weight',
          value: _draft.weightKg,
          min: 30,
          max: 200,
          step: 0.5,
          unit: 'kg',
          onChanged: (v) => _update(() => _draft.weightKg = v),
        ),
        const SizedBox(height: 12),
        NumberSlider(
          label: 'Height',
          value: _draft.heightCm,
          min: 120,
          max: 220,
          step: 1,
          unit: 'cm',
          color: KColors.water,
          onChanged: (v) => _update(() => _draft.heightCm = v),
        ),
        const SizedBox(height: 12),
        NumberSlider(
          label: 'Age',
          value: _draft.age,
          min: 13,
          max: 90,
          step: 1,
          unit: 'years',
          color: KColors.protein,
          onChanged: (v) => _update(() => _draft.age = v),
        ),
        const SizedBox(height: 16),
        Text('Sex (for the calorie formula)', style: context.text.labelLarge),
        const SizedBox(height: 8),
        PillChoice<Sex?>(
          options: const [Sex.male, Sex.female, null],
          selected: _draft.sex,
          label: (s) => s?.label ?? 'Prefer not to say',
          onSelected: (s) => _update(() => _draft.sex = s),
        ),
      ]);

  Widget _goal(BuildContext context) => _page([
        _heading(context, 'Your goal', 'OjasTrack tunes your protein and calories to it.'),
        ChoiceList<Goal>(
          options: Goal.values,
          selected: _draft.goal,
          title: (g) => g.label,
          subtitle: (g) => g.description,
          icon: goalIcon,
          color: KColors.workout,
          onSelected: (g) => _update(() => _draft.goal = g),
        ),
        const SizedBox(height: 10),
        Text('How active are you?', style: context.text.titleMedium),
        const SizedBox(height: 10),
        ChoiceList<ActivityLevel>(
          options: ActivityLevel.values,
          selected: _draft.activity,
          title: (a) => a.label,
          subtitle: (a) => a.description,
          icon: activityIcon,
          dense: true,
          onSelected: (a) => _update(() => _draft.activity = a),
        ),
      ]);

  Widget _rhythm(BuildContext context) {
    final k = context.k;
    final sleep = Duration(minutes: (_draft.wakeMin - _draft.sleepMin) % 1440);
    final sun = Sun.day(DateTime.now(), _draft.place.lat, _draft.place.lon);
    return _page([
      _heading(context, 'Your daily rhythm', 'Your day is built around when you wake and sleep.'),
      TimeTile(
        label: 'I wake up at',
        icon: Icons.wb_twilight,
        minute: _draft.wakeMin,
        color: KColors.protein,
        onChanged: (m) => _update(() => _draft.wakeMin = m),
      ),
      const SizedBox(height: 10),
      TimeTile(
        label: 'I go to sleep at',
        icon: Icons.bedtime_rounded,
        minute: _draft.sleepMin,
        onChanged: (m) => _update(() => _draft.sleepMin = m),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8, left: 4),
        child: Text('That gives you ${fmtDuration(sleep)} of sleep.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
      ),
      const SizedBox(height: 22),
      Text('Where are you?', style: context.text.titleMedium),
      Text('Living Sky matches your app to the real sun here. No GPS needed.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
      const SizedBox(height: 10),
      PillChoice<SkyPlace>(
        options: skyPlaces,
        selected: _draft.place,
        label: (p) => p.name,
        color: KColors.water,
        onSelected: (p) {
          _update(() => _draft.place = p);
          ClockScope.of(context).setPlace(p);
        },
      ),
      const SizedBox(height: 12),
      GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.wb_sunny_rounded, color: Color(0xFFFFB547)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'In ${_draft.place.name} today: sunrise ${fmtTime(sun.sunrise)}, '
                'sunset ${fmtTime(sun.sunset)}.',
                style: context.text.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _reveal(BuildContext context) {
    final k = context.k;
    final t = _draft.targets;
    final (lo, hi) = TargetCalculator.proteinRange[_draft.goal]!;
    return _page([
      const SizedBox(height: 8),
      const Center(child: LivingOjasMark(size: 90)),
      const SizedBox(height: 16),
      Center(
        child: Text('Your daily targets, ${_draft.name.trim()}',
            textAlign: TextAlign.center,
            style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 20),
      TargetsPreview(targets: t, large: true),
      const SizedBox(height: 18),
      GlassCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Why(Icons.restaurant_rounded, KColors.protein,
                'Protein: ${lo.toStringAsFixed(1)}–${hi.toStringAsFixed(1)} g per kg for "${_draft.goal.label}", tuned to how active you are.'),
            _Why(Icons.water_drop_rounded, KColors.water,
                'Water: 35 ml per kg. OjasTrack adds about 500 ml per hour on training days.'),
            _Why(Icons.local_fire_department_rounded, KColors.workout,
                'Calories: Mifflin-St Jeor × your activity, adjusted for your goal'
                '${t.carbsG == null ? '' : ' (${t.carbsG} g carbs · ${t.fatG} g fat)'}.'),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Center(
        child: Text('You can change any of these in Settings.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
      ),
    ]);
  }
}

class _Why extends StatelessWidget {
  const _Why(this.icon, this.color, this.text);

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: context.text.bodyMedium)),
          ],
        ),
      );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.enabled = true,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;
  final bool busy;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(colors: [KColors.routine, KColors.water]),
            boxShadow: [
              BoxShadow(
                color: KColors.routine.withValues(alpha: 0.4),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(30),
              onTap: enabled && !busy ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        style: numberStyle(context, 17, color: Colors.white, weight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(icon, color: Colors.white, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
