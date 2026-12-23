import 'package:flutter/foundation.dart' show LicenseEntry, LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'emoji_catalog.dart';

/// The text of the license the pictures ship under.
const emojiLicenseAsset = 'assets/emoji/LICENSE';

/// The Apache 2.0 text, which the repository's README still names for the
/// images.
const emojiApacheLicenseAsset = 'assets/emoji/LICENSE-APACHE-2.0';

/// A friendly picture from the bundled Noto Emoji set, such as an apple next
/// to a meal or a runner next to a workout. It draws from the app's own
/// files, so it works offline and never downloads anything.
///
/// The picture is decoded at the size it is drawn on this screen, which keeps
/// it sharp and light on memory. An unknown or missing picture shows
/// [fallback] instead, so a row never ends up with an empty gap. With
/// [backdrop], it sits on a soft tinted tile shaped like [IconBubble], and
/// without a picture it looks exactly like one.
class EmojiArt extends StatelessWidget {
  const EmojiArt(
    this.picture, {
    super.key,
    this.size = 32,
    this.semanticLabel,
    this.backdrop,
    this.fallback = Icons.auto_awesome_rounded,
  });

  /// The picture's key, such as apple for assets/emoji/apple.png, usually
  /// from one of the resolvers in pictures.dart. Null or unknown shows
  /// [fallback].
  final String? picture;

  /// Width and height in logical pixels, the backdrop included.
  final double size;

  /// What a screen reader says. Leave it null when the text beside the
  /// picture already says it: the picture is then left out.
  final String? semanticLabel;

  /// The accent color of the soft tile behind the picture, or null for none.
  final Color? backdrop;

  /// The icon to show when there is no picture.
  final IconData fallback;

  /// How much of a tile of 40 px or more the picture fills on a backdrop.
  static const backdropFill = 0.62;

  /// How much of a tile of [size] the picture fills: [backdropFill] from
  /// 40 px up, a little more on smaller tiles (70 % at 24 px), so the
  /// picture on a small tile stays easy to make out.
  static double fillFor(double size) => backdropFill + (40 - size).clamp(0, 16) * 0.005;

  /// The size the bundled images are drawn at; never decoded larger.
  static const sourcePixels = 128;

  /// Whether [picture] names one of the bundled pictures.
  static bool has(String? picture) => picture != null && emojiKeys.contains(picture);

  /// The asset path of a picture key.
  static String assetOf(String picture) => 'assets/emoji/$picture.png';

  @override
  Widget build(BuildContext context) {
    final tint = backdrop;
    final inner = tint == null ? size : size * fillFor(size);
    final iconSize = tint == null ? size * 0.8 : size * 0.52;
    final iconColor = tint ?? context.k.inkMuted;
    Widget icon() => Icon(fallback, size: iconSize, color: iconColor);

    final Widget art;
    if (has(picture)) {
      final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3;
      art = Image.asset(
        assetOf(picture!),
        width: inner,
        height: inner,
        fit: BoxFit.contain,
        // At least one pixel: Image refuses a cache width of 0, which a
        // size of 0 would ask for.
        cacheWidth: (inner * ratio).ceil().clamp(1, sourcePixels),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        // Pictures decode in a moment; fading them in hides the pop.
        frameBuilder: (context, child, frame, sync) => sync
            ? child
            : AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child: child,
              ),
        errorBuilder: (_, _, _) => icon(),
      );
    } else {
      art = icon();
    }

    final Widget box = tint == null
        ? SizedBox.square(dimension: size, child: Center(child: art))
        : Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(size * 0.34),
            ),
            child: art,
          );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: box)
        : Semantics(image: true, label: label, child: ExcludeSemantics(child: box));
  }
}

/// The license entry for the pictures, as Settings › Licenses lists it.
/// The noto-emoji repository's LICENSE has been the OFL since July 2024,
/// while its README still says the images are under Apache 2.0, so both
/// texts are listed and either reading is covered.
Stream<LicenseEntry> artLicenses() async* {
  final ofl = await rootBundle.loadString(emojiLicenseAsset);
  final apache = await rootBundle.loadString(emojiApacheLicenseAsset);
  yield LicenseEntryWithLineBreaks(const ['Noto Emoji'], '$ofl\n\n$apache');
}

var _licensesAdded = false;

/// Adds the pictures' license to the app's licenses, which Settings ›
/// Licenses shows: the Noto images may ship only with their copyright
/// notice and license. Call it once at start, in main; calling it again
/// adds nothing.
void registerArtLicenses() {
  if (_licensesAdded) return;
  _licensesAdded = true;
  LicenseRegistry.addLicense(artLicenses);
}
