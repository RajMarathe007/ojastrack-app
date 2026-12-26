import '../lock/lock_service.dart' show LockScope;
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glass_sheet.dart';
import '../../core/widgets/motion.dart';
import '../../domain/activity_types.dart';
import '../../domain/prep_types.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training_types.dart';
import '../../domain/voice_intents.dart';
import '../../domain/water_sizes.dart';
import '../../state/app_state.dart';
import '../masters/masters_controller.dart';
import '../meals/meal_sheets.dart' show slotIcon;
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart' show KCategoryStyle;
import 'speech_input.dart';
import 'voice_actions.dart';

/// Opens voice logging: say (or type) what you did, check what was
/// understood, then add it all at once, with Undo.
///
/// [speech] stands in for the phone's recogniser (tests, screenshots); by
/// default the sheet makes its own. With [listenNow] the microphone starts
/// as the sheet opens, since opening it is already asking to talk. With
/// [addWhenHeard] (opened from a tile, a shortcut or a widget) what you say
/// goes in by itself after a short countdown ([voiceAutoAddSeconds]) once
/// all of it is understood; touching anything first stops the countdown.
Future<void> showVoiceSheet(
  BuildContext context, {
  SpeechInput? speech,
  bool listenNow = true,
  bool addWhenHeard = false,
}) {
  HapticFeedback.mediumImpact();
  return showGlassSheet<void>(
    context,
    tall: true,
    builder: (_) => _VoiceSheet(speech: speech, listenNow: listenNow, addWhenHeard: addWhenHeard),
  );
}

/// How long the sheet waits before adding by itself (see [showVoiceSheet]).
const voiceAutoAddSeconds = 3;

/// A round glass microphone button, sized for the Today header, that opens
/// [showVoiceSheet].
class VoiceLogButton extends StatelessWidget {
  const VoiceLogButton({super.key});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Log by voice',
        child: Semantics(
          button: true,
          label: 'Log by voice',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showVoiceSheet(context),
            child: SizedBox.square(
              dimension: 44,
              child: Center(
                child: GlassCard(
                  radius: 20,
                  blur: 12,
                  padding: const EdgeInsets.all(7),
                  onTap: () => showVoiceSheet(context),
                  child: Icon(Icons.mic_rounded, size: 18, color: context.k.ink),
                ),
              ),
            ),
          ),
        ),
      );
}

/// The icon and color each kind of thing has across the app. A plan has
/// the color of the kind of activity it becomes, from [types] (your
/// activity types) or the built-in guesses (see [guessSpokenPlan]).
(IconData, Color) voiceIntentLook(VoiceIntent i, {Color? muted, ActivityTypeBook? types}) => switch (i) {
      WaterIntent() => (Icons.water_drop_rounded, KColors.water),
      MealIntent(:final slot) => (slot == null ? Icons.restaurant_rounded : slotIcon(slot), KColors.protein),
      WorkoutIntent() => (Icons.fitness_center_rounded, KColors.workout),
      StudyIntent() => (Icons.school_rounded, KColors.study),
      WeightIntent() => (Icons.monitor_weight_rounded, KColors.progress),
      DoneIntent(:final planned) => (planned ? Icons.check_circle_rounded : Icons.add_task_rounded, KColors.success),
      ScheduleIntent(:final title, :final repeat) => (
          repeat.isOnce ? Icons.event_rounded : Icons.event_repeat_rounded,
          (guessSpokenPlan(title, types ?? ActivityTypeBook.builtIn)?.category ?? KCategory.routine).color,
        ),
      UnknownIntent() => (Icons.help_outline_rounded, muted ?? KColors.focus),
    };

/// What to say, shown while nothing has been understood yet.
const voiceExamples = <(IconData, Color, String)>[
  (Icons.water_drop_rounded, KColors.water, 'Drank 500 ml water'),
  (Icons.restaurant_rounded, KColors.protein, 'Had 2 eggs and a roti'),
  (Icons.fitness_center_rounded, KColors.workout, 'Did 3 sets of 12 push-ups'),
  (Icons.school_rounded, KColors.study, 'Studied channels for 45 minutes'),
  (Icons.monitor_weight_rounded, KColors.progress, 'Weight 72.4'),
  (Icons.check_circle_rounded, KColors.success, 'Done with gym'),
  (Icons.event_rounded, KColors.routine, 'Remind me to call Asha at 6'),
];

/// One understood thing waiting to be added; [id] keeps its chip steady
/// while others come and go.
class _Pending {
  _Pending(this.id, this.intent);

  final int id;
  VoiceIntent intent;
}

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet({this.speech, required this.listenNow, required this.addWhenHeard});

  final SpeechInput? speech;
  final bool listenNow;
  final bool addWhenHeard;

  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  late final SpeechInput _speech;
  late final bool _ownsSpeech;
  late final VoiceActions _actions;
  late final StreamSubscription<List<String>> _sub;
  final _typed = TextEditingController();
  final _typeFocus = FocusNode();
  final _items = <_Pending>[];
  var _nextId = 0;

  /// The words the last understood utterance was read from.
  String _heard = '';

  /// Everything the phone offered for the last thing said, best first, the
  /// reading that was used (null when none made sense) and the language it
  /// listened in (null for the phone's own), for "What the phone heard".
  List<String> _readings = const [];
  String? _used;
  String? _heardIn;
  bool _adding = false;

  /// Set when the phone couldn't open its settings, to say where to go instead.
  bool _settingsByHand = false;

  /// Counting down to adding it all by itself (addWhenHeard), and the
  /// seconds left.
  Timer? _countdown;
  int _secondsLeft = 0;

  /// Set once anything is changed by hand, or an add was tried: from then
  /// on nothing is added by itself.
  bool _handsOn = false;

  @override
  void initState() {
    super.initState();
    _actions = VoiceActions.of(context);
    _ownsSpeech = widget.speech == null;
    _speech = widget.speech ?? SpeechInput.forPlatform(savedLocale: AppScope.read(context).settings.raw[voiceLocaleKey]);
    _speech.addListener(_changed);
    _sub = _speech.heard.listen(_onHeard);
    _typed.addListener(_onTyped);
    _typeFocus.addListener(_onTyped);
    if (widget.listenNow && _speech.canSpeak) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _speech.start();
      });
    }
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _sub.cancel();
    _speech.removeListener(_changed);
    if (_speech.listening) _speech.cancel();
    if (_ownsSpeech) _speech.dispose();
    _typed.dispose();
    _typeFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(_countIfReady);
  }

  /// Whether everything said can go in as it is: understood, with a time
  /// where one is needed, nothing typed, and the microphone done.
  bool get _canAddByItself =>
      widget.addWhenHeard &&
      !_handsOn &&
      !_adding &&
      !_speech.listening &&
      _typed.text.trim().isEmpty &&
      _items.isNotEmpty &&
      _items.every((p) => switch (p.intent) {
            UnknownIntent() => false,
            ScheduleIntent(:final timeSaid) => timeSaid,
            _ => true,
          });

  /// Starts the countdown when all is ready, and stops it when not. Call
  /// within setState.
  void _countIfReady() {
    if (!_canAddByItself) {
      _stopCount();
    } else if (_countdown == null) {
      _secondsLeft = voiceAutoAddSeconds;
      _countdown = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
  }

  void _tick() {
    if (!mounted) return;
    if (!_canAddByItself) {
      setState(_stopCount);
      return;
    }
    setState(() => _secondsLeft--);
    if (_secondsLeft > 0) return;
    _stopCount();
    _addAll();
  }

  void _stopCount() {
    _countdown?.cancel();
    _countdown = null;
    _secondsLeft = 0;
  }

  /// Typing, or going to type, is changing things by hand.
  void _onTyped() {
    if (_handsOn || !mounted) return;
    if (_typed.text.isEmpty && !_typeFocus.hasFocus) return;
    setState(() {
      _handsOn = true;
      _stopCount();
    });
  }

  void _onHeard(List<String> readings) {
    final r = _take(readings, spoken: true);
    setState(() {
      // Something more was said: the countdown starts again.
      _stopCount();
      _countIfReady();
      // Only the readings that were tried are shown.
      _readings = readings.take(VoiceActions.readingsTried).toList();
      // A reading is marked as used only when something in it was understood.
      _used = r != null && r.intents.any((i) => i is! UnknownIntent) ? r.text : null;
      _heardIn = _speech.locale?.name;
      // Nothing made sense: the line still shows what was heard.
      if (r == null && readings.isNotEmpty) _heard = readings.first;
    });
  }

  /// Reads [readings] and adds what came of them as chips. Returns the
  /// reading used, or null when nothing came of any of them.
  VoiceReading? _take(List<String> readings, {required bool spoken}) {
    final r = _actions.understand(readings);
    if (r.intents.isEmpty) return null;
    HapticFeedback.selectionClick();
    setState(() {
      if (spoken) _heard = r.text;
      for (final i in r.intents) {
        _items.add(_Pending(_nextId++, i));
      }
    });
    return r;
  }

  /// Shows every reading of the last thing said, which one was used and
  /// the language, to see why something was (or wasn't) understood.
  void _showHeard() {
    if (_readings.isEmpty) return;
    HapticFeedback.selectionClick();
    showGlassSheet<void>(
      context,
      builder: (_) => _HeardSheet(readings: _readings, used: _used, language: _heardIn),
    );
  }

  void _submitTyped() {
    final text = _typed.text.trim();
    if (text.isEmpty) return;
    _take([text], spoken: false);
    _typed.clear();
  }

  Future<void> _toggleMic() async {
    HapticFeedback.mediumImpact();
    if (_speech.listening) {
      await _speech.stop();
    } else {
      _typeFocus.unfocus();
      setState(() => _settingsByHand = false);
      await _speech.start();
    }
  }

  void _remove(_Pending p) {
    HapticFeedback.selectionClick();
    setState(() {
      _items.remove(p);
      _handsOn = true;
      _stopCount();
    });
  }

  /// Puts [text] in the typing field to fix or finish it.
  void _editText(String text) {
    _typed.text = text;
    _typed.selection = TextSelection.collapsed(offset: text.length);
    _typeFocus.requestFocus();
  }

  /// Asks for the time of [p], a plan said without one. Null when the
  /// picker is closed without one.
  Future<ScheduleIntent?> _askTime(ScheduleIntent p) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(p.start),
      helpText: 'Time for ${p.title}',
    );
    if (t == null || !mounted) return null;
    // A time that has passed today means tomorrow, as in Remind me.
    return p.atMinute(t.hour * 60 + t.minute, ClockScope.of(context).now);
  }

  Future<void> _adjust(_Pending p) async {
    // Nothing changes while it's all being added: a picker opened now
    // would still be open when the sheet should close.
    if (_adding) return;
    setState(() {
      _handsOn = true;
      _stopCount();
    });
    final i = p.intent;
    if (i is UnknownIntent) {
      setState(() => _items.remove(p));
      _editText(i.text);
      return;
    }
    HapticFeedback.selectionClick();
    // A plan said without a time: its chip says "Set a time", and a tap
    // asks for it. Once it has one, a tap opens the plan to change.
    if (i is ScheduleIntent && !i.timeSaid) {
      final timed = await _askTime(i);
      if (timed != null && mounted) setState(() => p.intent = timed);
      return;
    }
    final (_, color) = voiceIntentLook(i, types: MastersScope.maybeOf(context)?.activityTypeBook);
    final next = await showGlassSheet<VoiceIntent>(
      context,
      tint: color,
      builder: (_) => _AdjustSheet(intent: i),
    );
    if (next == null || !mounted) return;
    setState(() {
      if (next is MealIntent && next.items.isEmpty) {
        _items.remove(p);
      } else {
        p.intent = next;
      }
    });
  }

  int get _ready => _items.where((p) => p.intent is! UnknownIntent).length;

  Future<void> _addAll() async {
    if (_adding) return;
    // Tried once, by itself or by hand: what stays is for you to add.
    _handsOn = true;
    _stopCount();
    _submitTyped();
    if (!_items.any((p) => p.intent is! UnknownIntent)) return;
    setState(() => _adding = true);
    // The snack goes on the page under the sheet, so its Undo is offered
    // even if the sheet is swiped away while things are being added.
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (_speech.listening) await _speech.cancel();
    if (!mounted) return;
    // A plan said without a time asks for one first. One still without a
    // time isn't added: it stays here until it has one.
    final untimed = <_Pending>[];
    for (final p in [..._items]) {
      final i = p.intent;
      if (i is! ScheduleIntent || i.timeSaid) continue;
      // Closed meanwhile (an alert opened the app, say): the rest aren't
      // asked about over the page under it, and wait for a time instead.
      final timed = route?.isActive == false ? null : await _askTime(i);
      if (!mounted) return;
      if (timed == null) {
        untimed.add(p);
      } else {
        setState(() => p.intent = timed);
      }
    }
    final todo = [for (final p in _items) if (p.intent is! UnknownIntent && !untimed.contains(p)) p.intent];
    if (todo.isEmpty) {
      setState(() => _adding = false);
      return;
    }
    HapticFeedback.mediumImpact();
    final failed = <VoiceIntent>[];
    final logs = await _actions.applyAll(todo, failed: failed);
    final host = nav.context;
    if (host.mounted) {
      final (icon, _) = failed.isNotEmpty
          ? (Icons.error_outline_rounded, null)
          : untimed.isNotEmpty
              ? (Icons.schedule_rounded, null)
              : logs.length == 1
                  ? voiceIntentLook(logs.single.intent)
                  : (Icons.check_circle_rounded, null);
      showKSnack(
        host,
        voiceAddedMessage(
          logs,
          failed: failed.length,
          untimed: [for (final p in untimed) (p.intent as ScheduleIntent).title],
        ),
        icon: icon,
        onAction: logs.isEmpty ? null : () => VoiceActions.undoAll(logs),
      );
    }
    // Swiped away meanwhile: the sheet is still closing, and popping again
    // would close the page under it.
    if (!mounted || route?.isActive != true) return;
    // All of it went in: the sheet closes, unless something was opened over
    // it meanwhile, which a pop would close instead.
    if (failed.isEmpty && untimed.isEmpty && route!.isCurrent) {
      nav.pop();
      return;
    }
    // Keep what couldn't be saved, to try again, and the plans that still
    // need a time.
    setState(() {
      _adding = false;
      _items.removeWhere((p) => p.intent is! UnknownIntent && !failed.contains(p.intent) && !untimed.contains(p));
    });
  }

  Future<void> _openSettings() async {
    final opened = await LockScope.suspendForLaunch(context, openAppSettings());
    if (!opened && mounted) setState(() => _settingsByHand = true);
  }

  void _pickLocale(String id) {
    _speech.useLocale(id);
    AppScope.read(context).setSetting(voiceLocaleKey, id);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final phase = _speech.phase;
    final words = _speech.listening ? _speech.words : _heard;
    final canShowHeard = !_speech.listening && _readings.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHandle(),
                const SizedBox(height: 14),
                Text('Log by voice', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  'Say what you ate, drank, trained, studied — or plan something',
                  style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                ),
                if (_speech.canSpeak) ...[
                  const SizedBox(height: 6),
                  Center(
                    child: _MicButton(
                      speech: _speech,
                      compact: _items.isNotEmpty && !_speech.listening,
                      onTap: _toggleMic,
                    ),
                  ),
                  _StatusLine(speech: _speech, hasItems: _items.isNotEmpty),
                  // Shown on the phone's own language too, so another can be picked.
                  if (_speech.locale != null || _speech.locales.isNotEmpty)
                    Center(
                      child: _LocaleButton(
                        speech: _speech,
                        onPick: _pickLocale,
                      ),
                    ),
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: words.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 8),
                          // Held down, the words show everything the phone heard.
                          child: Semantics(
                            onLongPressHint: canShowHeard ? 'Show what the phone heard' : null,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onLongPress: canShowHeard ? _showHeard : null,
                              child: Text(
                                '“$words”',
                                textAlign: TextAlign.center,
                                maxLines: _speech.listening ? 4 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: _speech.listening
                                    ? context.text.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: k.ink)
                                    : context.text.bodyMedium?.copyWith(color: k.inkMuted),
                              ),
                            ),
                          ),
                        ),
                ),
                if (phase == SpeechPhase.denied) ...[
                  const SizedBox(height: 14),
                  _Notice(
                    icon: Icons.mic_off_rounded,
                    color: KColors.danger,
                    title: 'The microphone is off for OjasTrack',
                    body: _settingsByHand
                        ? 'Open Settings › Apps › OjasTrack › Permissions › Microphone and allow it, or type below.'
                        : 'Allow it in the phone’s settings to talk, or type below.',
                    action: _settingsByHand
                        ? null
                        : _Pill(
                            label: 'Open settings',
                            icon: Icons.settings_rounded,
                            color: KColors.danger,
                            onTap: _openSettings,
                          ),
                  ),
                ],
                if (phase == SpeechPhase.unavailable) ...[
                  const SizedBox(height: 14),
                  const _Notice(
                    icon: Icons.keyboard_rounded,
                    color: KColors.focus,
                    title: 'Type what you did',
                    body: 'Speech isn’t available here. Typing understands the same things.',
                  ),
                ],
                const SizedBox(height: 16),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  child: _items.isEmpty
                      ? AnimatedOpacity(
                          key: const ValueKey('examples'),
                          duration: const Duration(milliseconds: 220),
                          opacity: _speech.listening ? 0.6 : 1,
                          child: _Examples(typing: !_speech.canSpeak, onPick: _editText),
                        )
                      : _Understood(
                          key: const ValueKey('items'),
                          items: _items,
                          onTap: _adjust,
                          onRemove: _remove,
                        ),
                ),
              ],
            ),
          ),
        ),
        _BottomBar(
          typed: _typed,
          focus: _typeFocus,
          speaking: _speech.canSpeak,
          ready: _ready,
          adding: _adding,
          secondsLeft: _countdown == null ? null : _secondsLeft,
          onSubmit: _submitTyped,
          onAddAll: _addAll,
        ),
      ],
    );
  }
}

/// The big round microphone, with rings that swell with your voice. It
/// steps back to a smaller size while there are things to check.
class _MicButton extends StatelessWidget {
  const _MicButton({required this.speech, required this.compact, required this.onTap});

  final SpeechInput speech;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: compact ? 0.0 : 1.0),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => _button(context, size: 64 + 24 * t, area: 112 + 56 * t),
      );

  Widget _button(BuildContext context, {required double size, required double area}) {
    final listening = speech.listening;
    final off = speech.phase == SpeechPhase.denied;
    final k = context.k;
    return SizedBox.square(
      dimension: area,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: speech.level,
            builder: (context, level, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: listening ? 0.18 + level * 0.82 : 0),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              builder: (context, v, _) => CustomPaint(
                size: Size.square(area),
                painter: _RingsPainter(v, base: size / 2, color: KColors.water, rest: k.glassBorder),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: listening ? 'Stop listening' : 'Start listening',
            excludeSemantics: true,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: off ? 0.55 : 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: KColors.routine.withValues(alpha: listening ? 0.5 : 0.32),
                      blurRadius: listening ? 30 : 22,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Material(
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [KColors.routine, KColors.water],
                      ),
                    ),
                    child: InkWell(
                      onTap: onTap,
                      child: SizedBox.square(
                        dimension: size,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                          child: Icon(
                            listening
                                ? Icons.stop_rounded
                                : off
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                            key: ValueKey((listening, off)),
                            size: size * 0.45,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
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

/// Soft rings around the microphone (of radius [base]): one quiet ring at
/// rest, then up to three that grow with [v] (0 quiet, 1 loud).
class _RingsPainter extends CustomPainter {
  const _RingsPainter(this.v, {required this.base, required this.color, required this.rest});

  final double v;
  final double base;
  final Color color;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final room = size.width / 2 - base - 2;
    for (var i = 2; i >= 0; i--) {
      final f = (v - i * 0.12).clamp(0.0, 1.0);
      if (f <= 0.01) continue;
      final r = base + room * f * (0.42 + i * 0.29);
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: (0.26 - i * 0.07) * (0.5 + f * 0.5)));
    }
    canvas.drawCircle(
      c,
      base + 9,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = rest,
    );
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.v != v || old.base != base || old.color != color || old.rest != rest;
}

/// What the microphone is doing, in a few words.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.speech, required this.hasItems});

  final SpeechInput speech;
  final bool hasItems;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final (text, color) = switch (speech.phase) {
      SpeechPhase.listening => ('Listening…', k.ink),
      SpeechPhase.starting => ('Getting the microphone ready…', k.inkMuted),
      SpeechPhase.failed => (speech.problem ?? 'Try again, or type instead.', KColors.danger),
      SpeechPhase.denied => ('Tap to try the microphone again', k.inkMuted),
      SpeechPhase.unavailable => ('Typing only here', k.inkMuted),
      SpeechPhase.idle => (hasItems ? 'Tap to say more' : 'Tap and say what you did', k.inkMuted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (speech.phase == SpeechPhase.listening) ...[
            const PulsingDot(color: KColors.workout, size: 8),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: context.text.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// The language the phone listens in; tap to pick another English one.
class _LocaleButton extends StatelessWidget {
  const _LocaleButton({required this.speech, required this.onPick});

  final SpeechInput speech;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    // Null is the phone's own language.
    final current = speech.locale;
    final choices = speech.localeChoices;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.translate_rounded, size: 14, color: k.inkMuted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            current?.name ?? 'Phone’s language',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.labelMedium?.copyWith(color: k.inkMuted),
          ),
        ),
        if (choices.length > 1 || current == null) Icon(Icons.expand_more_rounded, size: 16, color: k.inkMuted),
      ],
    );
    if (choices.length < 2 && current != null) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: label);
    }
    return PopupMenuButton<String>(
      tooltip: 'Language for speaking',
      initialValue: current?.id,
      onSelected: onPick,
      itemBuilder: (_) => [for (final l in choices) PopupMenuItem(value: l.id, child: Text(l.name))],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: label),
      ),
    );
  }
}

/// What the phone heard for the last thing said: each reading it offered,
/// best first, the one the sheet went by, and the language it listened in.
class _HeardSheet extends StatelessWidget {
  const _HeardSheet({required this.readings, required this.used, required this.language});

  final List<String> readings;

  /// The reading the chips came from; null when none made sense.
  final String? used;

  /// The language's name; null for the phone's own.
  final String? language;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final muted = context.text.bodySmall?.copyWith(color: k.inkMuted);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('What the phone heard', style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Text(
            'Listened in ${language ?? 'the phone’s own language'}. Best guess first.',
            style: muted,
          ),
          const SizedBox(height: 14),
          GlassCard(
            radius: 20,
            blur: 0,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (i, r) in readings.indexed)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text('${i + 1}', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
                          ),
                          Expanded(
                            child: Text(
                              '“$r”',
                              style: context.text.bodyMedium?.copyWith(
                                fontWeight: r == used ? FontWeight.w700 : null,
                                color: r == used ? k.ink : k.inkMuted,
                              ),
                            ),
                          ),
                          if (r == used) ...[
                            const SizedBox(width: 8),
                            const Icon(Icons.check_circle_rounded, size: 16, color: KColors.success),
                            const SizedBox(width: 4),
                            Text(
                              'Used',
                              style: context.text.labelMedium?.copyWith(
                                color: KColors.success,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            used == null
                ? 'None of these could be read as something to log. Type it instead.'
                : 'The one that made the most sense is used.',
            style: muted,
          ),
        ],
      ),
    );
  }
}

/// A short card for when speaking isn't possible, with the way out.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.title, required this.body, this.action});

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 20,
        blur: 0,
        tint: color,
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(icon: icon, color: color, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(body, style: context.text.bodySmall?.copyWith(color: context.k.inkMuted)),
                  if (action != null) ...[
                    const SizedBox(height: 10),
                    action!,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

/// Things you can say (or [typing], type), while nothing has been
/// understood yet. Tapping one puts it in the typing field to change and add.
class _Examples extends StatelessWidget {
  const _Examples({required this.typing, required this.onPick});

  final bool typing;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(typing ? 'Try typing' : 'Try saying', style: context.text.labelLarge?.copyWith(color: k.inkMuted)),
        const SizedBox(height: 8),
        GlassCard(
          radius: 20,
          blur: 0,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final (i, (icon, color, text)) in voiceExamples.indexed)
                StaggeredEntrance(
                  index: i,
                  child: InkWell(
                    onTap: () => onPick(text),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Row(
                          children: [
                            Icon(icon, size: 18, color: color),
                            const SizedBox(width: 12),
                            Expanded(child: Text('“$text”', style: context.text.bodyMedium)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Several at once works too: “drank a glass of water and ate 2 bananas”.',
          style: context.text.bodySmall?.copyWith(color: k.inkMuted),
        ),
      ],
    );
  }
}

/// The chips for what was understood.
class _Understood extends StatelessWidget {
  const _Understood({super.key, required this.items, required this.onTap, required this.onRemove});

  final List<_Pending> items;
  final ValueChanged<_Pending> onTap;
  final ValueChanged<_Pending> onRemove;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Understood', style: context.text.labelLarge?.copyWith(color: context.k.inkMuted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in items)
                _IntentChip(
                  key: ValueKey(p.id),
                  intent: p.intent,
                  onTap: () => onTap(p),
                  onRemove: () => onRemove(p),
                ),
            ],
          ),
        ],
      );
}

/// One understood thing: tap to change it, × to drop it.
class _IntentChip extends StatelessWidget {
  const _IntentChip({super.key, required this.intent, required this.onTap, required this.onRemove});

  final VoiceIntent intent;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final unknown = intent is UnknownIntent;
    final (icon, color) =
        voiceIntentLook(intent, muted: k.inkMuted, types: MastersScope.maybeOf(context)?.activityTypeBook);
    final label = intent is UnknownIntent ? '“${(intent as UnknownIntent).text}”' : intent.summary;
    // A one-off whose time has gone would show as missed, with no alert;
    // a plan said without a time asks for one before it is added.
    final (passed, untimed) = switch (intent) {
      final ScheduleIntent p => (p.passedAt(ClockScope.of(context).now), !p.timeSaid),
      _ => (false, false),
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
      ),
      child: Material(
        color: unknown ? k.track : color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconBubble(icon: icon, color: color, size: 32),
                const SizedBox(width: 8),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: unknown ? k.inkMuted : k.ink,
                          ),
                        ),
                        if (unknown)
                          Text('Not understood · tap to fix', style: context.text.labelSmall?.copyWith(color: k.inkMuted)),
                        if (passed)
                          Text('That time has passed · tap to change',
                              style: context.text.labelSmall?.copyWith(color: KColors.danger)),
                        if (untimed)
                          Text('Set a time · tap to pick one',
                              style: context.text.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Remove ${unknown ? 'this' : intent.summary}',
                  excludeSemantics: true,
                  child: InkResponse(
                    onTap: onRemove,
                    radius: 20,
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(Icons.close_rounded, size: 18, color: k.inkMuted),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The typing field (always there) and "Add all".
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.typed,
    required this.focus,
    required this.speaking,
    required this.ready,
    required this.adding,
    required this.secondsLeft,
    required this.onSubmit,
    required this.onAddAll,
  });

  final TextEditingController typed;
  final FocusNode focus;

  /// Whether the microphone is there too, so typing is the other way.
  final bool speaking;
  final int ready;
  final bool adding;

  /// Seconds until it is all added by itself, while counting down.
  final int? secondsLeft;
  final VoidCallback onSubmit;
  final VoidCallback onAddAll;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: k.glassBorder))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: typed,
          builder: (context, value, _) {
            final hasText = value.text.trim().isNotEmpty;
            final canAdd = !adding && (ready > 0 || hasText);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: typed,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 300,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => onSubmit(),
                  decoration: InputDecoration(
                    hintText: speaking ? 'Type instead' : 'For example: drank 500 ml water',
                    hintMaxLines: 1,
                    counterText: '',
                    filled: true,
                    fillColor: k.track,
                    prefixIcon: Icon(Icons.keyboard_rounded, color: k.inkMuted),
                    suffixIcon: hasText
                        ? IconButton(
                            tooltip: 'Read what I typed',
                            icon: const Icon(Icons.arrow_upward_rounded),
                            color: KColors.routine,
                            onPressed: onSubmit,
                          )
                        : null,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ready == 0
                            ? (hasText ? 'Add all reads what you typed' : 'Nothing to add yet')
                            : secondsLeft != null
                                ? 'Adding in $secondsLeft · tap one to change it'
                                : '$ready to add · tap one to change it',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                      ),
                    ),
                    const SizedBox(width: 10),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: canAdd ? 1 : 0.45,
                      child: IgnorePointer(
                        ignoring: !canAdd,
                        child: _Pill(
                          label: adding ? 'Adding…' : 'Add all',
                          icon: Icons.check_rounded,
                          color: KColors.routine,
                          filled: true,
                          onTap: onAddAll,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---- Changing one thing ----

/// Changes one understood thing before it is added: the ml, a meal's
/// amounts and slot, sets and reps, minutes, the weight, which activity, or
/// a plan's name, day, time, length, repeat and alert.
class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({required this.intent});

  final VoiceIntent intent;

  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends State<_AdjustSheet> {
  late VoiceIntent _v = widget.intent;

  /// Something done that today's plan doesn't have, as it was said: its
  /// name and minutes can change, or one of the plan's can be ticked instead.
  late final DoneIntent? _added = switch (widget.intent) {
    final DoneIntent d when !d.planned => d,
    _ => null,
  };
  late final _addedTitle = TextEditingController(text: _added?.activity ?? '');
  late int _addedMinutes = _added?.minutes ?? 30;

  /// A plan as it was said: its name comes back when the field is cleared,
  /// and a repeat or alert said that the choices don't have stays offered.
  late final ScheduleIntent? _said = switch (widget.intent) {
    final ScheduleIntent p => p,
    _ => null,
  };
  late final _planTitle = TextEditingController(text: _said?.title ?? '');

  ActivityTypeBook? get _types => MastersScope.maybeOf(context)?.activityTypeBook;

  @override
  void dispose() {
    _addedTitle.dispose();
    _planTitle.dispose();
    super.dispose();
  }

  void _set(VoiceIntent v) {
    HapticFeedback.selectionClick();
    setState(() => _v = v);
  }

  /// The thing done as a new one for today, with the name and minutes shown.
  DoneIntent _asAdded() {
    final title = _addedTitle.text.trim();
    return DoneIntent(title.isEmpty ? _added!.activity : title, planned: false, minutes: _addedMinutes);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final (icon, color) = voiceIntentLook(_v, types: _types);
    final title = switch (_v) {
      WaterIntent() => 'Water',
      MealIntent() => 'Meal',
      WorkoutIntent(:final exercise) => exercise,
      StudyIntent() => 'Study',
      WeightIntent() => 'Weight',
      DoneIntent() => 'Done',
      ScheduleIntent() => 'Plan',
      UnknownIntent() => 'Not understood',
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Row(
            children: [
              IconBubble(icon: icon, color: color, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text(_v.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ...switch (_v) {
            final WaterIntent w => _water(w),
            final MealIntent m => _meal(m),
            final WorkoutIntent w => _workout(w),
            final StudyIntent s => _study(s),
            final WeightIntent w => _weight(w),
            final DoneIntent d => _done(d),
            final ScheduleIntent p => _plan(p, color),
            UnknownIntent() => const <Widget>[],
          },
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: _Pill(
              label: 'Done',
              icon: Icons.check_rounded,
              color: color,
              filled: true,
              onTap: () => Navigator.pop(context, _v),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _water(WaterIntent w) => [
        _BigStepper(
          value: fmtInt(w.ml),
          unit: 'ml',
          color: KColors.water,
          onMinus: () => _set(w.withMl((w.ml - 50).clamp(50, 5000))),
          onPlus: () => _set(w.withMl((w.ml + 50).clamp(50, 5000))),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            // Your water sizes, as the Log water sheet offers them.
            for (final s in (MastersScope.maybeOf(context)?.waterSizes ?? WaterSizeBook.builtIn).visible)
              _Pill(
                label: s.label,
                color: KColors.water,
                filled: w.ml == s.ml,
                choice: true,
                onTap: () => _set(w.withMl(s.ml)),
              ),
          ],
        ),
      ];

  List<Widget> _weight(WeightIntent w) => [
        _BigStepper(
          value: fmtAmount(w.kg),
          unit: 'kg',
          color: KColors.progress,
          onMinus: () => _set(w.withKg(((w.kg - 0.1) * 10).round().clamp(200, 3000) / 10)),
          onPlus: () => _set(w.withKg(((w.kg + 0.1) * 10).round().clamp(200, 3000) / 10)),
        ),
      ];

  List<Widget> _study(StudyIntent s) => [
        _StepRow(
          label: 'Time',
          value: _time(s.minutes * 60),
          onMinus: () => _set(s.copyWith(minutes: (s.minutes - 5).clamp(5, 600))),
          onPlus: () => _set(s.copyWith(minutes: (s.minutes + 5).clamp(5, 600))),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in FocusMode.values)
              _Pill(
                label: m.label,
                color: KColors.study,
                filled: s.mode == m,
                choice: true,
                onTap: () => _set(s.copyWith(mode: m)),
              ),
          ],
        ),
      ];

  List<Widget> _workout(WorkoutIntent w) {
    final sets = w.sets ?? 1;
    final timed = w.kind == ExerciseKind.timed;
    final seconds = w.seconds ?? 60;
    final step = seconds >= 600 ? 60 : seconds >= 120 ? 30 : 5;
    return [
      _StepRow(
        label: 'Sets',
        value: '$sets',
        onMinus: () => _set(w.copyWith(sets: (sets - 1).clamp(1, 30))),
        onPlus: () => _set(w.copyWith(sets: (sets + 1).clamp(1, 30))),
      ),
      if (!timed)
        _StepRow(
          label: 'Reps',
          value: '${w.reps ?? 10}',
          onMinus: () => _set(w.copyWith(reps: ((w.reps ?? 10) - 1).clamp(1, 500))),
          onPlus: () => _set(w.copyWith(reps: ((w.reps ?? 10) + 1).clamp(1, 500))),
        ),
      if (w.kind == ExerciseKind.weighted)
        _StepRow(
          label: 'Weight',
          value: w.kg == null ? 'None' : '${fmtAmount(w.kg!)} kg',
          onMinus: () {
            final kg = (w.kg ?? 0) - 2.5;
            _set(kg <= 0 ? w.copyWith(clearKg: true) : w.copyWith(kg: kg));
          },
          onPlus: () => _set(w.copyWith(kg: ((w.kg ?? 0) + 2.5).clamp(0, 500))),
        ),
      if (timed)
        _StepRow(
          label: sets > 1 ? 'Each set' : 'Time',
          value: _time(seconds),
          onMinus: () => _set(w.copyWith(seconds: (seconds - step).clamp(5, 6 * 3600))),
          onPlus: () => _set(w.copyWith(seconds: (seconds + step).clamp(5, 6 * 3600))),
        ),
      if (w.km != null)
        _StepRow(
          label: 'Distance',
          value: '${fmtAmount(w.km!)} km',
          onMinus: () => _set(w.copyWith(km: (w.km! - 0.5).clamp(0.5, 300))),
          onPlus: () => _set(w.copyWith(km: (w.km! + 0.5).clamp(0.5, 300))),
        ),
    ];
  }

  /// "45 s", "45 min", "1 min 30 s", "1 h 30 min".
  static String _time(int seconds) {
    if (seconds < 60) return '$seconds s';
    final m = seconds ~/ 60, s = seconds % 60;
    if (s > 0) return '$m min $s s';
    if (m < 60) return '$m min';
    return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min';
  }

  /// The amount an item stands for when none was said: a usual serving, in
  /// pieces for counted foods (a usual roti serving is two).
  static double _amountOf(MealItem i) {
    final a = i.amount;
    if (a != null) return a;
    final f = i.food, piece = f?.pieceG;
    if (f == null || piece == null || i.unit != null) return 1;
    return (f.servingG / piece).roundToDouble().clamp(1, 12);
  }

  /// How much one tap changes an item's amount.
  static double _stepOf(MealItem i) => switch (i.unit) {
        'g' => 25,
        'ml' => 50,
        'kg' || 'litre' => 0.25,
        _ => (i.amount ?? 1) < 1 || (!i.countable && i.unit == null) ? 0.5 : 1,
      };

  List<Widget> _meal(MealIntent m) {
    final k = context.k;
    final today = TodayScope.of(context);
    // Without a meal said, the one by the time of day, as it will be logged.
    final shown = m.slot ?? today.guessSlotNow();
    final slots = [...today.meals.slots];
    if (!slots.any((s) => s.toLowerCase() == shown.toLowerCase())) slots.add(shown);
    void change(int index, MealItem? item) {
      final items = [...m.items];
      if (item == null) {
        items.removeAt(index);
      } else {
        items[index] = item;
      }
      _set(m.withItems(items));
    }

    return [
      for (final (index, item) in m.items.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      item.estimated
                          ? [
                              '${item.proteinG.round()} g protein',
                              if (item.kcal case final kcal?) '${kcal.round()} kcal',
                            ].join(' · ')
                          : 'Not in the food list, so no estimate',
                      style: context.text.bodySmall?.copyWith(color: k.inkMuted),
                    ),
                  ],
                ),
              ),
              _Round(
                icon: Icons.remove_rounded,
                label: 'Less ${item.name}',
                onTap: () {
                  final a = _amountOf(item) - _stepOf(item);
                  if (a > 0) change(index, item.withAmount(a));
                },
              ),
              const SizedBox(width: 4),
              _Round(
                icon: Icons.add_rounded,
                label: 'More ${item.name}',
                onTap: () => change(index, item.withAmount(_amountOf(item) + _stepOf(item))),
              ),
              const SizedBox(width: 4),
              _Round(icon: Icons.close_rounded, label: 'Remove ${item.name}', onTap: () => change(index, null)),
            ],
          ),
        ),
      if (m.items.isEmpty)
        Text('Nothing left in this meal: Done removes it.',
            style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in slots)
            _Pill(
              label: s,
              icon: slotIcon(s),
              color: KColors.protein,
              filled: s.toLowerCase() == shown.toLowerCase(),
              choice: true,
              onTap: () => _set(m.withSlot(s)),
            ),
        ],
      ),
    ];
  }

  List<Widget> _done(DoneIntent d) {
    final k = context.k;
    final today = TodayScope.of(context);
    final titles = <String>{for (final p in today.planOn(today.day)) p.activity.title}.toList();
    final muted = context.text.bodySmall?.copyWith(color: k.inkMuted);
    final plan = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final t in titles)
          _Pill(
            label: t,
            color: KColors.success,
            filled: d.planned && t == d.activity,
            choice: true,
            onTap: () => _set(DoneIntent(t)),
          ),
      ],
    );
    if (_added == null) {
      return [Text('Ticks it off in today’s plan. Another one?', style: muted), const SizedBox(height: 10), plan];
    }
    // Not in today's plan: added to today as done, ending now. Changing the
    // name or the time makes it the new one again.
    return [
      Text('Not in today’s plan, so it’s added to today as done, ending now.', style: muted),
      const SizedBox(height: 10),
      TextField(
        controller: _addedTitle,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() => _v = _asAdded()),
        decoration: InputDecoration(
          labelText: 'What you did',
          counterText: '',
          filled: true,
          fillColor: k.track,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 6),
      _StepRow(
        label: 'Time',
        value: _time(_addedMinutes * 60),
        onMinus: () {
          _addedMinutes = (_addedMinutes - 5).clamp(5, 600);
          _set(_asAdded());
        },
        onPlus: () {
          _addedMinutes = (_addedMinutes + 5).clamp(5, 600);
          _set(_asAdded());
        },
      ),
      if (titles.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Or tick off one in today’s plan:', style: muted),
        const SizedBox(height: 10),
        plan,
      ],
    ];
  }

  /// The plan with the name typed; an empty field keeps the one said.
  ScheduleIntent _titled(ScheduleIntent p) {
    final t = _planTitle.text.trim();
    return p.copyWith(title: t.isEmpty ? _said!.title : t);
  }

  Future<void> _pickTime(ScheduleIntent p) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(p.start));
    final v = _v;
    if (t == null || !mounted || v is! ScheduleIntent) return;
    // A time that has passed today means tomorrow, as in Remind me.
    _set(v.atMinute(t.hour * 60 + t.minute, ClockScope.of(context).now));
  }

  Future<void> _pickDay(ScheduleIntent p) async {
    final today = dayOf(ClockScope.of(context).now);
    final day = dayOf(p.start);
    // A year ahead, or as far as the day said ("on 1 March 2028").
    final yearAhead = today.add(const Duration(days: 365));
    final picked = await showDatePicker(
      context: context,
      initialDate: day.isBefore(today) ? today : day,
      firstDate: today,
      lastDate: day.isAfter(yearAhead) ? day : yearAhead,
    );
    final v = _v;
    if (picked == null || !mounted || v is! ScheduleIntent) return;
    _set(v.onDay(picked));
  }

  /// Something to do later: its name, once or repeating, the day, the
  /// time, how long it lasts and when to be alerted.
  List<Widget> _plan(ScheduleIntent p, Color color) {
    final k = context.k;
    final muted = context.text.bodySmall?.copyWith(color: k.inkMuted);
    final warning = context.text.bodySmall?.copyWith(color: KColors.danger);
    final heading = context.text.labelLarge?.copyWith(color: k.inkMuted);
    final now = ClockScope.of(context).now;
    final today = dayOf(now);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final day = dayOf(p.start);
    final otherDay = day != today && day != tomorrow;
    final said = _said!;
    final repeats = [
      ('Once', const PlanRepeat.once()),
      ('Every day', const PlanRepeat.everyDay()),
      ('Weekdays', const PlanRepeat.weekdays()),
      ('Weekends', const PlanRepeat.weekends()),
    ];
    // Other days said ("Mondays", "Mon, Thu") stay offered.
    if (!repeats.any((r) => r.$2 == said.repeat)) repeats.add((said.repeat.short, said.repeat));
    final leads = [
      for (final m in {0, 5, 10, 15, said.alertBefore}) if (m >= 0) m,
    ]..sort();
    final minutes = p.minutes ?? 5;
    final prefs = AppScope.maybeRead(context)?.settings.alerts;
    final silent = prefs != null && (!prefs.on || !prefs.activities);
    String lead(int m) => m == 0 ? 'On time' : (m < 60 ? '$m min' : fmtMins(m));
    final alert = silent
        ? 'Activity alerts are off in Settings › Alerts, so this only shows in your plan.'
        : p.alertBefore < 0
            ? 'No alert for this one.'
            : p.alertBefore == 0
                ? 'Alerts at ${fmtTime(p.start)}, as it starts.'
                : 'Alerts at ${fmtMinutes(p.startMin - p.alertBefore + 1440)}, ${lead(p.alertBefore)} before.';
    Widget pills(List<Widget> children) => Wrap(spacing: 8, runSpacing: 8, children: children);
    Widget pill(String label, {required bool on, required VoidCallback onTap, IconData? icon}) =>
        _Pill(label: label, icon: icon, color: color, filled: on, choice: true, onTap: onTap);
    return [
      TextField(
        controller: _planTitle,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() => _v = _titled(p)),
        decoration: InputDecoration(
          labelText: 'What to do',
          counterText: '',
          filled: true,
          fillColor: k.track,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 14),
      Text('Repeat', style: heading),
      const SizedBox(height: 8),
      pills([
        for (final (label, r) in repeats) pill(label, on: p.repeat == r, onTap: () => _set(p.repeating(r, now))),
      ]),
      if (p.repeat.isOnce) ...[
        const SizedBox(height: 14),
        Text('Day', style: heading),
        const SizedBox(height: 8),
        pills([
          pill('Today', on: day == today, onTap: () => _set(p.onDay(today))),
          pill('Tomorrow', on: day == tomorrow, onTap: () => _set(p.onDay(tomorrow))),
          pill(otherDay ? planDate(day, now) : 'Pick a date',
              icon: Icons.event_rounded, on: otherDay, onTap: () => _pickDay(p)),
        ]),
      ],
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text('Time', style: context.text.titleSmall)),
            _Pill(
              label: fmtTime(p.start),
              icon: Icons.schedule_rounded,
              color: color,
              onTap: () => _pickTime(p),
            ),
          ],
        ),
      ),
      _StepRow(
        label: 'Length',
        value: _time(minutes * 60),
        onMinus: () => _set(p.copyWith(minutes: (minutes - 5).clamp(5, 600))),
        onPlus: () => _set(p.copyWith(minutes: (minutes + 5).clamp(5, 600))),
      ),
      const SizedBox(height: 14),
      Text('Alert', style: heading),
      const SizedBox(height: 8),
      pills([
        for (final m in leads)
          pill(lead(m), on: p.alertBefore == m, onTap: () => _set(p.copyWith(alertBefore: m))),
        pill('Off',
            icon: Icons.notifications_off_rounded,
            on: p.alertBefore < 0,
            onTap: () => _set(p.copyWith(alertBefore: -1))),
      ]),
      const SizedBox(height: 8),
      Text(alert, style: silent ? warning : muted),
      if (p.passedAt(now)) ...[
        const SizedBox(height: 8),
        Text('That time has passed, so it would show as missed. Pick a later time or another day.', style: warning),
      ],
    ];
  }
}

/// A big number with − and + on either side.
class _BigStepper extends StatelessWidget {
  const _BigStepper({
    required this.value,
    required this.unit,
    required this.color,
    required this.onMinus,
    required this.onPlus,
  });

  final String value;
  final String unit;
  final Color color;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          _Round(icon: Icons.remove_rounded, label: 'Less', onTap: onMinus),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: value, style: numberStyle(context, 44, color: color)),
                  TextSpan(text: ' $unit', style: context.text.titleMedium?.copyWith(color: context.k.inkMuted)),
                ])),
              ),
            ),
          ),
          _Round(icon: Icons.add_rounded, label: 'More', onTap: onPlus),
        ],
      );
}

/// A labelled row with − and +: "Sets   − 3 +".
class _StepRow extends StatelessWidget {
  const _StepRow({required this.label, required this.value, required this.onMinus, required this.onPlus});

  final String label;
  final String value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label, style: context.text.titleSmall)),
            _Round(icon: Icons.remove_rounded, label: 'Less $label'.toLowerCase(), onTap: onMinus),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 88),
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            _Round(icon: Icons.add_rounded, label: 'More $label'.toLowerCase(), onTap: onPlus),
          ],
        ),
      );
}

/// A pill to tap, at least 44 px tall: filled for the main action or the
/// picked [choice], tinted otherwise.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.color,
    required this.onTap,
    this.icon,
    this.filled = false,
    this.choice = false,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
  final IconData? icon;
  final bool filled;

  /// One of a few options, picked when [filled].
  final bool choice;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : context.k.ink;
    return Semantics(
      selected: choice ? filled : null,
      child: Material(
        color: filled ? color : color.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: filled ? Colors.white : color),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w700),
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
}

/// A round 44 px button for steppers.
class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: context.k.track,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(dimension: 44, child: Icon(icon, size: 20, color: context.k.ink)),
          ),
        ),
      );
}
