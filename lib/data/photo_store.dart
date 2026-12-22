import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../domain/body_types.dart';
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
      ..orderBy([(p) => OrderingTerm.desc(p.takenAt)]);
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
