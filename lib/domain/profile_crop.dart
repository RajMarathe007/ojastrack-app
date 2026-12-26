import 'dart:math' as math;

/// How a profile picture is framed: the square of the photo it shows, after
/// the photo is turned [turns] quarter turns clockwise.
///
/// [x] and [y] are the square's centre as fractions of the turned photo's
/// width and height, and [side] is its side as a fraction of the turned
/// photo's shorter side, so a framing fits the photo at any size. The
/// framing is kept with the picture, so cropping it again starts from where
/// you left it, and the whole photo is still there to zoom back out to.
class ProfileCrop {
  const ProfileCrop({this.turns = 0, this.x = 0.5, this.y = 0.5, this.side = 1});

  /// Quarter turns clockwise, 0 to 3.
  final int turns;
  final double x;
  final double y;
  final double side;

  /// How the photo looked before it was framed: the middle square of it,
  /// as large as it goes.
  static const whole = ProfileCrop();

  /// The smallest square, as a fraction of the shorter side of a photo of
  /// [width] × [height]: 160 px, or a tenth of the shorter side if that is
  /// more, so a picture is never blown up from a few pixels.
  static double smallest(int width, int height) {
    final short = math.max(1, math.min(width, height));
    return math.min(1, math.max(0.1, 160 / short));
  }

  /// A photo's width and height after [turns] quarter turns.
  static (int, int) turnedSize(int width, int height, int turns) => turns.isOdd ? (height, width) : (width, height);

  /// This framing on a photo of [width] × [height] (before it is turned):
  /// the square no larger than the shorter side and no smaller than
  /// [smallest], and wholly on the photo.
  ProfileCrop fitted(int width, int height) {
    final t = turns % 4;
    final (w, h) = turnedSize(width, height, t);
    final short = math.max(1, math.min(w, h));
    final s = side.isFinite ? side.clamp(smallest(w, h), 1.0) : 1.0;
    // Half the square as fractions of the turned width and height.
    final halfX = s * short / math.max(1, w) / 2, halfY = s * short / math.max(1, h) / 2;
    double keep(double v, double half) => v.isFinite ? v.clamp(half, 1 - half) : 0.5;
    return ProfileCrop(turns: t, x: keep(x, halfX), y: keep(y, halfY), side: s);
  }

  /// The square in pixels of the turned photo, for a photo of [width] ×
  /// [height] before it is turned.
  ({int left, int top, int side}) pixels(int width, int height) {
    final f = fitted(width, height);
    final (w, h) = turnedSize(width, height, f.turns);
    final short = math.max(1, math.min(w, h));
    final s = (f.side * short).round().clamp(1, short);
    return (
      left: (f.x * w - s / 2).round().clamp(0, w - s),
      top: (f.y * h - s / 2).round().clamp(0, h - s),
      side: s,
    );
  }

  /// The same framing with the photo turned a quarter clockwise: what was
  /// at the left edge comes to the top.
  ProfileCrop turnedRight() => ProfileCrop(turns: (turns + 1) % 4, x: 1 - y, y: x, side: side);

  ProfileCrop copyWith({int? turns, double? x, double? y, double? side}) =>
      ProfileCrop(turns: turns ?? this.turns, x: x ?? this.x, y: y ?? this.y, side: side ?? this.side);

  /// As kept in the picture's note: "crop:1,0.5000,0.4200,0.6000".
  String encode() => '$_tag${turns % 4},${_n(x)},${_n(y)},${_n(side)}';

  /// The framing kept in [note], or null when there is none.
  static ProfileCrop? decode(String? note) {
    if (note == null || !note.startsWith(_tag)) return null;
    final parts = note.substring(_tag.length).split(',');
    if (parts.length != 4) return null;
    final turns = int.tryParse(parts[0]);
    final values = [for (final p in parts.skip(1)) double.tryParse(p)];
    if (turns == null || turns < 0 || turns > 3 || values.any((v) => v == null || !v.isFinite)) return null;
    final x = values[0]!, y = values[1]!, side = values[2]!;
    if (side <= 0) return null;
    return ProfileCrop(turns: turns, x: x, y: y, side: side);
  }

  static const _tag = 'crop:';
  static String _n(double v) => v.toStringAsFixed(4);

  @override
  bool operator ==(Object other) =>
      other is ProfileCrop && other.turns == turns && other.x == x && other.y == y && other.side == side;

  @override
  int get hashCode => Object.hash(turns, x, y, side);

  @override
  String toString() => 'ProfileCrop(${encode()})';
}
