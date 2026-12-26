import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../domain/quotes.dart';
import '../../domain/settings.dart' show quoteBagKey;
import '../../state/app_state.dart';
import '../dev/time_preview_sheet.dart' show kShowTimePreview;
import '../lock/lock_service.dart';
import 'quote_card.dart';

/// Greets you with a quote on a card of its own when OjasTrack opens: at a
/// cold start, and when it comes back after [awayFor] or more in the
/// background (a quick trip to another app doesn't count). The card fades
/// in, stays a few seconds and fades out ([quoteRoute]).
///
/// It always comes after the app lock: while the lock screen is up it
/// waits, and the card shows once the app is open. When a tapped alert or
/// the home-screen widget opens the app ([taps]), the screen it points to
/// opens first and the card comes above it. A tap that comes to get
/// something done ([quiet]: say it, log a meal) skips the card instead; it
/// comes another time. It never shows during onboarding, nor right after it
/// on that start.
///
/// A quote counts as shown once its card has fully come in. A card that
/// goes sooner uses up nothing, and one taken away by the app going to the
/// background or by a tap comes again, with the same quote, when it can.
/// The quotes come from a [QuoteBag] whose state is a setting kept on this
/// phone ([quoteBagKey]), and time away is measured with the app's clock.
///
/// It wraps the app's first screen, inside the lock gate, and puts the card
/// on the navigator above whatever is open. What's new waits for it with
/// [settled].
class QuoteGate extends StatefulWidget {
  const QuoteGate({
    super.key,
    required this.child,
    this.enabled = true,
    this.quotes = openingQuotes,
    this.random,
    this.taps = const [],
    this.quiet = _never,
  });

  static bool _never(Object tap) => false;

  final Widget child;

  /// Whether quotes show at all; tests that open the whole app can turn
  /// them off.
  final bool enabled;

  /// What the cards show.
  final List<Quote> quotes;

  /// Picks the quotes; a seeded one in tests.
  final Random? random;

  /// Taps that open a screen of their own: a tapped alert's and the
  /// home-screen widget's (AlertService.taps, HomeWidgetService.opens). Each
  /// holds its tap until the shell takes it, closes what is open above the
  /// tabs (a card too) and opens that screen. A card due waits until then.
  final List<ValueListenable<Object?>> taps;

  /// Whether a tap in [taps] comes to get something done at once, such as
  /// opening the app listening: no card comes with it, nor on that return
  /// to the app.
  final bool Function(Object tap) quiet;

  /// Time in the background after which coming back shows a quote again.
  static const awayFor = Duration(minutes: 10);

  /// Completes once no quote is waiting to show or on screen: at once
  /// without a gate above [context], or when it is off. What's new waits
  /// for this, so it comes after the quote.
  static Future<void> settled(BuildContext context) =>
      context.findAncestorStateOfType<_QuoteGateState>()?._settled() ?? Future<void>.value();

  @override
  State<QuoteGate> createState() => _QuoteGateState();
}

class _QuoteGateState extends State<QuoteGate> {
  /// Debug builds: `?open=quote` shows the card at the start and keeps it
  /// until it is tapped; a link that opens any other screen goes straight
  /// there, without one.
  static final _devOpen = kShowTimePreview ? Uri.base.queryParameters['open'] : null;

  late final AppLifecycleListener _life;
  QuoteBag? _bag;

  /// The quote of the card on screen, until the card has fully come in. If
  /// the card goes sooner, the quote stays here for the next one.
  Quote? _dealt;

  /// Whether a card waits to show: the start's, or one after time away.
  late bool _due = widget.enabled && (_devOpen == null || _devOpen == 'quote');

  /// The card on screen, until it has faded out.
  PageRoute<void>? _card;

  /// Whether a tap came in while the card was still coming in. The shell
  /// closes the card to open the tap's screen, and the card comes again.
  bool _tapped = false;

  /// When the app went to the background.
  DateTime? _leftAt;

  /// Set by a quiet tap until the app next goes to the background: the
  /// return it came with shows no card, whichever arrives first.
  bool _hushed = false;

  bool _checking = false;
  final _waiting = <Completer<void>>[];

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: _onLife);
    for (final tap in widget.taps) {
      tap.addListener(_onTap);
    }
    // A tile may have started the app.
    _hushIfQuiet();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Looked at again when the app has loaded, onboarding ends or the lock
    // opens.
    AppScope.watch(context);
    LockScope.maybeWatch(context);
    _checkSoon();
  }

  @override
  void didUpdateWidget(QuoteGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.taps, widget.taps)) {
      for (final tap in oldWidget.taps) {
        tap.removeListener(_onTap);
      }
      for (final tap in widget.taps) {
        tap.addListener(_onTap);
      }
    }
    if (!widget.enabled && _due) {
      _due = false;
      _settle();
    }
  }

  @override
  void dispose() {
    _life.dispose();
    for (final tap in widget.taps) {
      tap.removeListener(_onTap);
    }
    // No card will come: whatever waits for one goes ahead.
    for (final c in _waiting) {
      c.complete();
    }
    _waiting.clear();
    super.dispose();
  }

  DateTime get _now => context.getInheritedWidgetOfExactType<ClockScope>()?.clock.now ?? DateTime.now();

  /// A card due now shows after this frame, not while the screen builds.
  void _checkSoon() {
    if (!_due || _checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      _check();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _check() {
    if (!mounted || !_due || _card != null) return;
    final app = AppScope.read(context);
    if (!app.loaded) return;
    if (app.needsOnboarding) {
      // Not before onboarding is done, and not straight after it either.
      _due = false;
      _settle();
      return;
    }
    // The lock comes first: the card waits until the app is open.
    if (LockScope.maybeOf(context)?.locked ?? false) return;
    if (!_visible) return;
    // The screen of a tapped alert or widget comes first too; _onTap looks
    // again once the shell has opened it.
    if (widget.taps.any((tap) => tap.value != null)) return;
    _due = false;
    final bag = _bag ??= QuoteBag(widget.quotes, saved: app.settings.raw[quoteBagKey], random: widget.random);
    final quote = _dealt ??= bag.next();
    if (quote == null) {
      _settle();
      return;
    }
    final still = context.getInheritedWidgetOfExactType<MediaQuery>()?.data.disableAnimations ?? false;
    _tapped = false;
    final card = _card = quoteRoute(
      quote,
      motion: !still,
      stay: _devOpen == 'quote',
      onShown: () {
        if (identical(_dealt, quote)) _dealt = null;
        // Saved once it has been seen, not when the card was pushed. A write
        // that fails only risks a repeat later.
        unawaited(app
            .setSetting(quoteBagKey, bag.save())
            .catchError((Object e) => debugPrint('Could not save the quotes shown: $e')));
      },
    );
    unawaited(Navigator.of(context).push(card));
    unawaited(card.completed.whenComplete(() {
      if (_card == card) _card = null;
      if (!mounted) return;
      // Closed by a tap before it had fully come in: it comes again, above
      // the screen the tap opened.
      if (_tapped && _dealt != null && widget.enabled) _due = true;
      _tapped = false;
      // One more may have come due while this one faded out.
      _checkSoon();
      _settle();
    }));
  }

  /// A tapped alert or widget, as it comes in and as the shell takes it.
  /// A card due waits until the shell has opened the tap's screen ([_check]).
  void _onTap() {
    if (!mounted) return;
    if (_hushIfQuiet()) {
      _settle();
      return;
    }
    // A tap coming in, not one the shell is taking (a quiet one, perhaps),
    // closes a card still coming in, which comes again.
    final coming = widget.taps.any((tap) => tap.value != null);
    if (coming && _card != null && _dealt != null) _tapped = true;
    _checkSoon();
  }

  /// A quiet tap waiting ([QuoteGate.quiet]) means no card on this return.
  /// A card already up is closed by the shell and doesn't come again; its
  /// quote, if not fully seen, waits for another time.
  bool _hushIfQuiet() {
    final quiet = widget.taps.any((tap) {
      final value = tap.value;
      return value != null && widget.quiet(value);
    });
    if (quiet) {
      _hushed = true;
      _due = false;
      _tapped = false;
    }
    return quiet;
  }

  bool get _visible => switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached => false,
        _ => true,
      };

  void _onLife(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        _wentAway();
      case AppLifecycleState.inactive || AppLifecycleState.resumed:
        _cameBack();
    }
  }

  void _wentAway() {
    if (_leftAt != null || !mounted) return;
    _leftAt = _now;
    _hushed = false;
    // A card still up goes with the app. One that had fully come in has
    // been seen, and on the way back the time away decides whether another
    // one shows; one still coming in shows again on the way back.
    final card = _card;
    if (card != null && card.isActive) {
      if (_dealt != null && widget.enabled) _due = true;
      Navigator.of(context).removeRoute(card);
    }
  }

  void _cameBack() {
    if (!mounted) return;
    final left = _leftAt;
    _leftAt = null;
    if (left != null && widget.enabled && !_hushed && _now.difference(left) >= QuoteGate.awayFor) _due = true;
    // Also a card that was due already, such as the start's when the app
    // started out of sight or the lock screen was up.
    _check();
  }

  /// Lets whatever waits for the card go ahead, once none is due or showing.
  void _settle() {
    if (_due || _card != null) return;
    for (final c in _waiting) {
      c.complete();
    }
    _waiting.clear();
  }

  Future<void> _settled() {
    if (!_due && _card == null) return Future<void>.value();
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
