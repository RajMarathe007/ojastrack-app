import 'package:drift/drift.dart';

import '../../data/db/database.dart';

/// Job applications and their interview rounds in the local database.
/// Deleting is soft (deletedAt and updatedAt are set), so a sync can pass a
/// delete on, and every change sets updatedAt.
class InterviewRepository {
  /// [now] stamps updatedAt and deletedAt; tests can pin it.
  InterviewRepository(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final OjasDatabase _db;
  final DateTime Function() _now;

  /// Applications not deleted, in their order within a stage.
  Stream<List<ApplicationRow>> watchApplications() => (_db.select(_db.jobApplications)
        ..where((a) => a.deletedAt.isNull())
        ..orderBy([(a) => OrderingTerm.asc(a.position), (a) => OrderingTerm.desc(a.createdAt)]))
      .watch();

  /// Rounds not deleted, by time.
  Stream<List<RoundRow>> watchRounds() => (_db.select(_db.interviewRounds)
        ..where((r) => r.deletedAt.isNull())
        ..orderBy([(r) => OrderingTerm.asc(r.at), (r) => OrderingTerm.asc(r.createdAt)]))
      .watch();

  /// Rounds an application has (not deleted), read from the database.
  Future<int> roundCount(String applicationId) async {
    final n = _db.interviewRounds.id.count();
    final q = _db.selectOnly(_db.interviewRounds)
      ..addColumns([n])
      ..where(_db.interviewRounds.applicationId.equals(applicationId) & _db.interviewRounds.deletedAt.isNull());
    return (await q.getSingle()).read(n) ?? 0;
  }

  Future<String> addApplication(JobApplicationsCompanion a) async =>
      (await _db.into(_db.jobApplications).insertReturning(a)).id;

  Future<void> updateApplication(String id, JobApplicationsCompanion changes) =>
      (_db.update(_db.jobApplications)..where((a) => a.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now())));

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateApplications(Map<String, JobApplicationsCompanion> changes) => _db.batch((b) {
        for (final e in changes.entries) {
          b.update(_db.jobApplications, e.value.copyWith(updatedAt: Value(_now())), where: (a) => a.id.equals(e.key));
        }
      });

  /// Soft-deletes an application and its rounds; returns the time used, for
  /// [restoreApplication].
  Future<DateTime> deleteApplication(String id) => _db.transaction(() async {
        final at = _now();
        await (_db.update(_db.interviewRounds)..where((r) => r.applicationId.equals(id) & r.deletedAt.isNull()))
            .write(InterviewRoundsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.jobApplications)..where((a) => a.id.equals(id)))
            .write(JobApplicationsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        return at;
      });

  /// Brings back an application and the rounds deleted with it at [at].
  Future<void> restoreApplication(String id, DateTime at) => _db.transaction(() async {
        // Times are stored to the second.
        final since = at.subtract(const Duration(seconds: 2));
        await (_db.update(_db.interviewRounds)
              ..where((r) => r.applicationId.equals(id) & r.deletedAt.isBiggerOrEqualValue(since)))
            .write(InterviewRoundsCompanion(deletedAt: const Value(null), updatedAt: Value(_now())));
        await updateApplication(id, const JobApplicationsCompanion(deletedAt: Value(null)));
      });

  Future<String> addRound(InterviewRoundsCompanion r) async => (await _db.into(_db.interviewRounds).insertReturning(r)).id;

  Future<void> updateRound(String id, InterviewRoundsCompanion changes) =>
      (_db.update(_db.interviewRounds)..where((r) => r.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now())));

  Future<void> deleteRound(String id) => updateRound(id, InterviewRoundsCompanion(deletedAt: Value(_now())));

  Future<void> restoreRound(String id) => updateRound(id, const InterviewRoundsCompanion(deletedAt: Value(null)));
}
