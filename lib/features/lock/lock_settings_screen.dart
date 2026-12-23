import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../state/app_state.dart';
import '../profile/profile_inputs.dart' show PillChoice;
import 'authenticator.dart';
import 'lock_service.dart';
import 'pin_pad.dart';

String _afterLabel(int minutes) => minutes == 0 ? 'Immediately' : '$minutes min';

/// App lock settings: turn it on (choose a PIN, enter it again, then try
/// fingerprint or face), how soon it locks again, hiding the app in Recent
/// apps, changing the PIN, and turning it off once it’s confirmed to be you.
class LockSettingsScreen extends StatelessWidget {
  const LockSettingsScreen({super.key});

  /// Opens the screen with the app’s gentle fade and rise.
  static Route<void> route() => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const LockSettingsScreen(),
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
    AppScope.watch(context);
    final lock = LockScope.watch(context);
    final on = lock.enabled;
    final k = context.k;
    final pad = MediaQuery.paddingOf(context);

    final sections = <Widget>[
      Row(
        children: [
          Semantics(
            button: true,
            label: 'Back',
            excludeSemantics: true,
            child: GlassCard(
              radius: 22,
              padding: const EdgeInsets.all(11),
              onTap: () => Navigator.pop(context),
              child: Icon(Icons.arrow_back_rounded, color: k.ink, size: 22),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text('App lock', style: context.text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      _Hero(lock: lock),
      if (lock.supported) ...[
        if (lock.lostPin && !on)
          GlassCard(
            tint: KColors.protein,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const IconBubble(icon: Icons.info_outline_rounded, color: KColors.protein, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your PIN couldn’t be read on this phone, so app lock turned itself off. '
                    'Turn it on to choose a new one.',
                    style: context.text.bodySmall?.copyWith(color: k.ink),
                  ),
                ),
              ],
            ),
          ),
        if (on) ...[
          _Group('Lock after', [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: PillChoice<int>(
                options: LockService.afterChoices,
                selected: lock.lockAfterMin,
                label: _afterLabel,
                color: KColors.focus,
                onSelected: lock.setLockAfter,
              ),
            ),
            const _Note(
              'How long OjasTrack can sit in the background before it asks again. '
              'Screens it opens itself, like the camera or sharing, don’t count.',
            ),
          ]),
          _Group('PIN', [
            _Row(
              icon: Icons.password_rounded,
              color: KColors.routine,
              title: 'Change PIN',
              value: lock.pinLength == null ? null : '${lock.pinLength} digits',
              onTap: () => _changePin(context, lock),
            ),
            _Note(lock.ability.canPrompt
                ? 'Forgot it? Your phone’s screen lock opens OjasTrack too.'
                : 'Your PIN is the only way in on this phone, so keep it somewhere safe.'),
          ]),
        ],
        _Group('Privacy', [
          _ToggleRow(
            icon: Icons.visibility_off_rounded,
            color: KColors.study,
            title: 'Hide in Recent apps',
            subtitle: 'Shows a blank card there. Screenshots of OjasTrack are blocked too.',
            value: lock.hideInRecents,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              lock.setHideInRecents(v);
            },
          ),
        ]),
        if (on)
          _Group(null, [
            _Row(
              icon: Icons.lock_open_rounded,
              color: KColors.danger,
              title: 'Turn off app lock',
              onTap: () => _turnOff(context, lock),
            ),
          ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Your PIN stays on this phone as a salted hash, never as the digits, and it isn’t part of backups.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted),
          ),
        ),
      ],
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

/// Whether the lock is on and how it opens, with the main action.
class _Hero extends StatelessWidget {
  const _Hero({required this.lock});

  final LockService lock;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final on = lock.enabled;
    final (icon, color, title, body) = !lock.supported
        ? (
            Icons.phone_android_rounded,
            KColors.focus,
            'App lock works in the phone app',
            'There, fingerprint, face or a PIN keeps OjasTrack private when someone else has your phone.',
          )
        : !on
            ? (
                Icons.lock_outline_rounded,
                KColors.routine,
                'App lock is off',
                'Fingerprint, face or a PIN keeps your day private when someone else has your phone.',
              )
            : (
                Icons.lock_rounded,
                KColors.success,
                'App lock is on',
                switch (lock.ability) {
                  AuthAbility.biometrics => 'Fingerprint or face opens OjasTrack, and your PIN when they can’t.',
                  AuthAbility.deviceLock => 'Your phone’s screen lock opens OjasTrack, and so does your PIN.',
                  AuthAbility.none => 'Your PIN opens OjasTrack. This phone has no screen lock to use as well.',
                },
              );
    return GlassCard(
      tint: color,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBubble(icon: icon, color: color, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(body, style: context.text.bodyMedium?.copyWith(color: k.inkMuted)),
          if (lock.supported) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              // Tall enough to be an easy tap.
              child: SizedBox(
                height: 44,
                child: on
                    ? PillButton(
                        label: 'Lock now',
                        icon: Icons.lock_rounded,
                        color: KColors.success,
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          lock.lockNow();
                        },
                      )
                    : PillButton(
                        label: 'Turn on',
                        icon: Icons.lock_rounded,
                        color: KColors.routine,
                        filled: true,
                        onTap: () => _turnOn(context),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> _turnOn(BuildContext context) async {
  HapticFeedback.selectionClick();
  await showGlassSheet<bool>(context, tall: true, tint: KColors.routine, builder: (_) => const _NewPinSheet(turningOn: true));
}

Future<void> _changePin(BuildContext context, LockService lock) async {
  if (!await _confirmItsYou(context, lock, 'Confirm it’s you to change your PIN')) return;
  if (!context.mounted) return;
  final done = await showGlassSheet<bool>(
    context,
    tall: true,
    tint: KColors.routine,
    builder: (_) => const _NewPinSheet(turningOn: false),
  );
  if (done == true && context.mounted) showKSnack(context, 'PIN changed', icon: Icons.password_rounded);
}

Future<void> _turnOff(BuildContext context, LockService lock) async {
  if (!await _confirmItsYou(context, lock, 'Confirm it’s you to turn off app lock')) return;
  await lock.turnOff();
  if (context.mounted) showKSnack(context, 'App lock is off', icon: Icons.lock_open_rounded);
}

/// The phone’s prompt first; if it can’t help or is closed, the app PIN.
Future<bool> _confirmItsYou(BuildContext context, LockService lock, String reason) async {
  HapticFeedback.selectionClick();
  if (lock.ability.canPrompt && await lock.confirmWithBiometrics(reason) == AuthOutcome.success) return true;
  if (!context.mounted) return false;
  final ok = await showGlassSheet<bool>(context, tall: true, builder: (_) => const _CheckPinSheet());
  return ok ?? false;
}

/// "Enter your PIN" to confirm it’s you before a change to the lock.
class _CheckPinSheet extends StatelessWidget {
  const _CheckPinSheet();

  @override
  Widget build(BuildContext context) {
    final lock = LockScope.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('Enter your PIN', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('To confirm it’s you.', style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
          const SizedBox(height: 22),
          Center(
            child: PinCheckView(lock: lock, keySize: 64, onRight: () => Navigator.pop(context, true)),
          ),
        ],
      ),
    );
  }
}

enum _Step { choose, confirm, trying, done }

/// Choosing a PIN: type it, type it again, then (when turning the lock on)
/// a first try of fingerprint or face so you know it works.
class _NewPinSheet extends StatefulWidget {
  const _NewPinSheet({required this.turningOn});

  final bool turningOn;

  @override
  State<_NewPinSheet> createState() => _NewPinSheetState();
}

class _NewPinSheetState extends State<_NewPinSheet> {
  _Step _step = _Step.choose;
  String _first = '';
  String? _message;
  bool _switching = false;
  bool _worked = false;
  Timer? _back;

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  Future<bool> _chosen(String pin) async {
    setState(() {
      _first = pin;
      _message = null;
      _step = _Step.confirm;
    });
    return true;
  }

  Future<bool> _confirmed(String pin) async {
    if (pin != _first) {
      // Let the pad shake, then start over.
      setState(() => _switching = true);
      _back = Timer(const Duration(milliseconds: 520), () {
        if (!mounted) return;
        setState(() {
          _switching = false;
          _step = _Step.choose;
          _message = 'Those didn’t match. Choose a PIN again.';
        });
      });
      return false;
    }
    final lock = LockScope.of(context);
    try {
      if (widget.turningOn) {
        await lock.turnOn(pin);
      } else {
        await lock.changePin(pin);
      }
    } on Object catch (e) {
      debugPrint('Could not save the PIN: $e');
      if (mounted) {
        setState(() {
          _step = _Step.choose;
          _message = 'Couldn’t save the PIN. Try again.';
        });
      }
      return false;
    }
    if (!mounted) return true;
    if (!widget.turningOn) {
      Navigator.pop(context, true);
      return true;
    }
    if (lock.ability.canPrompt) {
      setState(() => _step = _Step.trying);
      final outcome = await lock.confirmWithBiometrics(lock.ability == AuthAbility.biometrics
          ? 'Check that your fingerprint or face opens OjasTrack'
          : 'Check that your phone’s screen lock opens OjasTrack');
      _worked = outcome == AuthOutcome.success;
    }
    if (mounted) setState(() => _step = _Step.done);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final lock = LockScope.watch(context);
    final k = context.k;
    final bio = lock.ability == AuthAbility.biometrics;
    final (title, subtitle) = switch (_step) {
      _Step.choose => (
          widget.turningOn ? 'Choose a PIN' : 'Choose a new PIN',
          lock.ability.canPrompt
              ? '4 to 6 digits. It opens OjasTrack when ${bio ? 'fingerprint or face' : 'the screen lock'} can’t.'
              : '4 to 6 digits. It opens OjasTrack.',
        ),
      _Step.confirm => ('Enter it again', 'To be sure it’s the one you meant.'),
      _Step.trying => (
          bio ? 'Now your fingerprint or face' : 'Now your phone’s screen lock',
          'Your phone asks in a moment, to check it opens OjasTrack.',
        ),
      _Step.done => (
          'App lock is on',
          _worked
              ? bio
                  ? 'Your fingerprint or face opens OjasTrack. Your PIN works when they can’t.'
                  : 'Your phone’s screen lock opens OjasTrack. Your PIN works too.'
              : lock.ability.canPrompt
                  ? 'Your PIN opens OjasTrack. ${bio ? 'Fingerprint or face' : 'The screen lock'} can be tried again on the lock screen.'
                  : 'Your PIN opens OjasTrack.',
        ),
    };

    final Widget body = switch (_step) {
      _Step.choose => PinEntry(
          key: const ValueKey('choose'),
          keySize: 64,
          message: _message,
          messageColor: _message == null ? null : KColors.danger,
          onSubmit: _chosen,
        ),
      _Step.confirm => PinEntry(
          key: const ValueKey('confirm'),
          keySize: 64,
          length: _first.length,
          enabled: !_switching,
          onSubmit: _confirmed,
        ),
      _Step.trying => Padding(
          key: const ValueKey('trying'),
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const PulsingDot(color: KColors.routine, size: 64),
              Icon(bio ? Icons.fingerprint_rounded : Icons.screen_lock_portrait_rounded, size: 44, color: Colors.white),
            ],
          ),
        ),
      _Step.done => Padding(
          key: const ValueKey('done'),
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.6, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutBack,
                builder: (context, s, child) => Transform.scale(scale: s, child: child),
                child: const IconBubble(icon: Icons.verified_user_rounded, color: KColors.success, size: 84),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: PillButton(
                  label: 'Done',
                  color: KColors.success,
                  filled: true,
                  onTap: () => Navigator.pop(context, true),
                ),
              ),
            ],
          ),
        ),
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            layoutBuilder: (current, previous) =>
                Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
            child: Column(
              key: ValueKey(_step),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(subtitle, style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: body,
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 8),
              child: Text(title!.toUpperCase(),
                  style: context.text.labelMedium?.copyWith(
                    color: context.k.inkMuted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  )),
            ),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ],
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.color, required this.title, required this.onTap, this.value});

  final IconData icon;
  final Color color;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                IconBubble(icon: icon, color: color, size: 36),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: context.text.titleSmall)),
                if (value != null)
                  Text(value!, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Icon(Icons.chevron_right_rounded, color: context.k.inkMuted),
              ],
            ),
          ),
        ),
      );
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              IconBubble(icon: icon, color: color, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.titleSmall),
                    Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                  ],
                ),
              ),
              Switch(value: value, activeThumbColor: color, onChanged: onChanged),
            ],
          ),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Text(text, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
      );
}
