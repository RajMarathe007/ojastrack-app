/// Saving water sizes: your own, your changes to the built-in ones, hiding,
/// moving, choosing the one-tap size and putting a built-in one back.
library;

import 'package:drift/drift.dart' show Value;

import '../../data/db/database.dart';
import '../../domain/masters.dart';
import '../../domain/water_sizes.dart';
import 'masters_controller.dart';

/// The fields of the water size editor that can be wrong.
enum WaterSizeField { name, ml, words }

/// A water size as the editor holds it.
class WaterSizeForm {
  WaterSizeForm({this.name = '', this.ml = 300, this.icon, this.words = '', this.hidden = false});

  /// The size [e] as it is now.
  factory WaterSizeForm.of(WaterSizeEntry e) =>
      WaterSizeForm(name: e.name, ml: e.ml, icon: e.icon, words: commaText(e.words) ?? '', hidden: e.hidden);

  /// The built-in size [b] as the app has it.
  factory WaterSizeForm.ofBuiltin(BuiltinWaterSize b) => WaterSizeForm(name: b.name, ml: b.ml);

  /// A new size of yours to start from [e], called "Mug (copy)" for Mug.
  /// Its words stay with [e].
  factory WaterSizeForm.copyOf(WaterSizeEntry e) => WaterSizeForm.of(e)
    ..name = copyName(e.name)
    ..words = ''
    ..hidden = false;

  /// "Mug (copy)", cut to fit a size's name.
  static String copyName(String name) {
    const tail = ' (copy)';
    final n = name.trim();
    return n.length + tail.length <= waterSizeNameMaxLength
        ? '$n$tail'
        : '${n.substring(0, waterSizeNameMaxLength - tail.length).trimRight()}$tail';
  }

  String name;
  int ml;

  /// A key from [WaterIcon], or null for the one its amount suggests.
  String? icon;

  /// Words you might say for it, with commas between.
  String words;
  bool hidden;

  /// What is wrong, by field; empty when it can be saved. A name another
  /// size in [book] (not the one with [id]) already has is refused.
  Map<WaterSizeField, String> problems(WaterSizeBook book, {String? id}) {
    final out = <WaterSizeField, String>{};
    final n = name.trim();
    if (n.isEmpty) {
      out[WaterSizeField.name] = 'Give it a name';
    } else if (n.length > waterSizeNameMaxLength) {
      out[WaterSizeField.name] = 'At most $waterSizeNameMaxLength letters';
    } else if (book.taken(n, id: id) case final other?) {
      out[WaterSizeField.name] = 'There is already a size called ${other.name}';
    }
    if (ml < waterSizeMinMl || ml > waterSizeMaxMl) {
      out[WaterSizeField.ml] = 'From $waterSizeMinMl to $waterSizeMaxMl ml';
    }
    if (words.trim().length > waterSizeWordsMaxLength) {
      out[WaterSizeField.words] = 'At most $waterSizeWordsMaxLength letters';
    }
    return out;
  }

  /// The row's values, in the place [position].
  WaterPresetsCompanion toCompanion({required int position, required bool oneTap}) => WaterPresetsCompanion(
        name: Value(name.trim()),
        ml: Value(ml.clamp(waterSizeMinMl, waterSizeMaxMl)),
        icon: Value(WaterIcon.of(icon)),
        position: Value(position),
        hidden: Value(hidden),
        oneTap: Value(oneTap),
        words: Value(commaText(commaList(words))),
      );

  /// Nothing differs from the built-in size [b] as the app has it, and it
  /// isn't hidden. What a save would keep is judged by sameAsBuiltinSize,
  /// as the Water sizes list judges whether a size is changed.
  bool sameAs(BuiltinWaterSize b) =>
      !hidden &&
      sameAsBuiltinSize(b, name: name, ml: ml.clamp(waterSizeMinMl, waterSizeMaxMl), icon: icon, words: words);
}

/// Writes that change water sizes.
extension WaterSizeWrites on MastersController {
  /// Saves [form] as the size [entry], or as a new one of yours at the end
  /// of your order when [entry] is null. Whether a size is the one-tap
  /// size stays as it was. A built-in size saved just as the app has it, in
  /// its own place, goes back to the built-in one. Returns the size's id.
  Future<String> saveWaterSize(WaterSizeEntry? entry, WaterSizeForm form) {
    if (entry == null) return addWaterPreset(form.toCompanion(position: waterSizes.nextPosition, oneTap: false));
    return _writeSize(entry, form, entry.position);
  }

  Future<String> _writeSize(WaterSizeEntry entry, WaterSizeForm form, int position) async {
    final b = entry.builtin;
    final values = form.toCompanion(position: position, oneTap: entry.oneTapOn);
    if (b == null) {
      await updateWaterPreset(entry.id, values);
      return entry.id;
    }
    if (form.sameAs(b) && position == entry.index && !entry.oneTapOn) {
      await resetBuiltinWaterPreset(b.name);
      return entry.id;
    }
    return saveBuiltinWaterPreset(b.name, values);
  }

  /// Hides [entry] from the Log water sheet, or shows it again.
  Future<void> hideWaterSize(WaterSizeEntry entry, bool hidden) =>
      saveWaterSize(entry, WaterSizeForm.of(entry)..hidden = hidden);

  /// Moves [entry] one place up ([by] is -1) or down (1). False when it is
  /// already at that end.
  Future<bool> moveWaterSize(WaterSizeEntry entry, int by) async {
    final order = [...waterSizes.entries];
    final i = order.indexWhere((e) => e.id == entry.id);
    final j = i + by;
    if (i < 0 || j < 0 || j >= order.length) return false;
    final other = order[j];
    order[j] = order[i];
    order[i] = other;
    await repo.transaction(() async {
      for (final (n, e) in order.indexed) {
        if (e.position != n) await _writeSize(e, WaterSizeForm.of(e), n);
      }
    });
    return true;
  }

  /// Saves [form] as the size [entry] (or as a new one of yours when it is
  /// null) and makes it the one-tap size, in one go. Returns its id.
  Future<String> saveWaterSizeForOneTap(WaterSizeEntry? entry, WaterSizeForm form) => repo.transaction(() async {
        final b = entry?.builtin;
        final String id;
        if (entry == null) {
          id = await addWaterPreset(form.toCompanion(position: waterSizes.nextPosition, oneTap: true));
        } else if (b == null) {
          await updateWaterPreset(entry.id, form.toCompanion(position: entry.position, oneTap: true));
          id = entry.id;
        } else if (b.name == oneTapBuiltin && form.sameAs(b) && entry.position == entry.index) {
          // The built-in glass as the app has it is the one-tap size when no
          // other is.
          await resetBuiltinWaterPreset(b.name);
          await useForOneTap(null);
          return entry.id;
        } else {
          id = await saveBuiltinWaterPreset(b.name, form.toCompanion(position: entry.position, oneTap: true));
        }
        await useForOneTap(id);
        return id;
      });

  /// Makes [entry] the size one-tap water adds: the "+250 ml" button on the
  /// home-screen widget and on water alerts, and a spoken "drank water".
  Future<void> useWaterSizeForOneTap(WaterSizeEntry entry) => repo.transaction(() async {
        final b = entry.builtin;
        if (entry.row == null && b != null) {
          // The built-in glass is the one-tap size when no other is.
          if (b.name == oneTapBuiltin) return useForOneTap(null);
          await saveBuiltinWaterPreset(
            b.name,
            WaterSizeForm.of(entry).toCompanion(position: entry.position, oneTap: true),
          );
        }
        await useForOneTap(entry.id);
      });

  /// Puts the built-in size [entry] back as the app has it, keeping where
  /// you put it, whether you hid it and whether it is the one-tap size;
  /// [undoResetWaterSize] with the entry as it was brings your change back.
  Future<void> resetWaterSize(WaterSizeEntry entry) =>
      _writeSize(entry, WaterSizeForm.ofBuiltin(entry.builtin!)..hidden = entry.hidden, entry.position);

  Future<void> undoResetWaterSize(WaterSizeEntry was) => _writeSize(was, WaterSizeForm.of(was), was.position);
}
