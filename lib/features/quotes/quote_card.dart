import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/art/ojas_mark.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/glass_card.dart';
import '../../domain/quotes.dart';

/// How long the card takes to fade in, and to fade out.
const quoteFadeIn = Duration(milliseconds: 450);
const quoteFadeOut = Duration(milliseconds: 500);

/// How long a quote stays once it is in: three seconds for a line of up to
/// eight words, and a quarter of a second more for each word after that, up
/// to eight seconds. That leaves time to read it at an easy pace, about 240
/// words a minute.
Duration quoteHold(Quote quote) {
  // A dash between spaces is not a word.
  final letter = RegExp('[A-Za-z0-9]');
  final words = quote.text.split(RegExp(r'\s+')).where(letter.hasMatch).length;
  return Duration(milliseconds: (3000 + 250 * (words - 8)).clamp(3000, 8000));
}

/// The opening card as a screen of its own above everything the app has
/// open. It fades in, stays for [quoteHold] and fades out by itself; a tap
/// anywhere or Back closes it sooner. Without [motion] (the phone's Remove
/// animations) it comes and goes without fading. With [stay] it waits for
/// the tap. [onShown] is called once it has fully come in.
PageRoute<void> quoteRoute(Quote quote, {bool motion = true, bool stay = false, VoidCallback? onShown}) =>
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'quote'),
      transitionDuration: motion ? quoteFadeIn : Duration.zero,
      reverseTransitionDuration: motion ? quoteFadeOut : Duration.zero,
      pageBuilder: (context, animation, _) =>
          QuoteScreen(quote: quote, animation: animation, stay: stay, onShown: onShown),
      transitionsBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
        child: child,
      ),
    );

/// The card on the app's sky, filling the screen. It goes by itself after
/// [quoteHold], except when a screen reader is on (it reads at its own pace)
/// or the quote is too long for the screen at a very large text size, or
/// once it is scrolled: then it waits for a tap.
class QuoteScreen extends StatefulWidget {
  const QuoteScreen({
    super.key,
    required this.quote,
    this.animation = kAlwaysCompleteAnimation,
    this.stay = false,
    this.onShown,
  });

  final Quote quote;

  /// The route's entrance, which the card grows in with.
  final Animation<double> animation;

  /// Whether it waits for a tap instead of going by itself.
  final bool stay;

  /// Called once, after the frame in which the card has fully come in: from
  /// then on its quote counts as shown. A card that goes while it is still
  /// coming in (Back or a tap during the fade, the app left, a tapped alert
  /// opening its screen) never calls it.
  final VoidCallback? onShown;

  @override
  State<QuoteScreen> createState() => _QuoteScreenState();
}

class _QuoteScreenState extends State<QuoteScreen> {
  final _scroll = ScrollController();
  ModalRoute<Object?>? _route;
  Timer? _timer;
  bool _started = false;
  bool _leaving = false;
  bool _shown = false;
  bool _looking = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onEntrance);
    _onEntrance(widget.animation.status);
  }

  @override
  void didUpdateWidget(QuoteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation == widget.animation) return;
    oldWidget.animation.removeStatusListener(_onEntrance);
    widget.animation.addStatusListener(_onEntrance);
    _onEntrance(widget.animation.status);
  }

  /// When the entrance says it is over, waits for the end of the frame: if
  /// it is still over then and the card is on screen, the quote has been
  /// shown. The first frame of a push is built offstage as if the entrance
  /// were over (for Hero flights), and a card already on its way out doesn't
  /// count.
  void _onEntrance(AnimationStatus status) {
    if (_shown || _looking || status != AnimationStatus.completed) return;
    _looking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _looking = false;
      final route = _route;
      if (!mounted || _shown || widget.animation.status != AnimationStatus.completed) return;
      if (route != null && (route.offstage || !route.isActive)) return;
      _shown = true;
      widget.onShown?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _route = ModalRoute.of(context);
    if (widget.stay || MediaQuery.accessibleNavigationOf(context)) return;
    _timer = Timer((_route?.transitionDuration ?? Duration.zero) + quoteHold(widget.quote), _leave);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _scroll.position.maxScrollExtent > 1) _wait();
    });
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onEntrance);
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the card until it is tapped.
  void _wait() => _timer?.cancel();

  void _leave() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _timer?.cancel();
    final route = _route;
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    // A screen opened above the card in the meantime (an alert's) stays.
    if (route.isCurrent) {
      navigator.maybePop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = widget.quote;
    final by = quote.by;
    final pad = MediaQuery.paddingOf(context);
    final grow = widget.animation.drive(Tween(begin: 0.96, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)));
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // A screen reader taps the quote itself, which says what a tap does.
        excludeFromSemantics: true,
        onTap: _leave,
        child: Material(
          type: MaterialType.transparency,
          child: AmbientBackground(
            child: NotificationListener<Notification>(
              onNotification: (n) {
                // Taller than the screen, or scrolled to read the rest: it
                // waits for the tap.
                if (n is ScrollMetricsNotification && n.metrics.maxScrollExtent > 1) _wait();
                if (n is ScrollStartNotification && n.dragDetails != null) _wait();
                return false;
              },
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.fromLTRB(20, pad.top + 24, 20, pad.bottom + 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - pad.vertical - 48)),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: ScaleTransition(
                          scale: grow,
                          child: Semantics(
                            container: true,
                            label: by == null ? quote.text : '${quote.text}\n$by',
                            onTap: _leave,
                            onTapHint: 'continue',
                            child: ExcludeSemantics(child: QuoteCard(quote: quote)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The quote itself on a glass card: the OjasMark small at the top, the
/// words large, and who said them or where they come from below, quieter.
/// OjasTrack's own lines have no name. The words follow the phone's text
/// size, except that no line ever breaks inside a word (_wholeWords).
class QuoteCard extends StatelessWidget {
  const QuoteCard({super.key, required this.quote});

  final Quote quote;

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final length = quote.text.length;
    // Short lines larger, long ones a little smaller.
    final style = (length <= 70
            ? context.text.headlineMedium
            : length <= 120
                ? context.text.headlineSmall
                : context.text.titleLarge)
        ?.copyWith(fontWeight: FontWeight.w600, height: 1.3);
    final by = quote.by == null ? null : '— ${quote.by}';
    final byStyle = context.text.titleSmall?.copyWith(color: k.inkMuted, fontWeight: FontWeight.w600);
    return GlassCard(
      radius: 30,
      blur: 24,
      tint: KColors.protein,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
      // Measured again once a font has loaded: the first frame may have had
      // to make do without it.
      child: ListenableBuilder(
        listenable: PaintingBinding.instance.systemFonts,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: OjasMark(size: 44)),
              const SizedBox(height: 22),
              Text(
                quote.text,
                textAlign: TextAlign.center,
                style: style,
                textScaler: _wholeWords(context, quote.text, style, box.maxWidth),
              ),
              if (by != null) ...[
                const SizedBox(height: 16),
                Text(
                  by,
                  textAlign: TextAlign.center,
                  style: byStyle,
                  textScaler: _wholeWords(context, by, byStyle, box.maxWidth),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The text scale for [text] in [style] on lines [width] wide: the phone's
/// own, unless a word would then be wider than the line, which would break
/// it in two (at a very large text size, or on a narrow screen). Then it is
/// as large as the widest word allows. A word is what a line can't break
/// inside: the letters between spaces with the punctuation they carry, up
/// to and including a hyphen or dash.
TextScaler _wholeWords(BuildContext context, String text, TextStyle? style, double width) {
  final scaler = MediaQuery.textScalerOf(context);
  final size = style?.fontSize;
  if (style == null || size == null || !(width > 0) || !width.isFinite) return scaler;
  // Measured as the Text draws it.
  var drawn = style.inherit ? DefaultTextStyle.of(context).style.merge(style) : style;
  if (MediaQuery.boldTextOf(context)) drawn = drawn.merge(const TextStyle(fontWeight: FontWeight.bold));
  final direction = Directionality.of(context);
  final afterDash = RegExp('(?<=[-‐–—])');
  final words = [
    for (final spaced in text.split(RegExp(r'\s+')))
      for (final word in spaced.split(afterDash))
        if (word.isNotEmpty) word,
  ];
  double widest(TextScaler scale) {
    var most = 0.0;
    for (final word in words) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: drawn),
        textDirection: direction,
        textScaler: scale,
      )..layout();
      most = math.max(most, painter.width);
      painter.dispose();
    }
    return most;
  }

  var fit = scaler;
  var most = widest(fit);
  // A word's width grows with the font size, so one step nearly always
  // fits; another settles any rounding.
  for (var step = 0; most > width && step < 4; step++) {
    fit = scaler.clamp(maxScaleFactor: fit.scale(size) / size * width / most);
    most = widest(fit);
  }
  return fit;
}
