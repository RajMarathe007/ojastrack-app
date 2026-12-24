/// Rules shared by Masters: your own foods, meals, exercises, activity
/// types, routines and water sizes, and your changes to the built-in ones.
library;

/// The start of the id of a row that holds your change to a built-in item.
const builtinPrefix = 'builtin:';

/// [name] the way Masters compares names: trimmed, in lower case, with
/// single spaces. Two items whose names match this way are the same item.
String normalizeName(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The id of the row that holds your change to the built-in item called
/// [name]. It is the same on every phone, so the newest change wins in sync.
String builtinId(String name) => '$builtinPrefix${normalizeName(name)}';

/// Whether [id] holds a change to a built-in item, not an item of your own.
bool isBuiltinId(String id) => id.startsWith(builtinPrefix);

/// The built-in item that the row [id] changes, by its normalized name;
/// null for an item of your own.
String? builtinKeyOf(String id) => isBuiltinId(id) ? id.substring(builtinPrefix.length) : null;

/// The words in [text], a list with commas between ("chapati, phulka"),
/// trimmed and without empty ones.
List<String> commaList(String? text) => [
      for (final w in (text ?? '').split(','))
        if (w.trim().isNotEmpty) w.trim(),
    ];

/// [words] as one list with commas between, or null when there are none.
String? commaText(Iterable<String> words) {
  final list = [for (final w in words) if (w.trim().isNotEmpty) w.trim()];
  return list.isEmpty ? null : list.join(', ');
}

/// The units an amount in one of your meals can be in.
abstract final class PartUnit {
  static const piece = 'piece';
  static const serving = 'serving';
  static const g = 'g';
  static const ml = 'ml';

  static const all = [piece, serving, g, ml];
}
