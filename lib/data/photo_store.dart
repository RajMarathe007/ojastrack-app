import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../domain/body_types.dart';
import '../domain/profile_crop.dart';
import '../domain/schedule_types.dart';
import 'db/database.dart';

/// A picture ready to keep: a JPEG of at most [PhotoStore.maxSide] px and a
/// small one for lists, both turned the right way up.
class PreparedPhoto {
  const PreparedPhoto({required this.image, required this.thumb, required this.width, required this.height});

  final Uint8List image;
  final Uint8List thumb;
  final int width;
  final int height;
}

/// Shrinks a picked picture for keeping, off the main thread on the phone.
/// Throws [FormatException] when the bytes are not a picture it can read.
Future<PreparedPhoto> preparePhoto(Uint8List bytes) => compute(_prepare, bytes);

PreparedPhoto _prepare(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('That file is not a picture OjasTrack can read.');
  final upright = img.bakeOrientation(decoded);
  img.Image fit(img.Image i, int max) {
    if (i.width <= max && i.height <= max) return i;
    return i.width >= i.height
        ? img.copyResize(i, width: max, interpolation: img.Interpolation.average)
        : img.copyResize(i, height: max, interpolation: img.Interpolation.average);
  }

  final full = fit(upright, PhotoStore.maxSide);
  final small = fit(full, PhotoStore.thumbSide);
  return PreparedPhoto(
    image: img.encodeJpg(full, quality: 82),
    thumb: img.encodeJpg(small, quality: 76),
    width: full.width,
    height: full.height,
  );
}

/// The square [crop] of [image] (a kept picture) as a JPEG of at most
/// [maxSide] px: the small picture a framed profile picture shows. Off the
/// main thread on the phone. Throws [FormatException] when the bytes are
/// not a picture it can read.
Future<Uint8List> cropPhoto(Uint8List image, ProfileCrop crop, {int maxSide = 512}) =>
    compute(_crop, (image, crop, maxSide));

Uint8List _crop((Uint8List, ProfileCrop, int) input) {
  final (bytes, crop, maxSide) = input;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('That file is not a picture OjasTrack can read.');
  final upright = img.bakeOrientation(decoded);
  // Turned clockwise, as the crop screen shows it.
  final turned = crop.turns % 4 == 0 ? upright : img.copyRotate(upright, angle: 90 * (crop.turns % 4));
  final r = crop.pixels(upright.width, upright.height);
  var square = img.copyCrop(turned, x: r.left, y: r.top, width: r.side, height: r.side);
  if (square.width > maxSide) {
    square = img.copyResize(square, width: maxSide, height: maxSide, interpolation: img.Interpolation.average);
  }
  return img.encodeJpg(square, quality: 86);
}

/// Photos you take in the app: progress, meal, profile and exercise photos.
/// They live in the database on the phone (so backups carry them) and are
/// never sent to a server.
class PhotoStore {
  PhotoStore(this._db);

  final OjasDatabase _db;

  /// Longest side of a kept picture and of its thumbnail, in pixels.
  static const maxSide = 1600;
  static const thumbSide = 360;

  /// Thumbnails read recently, so lists scroll without reading them again.
  static final _thumbs = <String, Uint8List>{};
  static const _cacheSize = 160;

  /// Forgets the thumbnails read so far, after a restore has replaced the
  /// photos, so no list shows a picture that is no longer there.
  static void clearCache() => _thumbs.clear();

  /// Photos that are not deleted, newest first; filtered by [kind] and [refId].
  Stream<List<PhotoRow>> watch({PhotoKind? kind, String? refId}) {
    final q = _db.select(_db.photos)
      ..where((p) {
        Expression<bool> e = p.deletedAt.isNull();
        if (kind != null) e = e & p.kind.equalsValue(kind);
        if (refId != null) e = e & p.refId.equals(refId);
        return e;
      })
      // Ties go to the one added last.
      ..orderBy([(p) => OrderingTerm.desc(p.takenAt), (p) => OrderingTerm.desc(p.rowId)]);
    return q.watch();
  }

  /// Like [watch], once.
  Future<List<PhotoRow>> list({PhotoKind? kind, String? refId}) => watch(kind: kind, refId: refId).first;

  /// Keeps [photo] and returns its id.
  Future<String> add(
    PreparedPhoto photo, {
    required PhotoKind kind,
    required DateTime at,
    String? refId,
    BodyPose? pose,
    String? note,
  }) =>
      _db.transaction(() async {
        final row = await _db.into(_db.photos).insertReturning(PhotosCompanion.insert(
              kind: kind,
              refId: Value(refId),
              day: dateKey(at),
              takenAt: at,
              pose: Value(pose),
              width: Value(photo.width),
              height: Value(photo.height),
              note: Value(note),
            ));
        await _db.into(_db.photoBlobs).insert(
              PhotoBlobsCompanion.insert(photoId: row.id, image: photo.image, thumb: photo.thumb),
            );
        return row.id;
      });

  /// The small picture for lists, or null if the photo is gone.
  Future<Uint8List?> thumb(String id) async {
    final cached = _thumbs.remove(id);
    if (cached != null) return _thumbs[id] = cached;
    final bytes = await _blob(id, _db.photoBlobs.thumb);
    if (bytes != null) {
      _thumbs[id] = bytes;
      if (_thumbs.length > _cacheSize) _thumbs.remove(_thumbs.keys.first);
    }
    return bytes;
  }

  /// The full picture, or null if the photo is gone.
  Future<Uint8List?> image(String id) => _blob(id, _db.photoBlobs.image);

  Future<Uint8List?> _blob(String id, GeneratedColumn<Uint8List> column) async {
    final q = _db.selectOnly(_db.photoBlobs)
      ..addColumns([column])
      ..where(_db.photoBlobs.photoId.equals(id));
    return (await q.getSingleOrNull())?.read(column);
  }

  Future<void> update(String id, PhotosCompanion changes) =>
      (_db.update(_db.photos)..where((p) => p.id.equals(id))).write(changes.copyWith(updatedAt: Value(DateTime.now())));

  /// Keeps [photo] as the one live photo of [kind] (the profile picture):
  /// adds it and hides every other, in one go, so two saves at once still
  /// leave one. Returns its id and the ids it hid, for [undoReplace].
  Future<(String, List<String>)> replace(
    PreparedPhoto photo, {
    required PhotoKind kind,
    required DateTime at,
    String? note,
  }) =>
      _db.transaction(() async {
        final id = await add(photo, kind: kind, at: at, note: note);
        final others = await (_db.select(_db.photos)
              ..where((p) => p.kind.equalsValue(kind) & p.deletedAt.isNull() & p.id.equals(id).not()))
            .get();
        for (final o in others) {
          await remove(o.id);
        }
        return (id, [for (final o in others) o.id]);
      });

  /// Takes back a [replace] that added [id] and hid [hidden], while [id] is
  /// still the one live photo of [kind]; after any other change it would
  /// leave two, so it does nothing. Returns whether it took it back.
  Future<bool> undoReplace(String id, List<String> hidden, {required PhotoKind kind}) => _db.transaction(() async {
        final live = await _live(kind);
        if (live.length != 1 || live.single.id != id) return false;
        await remove(id);
        for (final h in hidden) {
          await restore(h);
        }
        return true;
      });

  /// Brings back [ids] (photos of [kind] just removed) unless another photo
  /// of [kind] is live by now. Returns whether it brought them back.
  Future<bool> restoreIfNone(List<String> ids, {required PhotoKind kind}) => _db.transaction(() async {
        if ((await _live(kind)).isNotEmpty) return false;
        for (final id in ids) {
          await restore(id);
        }
        return true;
      });

  /// Hides every photo of [kind] in one write; returns their ids, for
  /// [restoreIfNone].
  Future<List<String>> removeAll({required PhotoKind kind}) => _db.transaction(() async {
        final ids = [for (final p in await _live(kind)) p.id];
        for (final id in ids) {
          await remove(id);
        }
        return ids;
      });

  Future<List<PhotoRow>> _live(PhotoKind kind) =>
      (_db.select(_db.photos)..where((p) => p.kind.equalsValue(kind) & p.deletedAt.isNull())).get();

  /// Hides a photo; [restore] brings it back until [purgeRemoved] runs.
  Future<void> remove(String id) => update(id, PhotosCompanion(deletedAt: Value(DateTime.now())));

  Future<void> restore(String id) => update(id, const PhotosCompanion(deletedAt: Value(null)));

  /// Frees the space of photos removed more than [after] ago; returns how many.
  Future<int> purgeRemoved({Duration after = const Duration(days: 3), DateTime? now}) =>
      _db.transaction(() async {
        final cutoff = (now ?? DateTime.now()).subtract(after);
        final gone = await (_db.select(_db.photos)..where((p) => p.deletedAt.isSmallerThanValue(cutoff))).get();
        if (gone.isEmpty) return 0;
        final ids = [for (final p in gone) p.id];
        await (_db.delete(_db.photoBlobs)..where((b) => b.photoId.isIn(ids))).go();
        await (_db.delete(_db.photos)..where((p) => p.id.isIn(ids))).go();
        for (final id in ids) {
          _thumbs.remove(id);
        }
        return ids.length;
      });
}
