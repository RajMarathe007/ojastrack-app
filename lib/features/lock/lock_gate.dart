import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../profile/profile_inputs.dart' show OjasLogo;
import 'authenticator.dart';
import 'lock_service.dart';
import 'pin_pad.dart';

/// Wraps the whole app (MaterialApp’s builder). While the app is locked it
/// stays alive underneath, blurred away and out of reach of taps, focus and
/// screen readers, under the lock screen; unlocking clears the blur. Without
/// a [LockScope], or where the lock is not offered, it shows the app as is.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with SingleTickerProviderStateMixin {
  /// 0 while locked, running to 1 as the lock fades away.
  late final AnimationController _reveal =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 520), value: 1);
  bool _locked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locked = LockScope.maybeWatch(context)?.locked ?? false;
    if (locked == _locked) return;
    _locked = locked;
    if (locked) {
      // Covered at once: the first frame back shows nothing of the app.
      _reveal.value = 0;
    } else {
      _reveal.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = LockScope.maybeWatch(context);
    if (lock == null || !lock.supported) return widget.child;
    final locked = lock.locked;
    // The same wrappers whether locked or not, so the app keeps its state.
    final app = ExcludeFocus(
      excluding: locked,
      child: TickerMode(enabled: !locked, child: widget.child),
    );
    final screen = _LockScreen(lock: lock);
    return AnimatedBuilder(
      animation: _reveal,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_reveal.value);
        final covered = _reveal.value < 1;
        final sigma = 32 * (1 - t);
        return Stack(
          children: [
            ExcludeSemantics(
              excluding: covered,
              child: IgnorePointer(
                ignoring: covered,
                child: ImageFiltered(
                  enabled: sigma > 0.05,
                  imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                  child: app,
                ),
              ),
            ),
            if (covered)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !locked,
                  child: Opacity(
                    opacity: 1 - t,
                    child: Transform.scale(scale: 1 + 0.06 * t, child: screen),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The logo, "OjasTrack is locked" and the way in: the phone’s prompt
/// (started by itself when the screen appears) or the app PIN on a glassy
/// number pad.
class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.lock});

  final LockService lock;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  late final AppLifecycleListener _life;

  /// Whether the phone’s prompt may start by itself: once when the screen
  /// appears, and again each time the app comes back from the background
  /// (not when the prompt itself closes, or it would keep coming back, and
  /// not right after Lock now, or face unlock would undo it at once).
  bool _armed = true;
  bool _pad = false;

  /// Why the PIN is needed, after the phone’s prompt couldn’t help.
  String? _note;

  LockService get _lock => widget.lock;

  @override
  void initState() {
    super.initState();
    _armed = !_lock.lockedByHand;
    _life = AppLifecycleListener(onShow: () => _armed = true, onResume: _autoPrompt);
    _lock.addListener(_onLock);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoPrompt());
  }

  @override
  void dispose() {
    _life.dispose();
    _lock.removeListener(_onLock);
    super.dispose();
  }

  /// What the phone can check with may only be known after the screen
  /// shows: try the prompt once it is.
  void _onLock() => WidgetsBinding.instance.addPostFrameCallback((_) => _autoPrompt());

  void _autoPrompt() {
    if (!mounted || !_armed || _pad || !_lock.locked || !_lock.ability.canPrompt) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _armed = false;
    // A prompt that is still up (the phone shows it again after a trip
    // away) counts as this one, so closing it doesn't start another.
    if (!_lock.authenticating) _prompt();
  }

  Future<void> _prompt() async {
    if (_lock.authenticating) return;
    setState(() => _note = null);
    final outcome = await _lock.unlockWithBiometrics();
    if (!mounted) return;
    final device = _lock.ability == AuthAbility.deviceLock;
    final what = device ? 'Your phone’s screen lock' : 'Fingerprint and face';
    // One sentence a line, so the way forward stands on its own.
    switch (outcome) {
      case AuthOutcome.lockedOut:
        HapticFeedback.heavyImpact();
        setState(() {
          _note = '$what ${device ? 'is' : 'are'} paused for now.\nUse your PIN.';
          _pad = true;
        });
      case AuthOutcome.unavailable:
        setState(() {
          _note = '$what can’t be used now.\nUse your PIN.';
          _pad = true;
        });
      case AuthOutcome.success:
      case AuthOutcome.cancelled:
        break;
    }
  }

  void _openPad() {
    HapticFeedback.selectionClick();
    setState(() => _pad = true);
  }

  @override
  Widget build(BuildContext context) {
    final lock = _lock;
    final k = context.k;
    final media = MediaQuery.of(context);
    final ability = lock.ability;
    final bio = ability == AuthAbility.biometrics;
    final subtitle = _pad
        ? _note ?? 'Enter your PIN'
        : switch (ability) {
            AuthAbility.biometrics => 'Use your fingerprint or face, or your PIN.',
            AuthAbility.deviceLock => 'Use your phone’s screen lock, or your PIN.',
            AuthAbility.none => 'Enter your PIN to open it.',
          };

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'OjasTrack is locked',
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [for (final c in k.gradient) c.withValues(alpha: 0.6)],
            ),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final height = box.maxHeight - media.padding.vertical;
              // Keys shrink on short screens and with large text.
              final keySize = ((height - 470) / 5).clamp(54.0, 76.0);
              final logo = _pad ? (height < 720 ? 64.0 : 88.0) : 132.0;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, media.padding.top + 12, 24, media.padding.bottom + 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: (height - 32).clamp(0, double.infinity)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          SizedBox(height: _pad ? height * 0.02 : height * 0.12),
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: logo),
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                            builder: (context, size, _) => OjasLogo(size: size),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            'OjasTrack is locked',
                            textAlign: TextAlign.center,
                            style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            child: Text(
                              subtitle,
                              key: ValueKey(subtitle),
                              textAlign: TextAlign.center,
                              style: context.text.bodyLarge?.copyWith(color: k.inkMuted),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: SlideTransition(
                              position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(anim),
                              child: child,
                            ),
                          ),
                          child: _pad
                              ? PinCheckView(
                                  key: const ValueKey('pad'),
                                  lock: lock,
                                  unlock: true,
                                  keySize: keySize,
                                  onRight: () {},
                                  extraKey: ability.canPrompt
                                      ? PinExtraKey(
                                          icon: bio ? Icons.fingerprint_rounded : Icons.screen_lock_portrait_rounded,
                                          label: bio ? 'Use fingerprint or face' : 'Use your phone’s screen lock',
                                          onTap: _prompt,
                                        )
                                      : null,
                                )
                              : Column(
                                  key: const ValueKey('actions'),
                                  children: [
                                    _UnlockButton(
                                      icon: !ability.canPrompt
                                          ? Icons.dialpad_rounded
                                          : bio
                                              ? Icons.fingerprint_rounded
                                              : Icons.lock_open_rounded,
                                      label: ability.canPrompt ? 'Unlock' : 'Enter PIN',
                                      onTap: lock.authenticating ? null : (ability.canPrompt ? _prompt : _openPad),
                                    ),
                                    const SizedBox(height: 10),
                                    if (ability.canPrompt)
                                      TextButton(
                                        onPressed: _openPad,
                                        style: TextButton.styleFrom(
                                          foregroundColor: k.ink,
                                          minimumSize: const Size(120, 48),
                                          shape: const StadiumBorder(),
                                        ),
                                        child: Text('Use PIN',
                                            style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                      )
                                    else
                                      const SizedBox(height: 48),
                                    SizedBox(height: height * 0.04),
                                  ],
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The big way in: a glowing pill.
class _UnlockButton extends StatelessWidget {
  const _UnlockButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: [
            BoxShadow(color: KColors.routine.withValues(alpha: 0.38), blurRadius: 26, offset: const Offset(0, 10)),
          ],
        ),
        child: Material(
          color: KColors.routine,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 220, minHeight: 58),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: Colors.white, size: 26),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        style: context.text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
