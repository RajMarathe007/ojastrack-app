import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import 'lock_service.dart';
import 'pin_store.dart';

/// Shakes its child sideways whenever [trigger] changes, the way a phone
/// says no to a wrong PIN.
class Shake extends StatefulWidget {
  const Shake({super.key, required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));

  @override
  void didUpdateWidget(Shake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger != oldWidget.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value;
          return Transform.translate(offset: Offset(math.sin(t * math.pi * 6) * 16 * (1 - t), 0), child: child);
        },
        child: widget.child,
      );
}

/// One dot per digit of the PIN, filled as you type.
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.slots, required this.filled, required this.color});

  /// Dots shown.
  final int slots;

  /// Digits typed so far.
  final int filled;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Semantics(
      label: '$filled of $slots digits entered',
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < slots; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox.square(
                dimension: 16,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    width: i < filled ? 16 : 12,
                    height: i < filled ? 16 : 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < filled ? color : Colors.transparent,
                      border: Border.all(color: i < filled ? color : k.inkMuted.withValues(alpha: 0.6), width: 1.6),
                      // Every dot keeps its glow and only its color fades:
                      // the pop overshoots, and a glow scaled past nothing
                      // would get a negative blur.
                      boxShadow: [
                        BoxShadow(color: color.withValues(alpha: i < filled ? 0.45 : 0), blurRadius: 10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The key at the bottom left of the pad: fingerprint on the lock screen.
class PinExtraKey {
  const PinExtraKey({required this.icon, required this.label, required this.onTap});

  final IconData icon;

  /// Read out by screen readers.
  final String label;
  final VoidCallback onTap;
}

/// Dots and a glassy number pad that collect a PIN. With a [length] it
/// checks as soon as that many digits are in; without one (choosing a new
/// PIN) the Next key takes 4 to 6 digits. A wrong PIN shakes the pad and
/// clears it. Hardware keyboards work too.
class PinEntry extends StatefulWidget {
  const PinEntry({
    super.key,
    required this.onSubmit,
    this.length,
    this.enabled = true,
    this.color = KColors.routine,
    this.message,
    this.messageColor,
    this.extraKey,
    this.keySize = 72,
  });

  /// Called with the PIN; resolves to true when it’s accepted.
  final Future<bool> Function(String pin) onSubmit;
  final int? length;
  final bool enabled;
  final Color color;

  /// A line under the dots: wrong tries, a wait, a hint.
  final String? message;
  final Color? messageColor;
  final PinExtraKey? extraKey;
  final double keySize;

  @override
  State<PinEntry> createState() => _PinEntryState();
}

class _PinEntryState extends State<PinEntry> {
  final _focus = FocusNode(debugLabel: 'PIN pad');
  String _pin = '';
  bool _busy = false;
  int _shakes = 0;

  int get _max => widget.length ?? PinStore.maxLength;
  bool get _canType => widget.enabled && !_busy;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _type(String digit) {
    if (!_canType || _pin.length >= _max) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += digit);
    if (_pin.length == _max) _submit();
  }

  void _delete() {
    if (!_canType || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (!_canType || _pin.length < PinStore.minLength) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      ok = await widget.onSubmit(_pin);
    } on Object catch (e) {
      // Whoever checks the PIN says what went wrong; the pad mustn’t freeze.
      debugPrint('The PIN was not taken: $e');
    }
    if (!mounted) return;
    if (ok) {
      HapticFeedback.lightImpact();
      setState(() => _busy = false);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _busy = false;
      _pin = '';
      _shakes++;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final char = event.character;
    if (char != null && char.length == 1 && '0123456789'.contains(char)) {
      _type(char);
    } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
    } else if (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (widget.length == null) _submit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final size = widget.keySize;
    final gap = size * 0.3;
    final choosing = widget.length == null;
    // Choosing: four dots to start with, one more to show there’s room.
    final slots = choosing ? math.min(PinStore.maxLength, math.max(PinStore.minLength, _pin.length + 1)) : _max;
    final next = _pin.length >= PinStore.minLength && _canType;
    final extra = widget.extraKey;
    // While the PIN rests (a wait after wrong tries) its keys fade back; the
    // fingerprint key stays bright, as it still works.
    final dim = !widget.enabled;

    Widget digit(String d) => _PadKey(
          size: size,
          enabled: _canType,
          dim: dim,
          onTap: () => _type(d),
          child: Text(d, style: numberStyle(context, size * 0.4, weight: FontWeight.w600)),
        );

    final left = choosing
        ? _PadKey(
            size: size,
            enabled: next,
            dim: dim,
            filled: next ? widget.color : null,
            label: 'Next',
            onTap: _submit,
            child: Icon(Icons.arrow_forward_rounded, size: size * 0.4, color: next ? Colors.white : k.inkMuted),
          )
        : extra == null
            ? SizedBox.square(dimension: size)
            : _PadKey(
                size: size,
                plain: true,
                enabled: !_busy,
                label: extra.label,
                onTap: extra.onTap,
                child: Icon(extra.icon, size: size * 0.46, color: widget.color),
              );
    final delete = _PadKey(
      size: size,
      plain: true,
      enabled: _canType && _pin.isNotEmpty,
      dim: dim,
      label: 'Delete',
      onTap: _delete,
      child: Icon(Icons.backspace_outlined, size: size * 0.34, color: k.ink),
    );

    Widget row(List<Widget> keys) => Padding(
          padding: EdgeInsets.only(top: gap * 0.6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, key) in keys.indexed) ...[if (i > 0) SizedBox(width: gap), key],
            ],
          ),
        );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Shake(
        trigger: _shakes,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PinDots(slots: slots, filled: _pin.length, color: widget.color),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    widget.message ?? '',
                    key: ValueKey(widget.message),
                    textAlign: TextAlign.center,
                    style: context.text.bodyMedium?.copyWith(
                      color: widget.messageColor ?? k.inkMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            row([digit('1'), digit('2'), digit('3')]),
            row([digit('4'), digit('5'), digit('6')]),
            row([digit('7'), digit('8'), digit('9')]),
            row([left, digit('0'), delete]),
          ],
        ),
      ),
    );
  }
}

/// A round key: frosted glass for digits, bare for icons.
class _PadKey extends StatelessWidget {
  const _PadKey({
    required this.size,
    required this.onTap,
    required this.child,
    this.enabled = true,
    this.dim = false,
    this.plain = false,
    this.filled,
    this.label,
  });

  final double size;
  final VoidCallback onTap;
  final Widget child;
  final bool enabled;

  /// Faded back while the whole pad rests.
  final bool dim;

  /// No glass: for the delete and fingerprint keys.
  final bool plain;

  /// A solid accent (the Next key once it can be pressed).
  final Color? filled;

  /// For icon keys, read out by screen readers.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final fill = filled ?? (plain ? Colors.transparent : Color.alphaBlend(k.glassFill, k.glassFill));
    final key = SizedBox.square(
      dimension: size,
      child: Material(
        color: fill,
        shape: CircleBorder(side: BorderSide(color: plain || filled != null ? Colors.transparent : k.glassBorder)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: Center(child: child),
        ),
      ),
    );
    final faded = AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: dim
          ? 0.4
          : enabled || !plain
              ? 1
              : 0.35,
      child: key,
    );
    return label == null
        ? faded
        : Semantics(button: true, enabled: enabled, label: label, excludeSemantics: true, child: faded);
  }
}

/// The app PIN pad with what the lock answers: how many tries are left
/// before a wait, and a countdown while there is one.
class PinCheckView extends StatefulWidget {
  const PinCheckView({
    super.key,
    required this.lock,
    required this.onRight,
    this.unlock = false,
    this.extraKey,
    this.keySize = 72,
    this.color = KColors.routine,
  });

  final LockService lock;

  /// Opens the app when the PIN is right (the lock screen); otherwise it
  /// only confirms it’s you (settings).
  final bool unlock;
  final VoidCallback onRight;
  final PinExtraKey? extraKey;
  final double keySize;
  final Color color;

  @override
  State<PinCheckView> createState() => _PinCheckViewState();
}

class _PinCheckViewState extends State<PinCheckView> {
  DateTime? _waitUntil;
  String? _message;

  @override
  void initState() {
    super.initState();
    _readWait();
  }

  /// A wait left from earlier wrong tries shows from the start.
  Future<void> _readWait() async {
    try {
      final until = await widget.lock.pinWait();
      if (mounted && until != null) setState(() => _waitUntil = until);
    } on Object catch (e) {
      debugPrint('Could not read the PIN wait: $e');
    }
  }

  Future<bool> _submit(String pin) async {
    final lock = widget.lock;
    final PinCheck result;
    try {
      result = widget.unlock ? await lock.unlockWithPin(pin) : await lock.checkPin(pin);
    } on Object catch (e) {
      // The phone’s secure storage failed, so there is no answer to give.
      debugPrint('Could not check the PIN: $e');
      if (mounted) setState(() => _message = 'Couldn’t check the PIN. Try again.');
      return false;
    }
    if (!mounted) return result.ok;
    switch (result.status) {
      case PinStatus.right:
        setState(() => _message = null);
        widget.onRight();
        return true;
      case PinStatus.wrong:
        final n = result.triesLeft;
        setState(() {
          _waitUntil = result.waitUntil;
          _message = result.waitUntil != null
              ? null
              : 'Wrong PIN. $n more ${n == 1 ? 'try' : 'tries'} before a short wait.';
        });
      case PinStatus.waiting:
        setState(() => _waitUntil = result.waitUntil);
      case PinStatus.noPin:
        setState(() => _message = 'There’s no PIN to check. Use the phone’s unlock.');
    }
    return false;
  }

  /// "28 s", then "4:05" for longer waits; part of a second counts as one.
  static String _left(Duration d) {
    final s = (d.inMilliseconds + 999) ~/ 1000;
    return s < 60 ? '$s s' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime>(
        valueListenable: widget.lock.clock.seconds,
        builder: (context, _, _) {
          final now = widget.lock.clock.now;
          final until = _waitUntil;
          final waiting = until != null && now.isBefore(until);
          final length = widget.lock.pinLength;
          return PinEntry(
            length: length ?? PinStore.minLength,
            enabled: !waiting && length != null,
            color: widget.color,
            keySize: widget.keySize,
            extraKey: widget.extraKey,
            message: waiting ? 'Too many tries. Try again in ${_left(until.difference(now))}.' : _message,
            messageColor: waiting || _message != null ? KColors.danger : null,
            onSubmit: _submit,
          );
        },
      );
}
