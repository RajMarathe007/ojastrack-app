/// Masters' water sizes put together: the built-in sizes with your changes,
/// and the sizes you added. The Log water sheet, Quick add, the day's list,
/// voice and one-tap water (the home-screen widget, the alert's water
/// button ("+250 ml") and a spoken "drank water") all read them from one
/// [WaterSizeBook].
library;

import '../core/format.dart';
import '../data/db/database.dart';
import 'hydration.dart';
import 'masters.dart';

/// A water size that comes with the app.
class BuiltinWaterSize {
  const BuiltinWaterSize(this.name, this.ml);

  /// Its name, which is also its key: [builtinId] of it holds your change
  /// to it, so it stays the same from one version to the next.
  final String name;
  final int ml;
}

/// The built-in sizes in their starting order: the Log water sheet's pills.
/// Voice knows them by these names too: "a mug", "2 small bottles".
const builtinWaterSizes = [
  BuiltinWaterSize('Small glass', 150),
  BuiltinWaterSize(oneTapBuiltin, oneTapDefaultMl),
  BuiltinWaterSize('Mug', 300),
  BuiltinWaterSize('Small bottle', 500),
  BuiltinWaterSize('Sports bottle', 750),
  BuiltinWaterSize('Bottle', 1000),
];

/// The built-in size one-tap water adds until you choose another.
const oneTapBuiltin = 'Glass';

/// What one-tap water adds when nothing else says: the built-in glass.
const oneTapDefaultMl = 250;

/// The smallest and largest a size can be, in ml (as a drink you log).
const waterSizeMinMl = 50;
const waterSizeMaxMl = 2000;

/// The longest a size's name can be (the name column's limit).
const waterSizeNameMaxLength = 40;

/// The longest its words can be, all together.
const waterSizeWordsMaxLength = 200;

/// The pictures a water size can have, by key. Kept as a key, so a key this
/// version doesn't know shows the one its amount suggests.
abstract final class WaterIcon {
  static const glass = 'glass';
  static const cup = 'cup';
  static const mug = 'mug';
  static const tea = 'tea';
  static const bottle = 'bottle';

  static const all = [glass, cup, mug, tea, bottle];

  /// [key] when it is one of [all], else null.
  static String? of(String? key) => all.contains(key) ? key : null;
}

/// Whether a size kept with these values is just the built-in size [b] as
/// the app has it: its own name and amount, the picture its amount
/// suggests, and no words. Hidden, its place and one tap are not values.
/// WaterSizeEntry.isChanged and the water size editor's save both go by
/// this, so a size the list shows as built in is one a save keeps built in.
bool sameAsBuiltinSize(
  BuiltinWaterSize b, {
  required String name,
  required int ml,
  required String? icon,
  required String? words,
}) =>
    name.trim() == b.name && ml == b.ml && WaterIcon.of(icon) == null && commaList(words).isEmpty;

/// One water size as Masters shows it: a built-in one, as the app has it or
/// with your change, or one of your own.
class WaterSizeEntry {
  const WaterSizeEntry._(this.id, {this.builtin, this.row, this.index = 0});

  /// Your size's row id, or [builtinId] of a built-in size's name.
  final String id;

  /// The built-in size as the app has it; null for one of your own.
  final BuiltinWaterSize? builtin;

  /// Your row: your own size, or your change to the built-in one.
  final WaterPresetRow? row;

  /// A built-in size's place in [builtinWaterSizes], where it starts.
  final int index;

  bool get isBuiltin => builtin != null;

  /// One you added, not one that comes with the app.
  bool get isYours => builtin == null;

  String get name {
    final n = row?.name.trim() ?? '';
    return n.isNotEmpty ? n : builtin?.name ?? row!.name;
  }

  int get ml {
    final m = row?.ml;
    return m != null && m >= waterSizeMinMl && m <= waterSizeMaxMl ? m : builtin?.ml ?? oneTapDefaultMl;
  }

  /// A key from [WaterIcon], or null for the one its amount suggests.
  String? get icon => WaterIcon.of(row?.icon);

  /// Words you might say for it, as you wrote them.
  List<String> get words => commaList(row?.words);

  /// Its place in your order.
  int get position => row?.position ?? index;

  /// Left out of the sheet's pills; one-tap water and voice still use it.
  bool get hidden => row?.hidden ?? false;

  /// Its row says it is the one-tap amount (see [WaterSizeBook.oneTap]).
  bool get oneTapOn => row?.oneTap ?? false;

  /// A built-in size whose name, amount, picture or words you changed. One
  /// you only hid, moved or made the one-tap size is not. Its values are
  /// read as the app uses them, as the size editor starts from them.
  bool get isChanged {
    final b = builtin, r = row;
    if (b == null || r == null) return false;
    return !sameAsBuiltinSize(b, name: name, ml: ml, icon: icon, words: r.words);
  }

  /// One you added, or a built-in one you renamed or resized: a size of
  /// your own making, which Quick add offers first and voice knows by name.
  bool get isYourSize => builtin == null || name != builtin!.name || ml != builtin!.ml;

  /// "Glass · 250 ml".
  String get label => '$name · ${fmtMl(ml)}';

  /// Whether [query] (normalized) is in its name or one of its words.
  bool matches(String query) =>
      query.isEmpty || normalizeName(name).contains(query) || words.any((w) => normalizeName(w).contains(query));

  @override
  String toString() => 'WaterSizeEntry($id)';
}

/// The built-in sizes and your rows together, as one list in your order.
class WaterSizeBook {
  WaterSizeBook._(this.entries, this.oneTap) {
    for (final e in entries) {
      _byId[e.id] = e;
    }
  }

  /// [rows] are your sizes and your changes to built-in ones (rows whose id
  /// comes from [builtinId]). Deleted rows are left out; of two of your
  /// sizes with the same name (as two phones can make them), the one saved
  /// last is kept.
  factory WaterSizeBook.of(Iterable<WaterPresetRow> rows) {
    final changes = <String, WaterPresetRow>{};
    final mine = <String, WaterPresetRow>{};
    for (final r in rows) {
      if (r.deletedAt != null) continue;
      final key = builtinKeyOf(r.id);
      if (key != null) {
        changes[key] = r;
        continue;
      }
      final name = normalizeName(r.name);
      if (name.isEmpty) continue;
      final had = mine[name];
      if (had == null || r.updatedAt.isAfter(had.updatedAt)) mine[name] = r;
    }
    final entries = <WaterSizeEntry>[
      for (final (i, b) in builtinWaterSizes.indexed)
        WaterSizeEntry._(builtinId(b.name), builtin: b, row: changes[normalizeName(b.name)], index: i),
      for (final r in mine.values) WaterSizeEntry._(r.id, row: r, index: builtinWaterSizes.length),
    ]..sort(_inOrder);
    // Only one is meant to be on; if sync left two, the newest wins, and
    // with none it is the built-in glass.
    WaterSizeEntry? tap;
    for (final e in entries) {
      if (e.oneTapOn && (tap == null || e.row!.updatedAt.isAfter(tap.row!.updatedAt))) tap = e;
    }
    tap ??= entries.firstWhere((e) => e.builtin?.name == oneTapBuiltin);
    return WaterSizeBook._(List.unmodifiable(entries), tap);
  }

  /// The built-in sizes alone, as the app has them.
  static final builtIn = WaterSizeBook.of(const []);

  /// Every size in your order, hidden ones too.
  final List<WaterSizeEntry> entries;

  /// The size one-tap water adds.
  final WaterSizeEntry oneTap;

  final _byId = <String, WaterSizeEntry>{};

  static int _inOrder(WaterSizeEntry a, WaterSizeEntry b) {
    final byPosition = a.position.compareTo(b.position);
    if (byPosition != 0) return byPosition;
    if (a.isBuiltin != b.isBuiltin) return a.isBuiltin ? -1 : 1;
    if (a.isBuiltin) return a.index.compareTo(b.index);
    final byMl = a.ml.compareTo(b.ml);
    return byMl != 0 ? byMl : a.row!.createdAt.compareTo(b.row!.createdAt);
  }

  /// What one-tap water adds, in ml.
  int get oneTapMl => oneTap.ml;

  /// The sizes the Log water sheet offers, in your order.
  List<WaterSizeEntry> get visible => [for (final e in entries) if (!e.hidden) e];

  int get builtInCount => builtinWaterSizes.length;

  int get yoursCount => entries.where((e) => e.isYours).length;

  int get changedCount => entries.where((e) => e.isChanged).length;

  /// The place after the last size, for one you add.
  int get nextPosition => entries.fold(-1, (n, e) => e.position > n ? e.position : n) + 1;

  WaterSizeEntry? byId(String? id) => id == null ? null : _byId[id];

  /// The size other than [id] that already goes by [name], or null.
  WaterSizeEntry? taken(String name, {String? id}) {
    final n = normalizeName(name);
    if (n.isEmpty) return null;
    for (final e in entries) {
      if (e.id != id && normalizeName(e.name) == n) return e;
    }
    return null;
  }

  /// The size a drink of [ml] goes by: one of that amount of your own
  /// making first (see [WaterSizeEntry.isYourSize]), then one the Log water
  /// sheet shows, then a hidden one; null when no size holds [ml].
  WaterSizeEntry? sizeFor(int ml) {
    final same = [for (final e in entries) if (e.ml == ml) e];
    for (final e in same) {
      if (!e.hidden && e.isYourSize) return e;
    }
    for (final e in same) {
      if (!e.hidden) return e;
    }
    return same.isNotEmpty ? same.first : null;
  }

  /// The name for a drink of [ml]: the name of the size it goes by
  /// ([sizeFor]), else the usual word for it ("Glass").
  String labelFor(int ml) => sizeFor(ml)?.name ?? containerName(ml);

  /// Quick add's amounts: the sizes of your own making first (see
  /// [WaterSizeEntry.isYourSize]), in your order, then [learned], the
  /// amounts you log most; [count] in all.
  List<int> quickAmounts(List<int> learned, {int count = 4}) {
    final out = <int>[];
    for (final e in entries) {
      if (!e.hidden && e.isYourSize && !out.contains(e.ml)) out.add(e.ml);
    }
    for (final ml in learned) {
      if (!out.contains(ml)) out.add(ml);
    }
    return out.take(count).toList();
  }

  /// What you might say for a size, with its amount, hidden ones too: the
  /// names of sizes of your own making and the words you gave any size,
  /// then the names of the built-in sizes you left alone. Where two say the
  /// same, the first is meant.
  List<(String, int)> get spoken => [
        for (final e in entries) ...[
          if (e.isYourSize) (e.name, e.ml),
          for (final w in e.words) (w, e.ml),
        ],
        for (final e in entries)
          if (!e.isYourSize) (e.name, e.ml),
      ];
}
