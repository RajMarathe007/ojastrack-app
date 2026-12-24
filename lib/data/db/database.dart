import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:uuid/uuid.dart';

import '../../domain/body_types.dart';
import '../../domain/interview_types.dart';
import '../../domain/prep_types.dart';
import '../../domain/profile_enums.dart';
import '../../domain/schedule_types.dart';
import '../../domain/settings.dart' show vacuumFailedKey;
import '../../domain/training_types.dart';
import 'connection.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// Every synced table carries these columns so the Go server can merge
/// changes later: UUID id, timestamps and a soft-delete marker.
mixin SyncColumns on Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@DataClassName('ProfileRow')
class Profiles extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get sex => textEnum<Sex>().nullable()();
  IntColumn get birthYear => integer().nullable()();
  RealColumn get heightCm => real().nullable()();
  RealColumn get weightKg => real()();
  TextColumn get goal => textEnum<Goal>()();
  TextColumn get activityLevel => textEnum<ActivityLevel>()();

  /// Minutes since midnight.
  IntColumn get wakeMin => integer().withDefault(const Constant(390))();
  IntColumn get sleepMin => integer().withDefault(const Constant(1350))();

  IntColumn get proteinOverrideG => integer().nullable()();
  IntColumn get waterOverrideMl => integer().nullable()();
  IntColumn get caloriesOverride => integer().nullable()();
  IntColumn get carbsOverrideG => integer().nullable()();
  IntColumn get fatOverrideG => integer().nullable()();

  /// Minutes of study you aim for on a study day.
  IntColumn get studyTargetMin => integer().withDefault(const Constant(90))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

/// Something you plan to do: a time, a duration and a day rule.
@DataClassName('ActivityRow')
class Activities extends Table with SyncColumns {
  TextColumn get title => text().withLength(min: 1, max: 60)();
  TextColumn get category => textEnum<KCategory>()();

  /// Key into the activity icon set; null uses the category icon.
  TextColumn get iconKey => text().nullable()();
  TextColumn get note => text().nullable()();

  /// Minutes since midnight.
  IntColumn get startMin => integer()();
  IntColumn get durationMin => integer()();

  TextColumn get repeat => textEnum<RepeatKind>()();

  /// Weekday bits (see DayMask) when [repeat] is "days".
  IntColumn get daysMask => integer().withDefault(const Constant(DayMask.everyDay))();

  /// "yyyy-mm-dd" when [repeat] is "once".
  TextColumn get onceDay => text().nullable()();

  /// Paused activities stay saved but do not appear in your day.
  BoolColumn get active => boolean().withDefault(const Constant(true))();

  /// Minutes before the start to alert: null uses your usual lead time,
  /// 0 alerts at the start and -1 turns the alert off.
  IntColumn get alertBefore => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// What happened to an activity on a given day. No row means "as planned".
@DataClassName('OccurrenceRow')
class Occurrences extends Table with SyncColumns {
  TextColumn get activityId => text().references(Activities, #id)();

  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  TextColumn get status => textEnum<OccurrenceStatus>()();

  /// New start time when moved within the same day.
  IntColumn get startMin => integer().nullable()();

  /// Target day when moved to another day.
  TextColumn get movedToDay => text().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {activityId, day},
      ];
}

@DataClassName('WaterLogRow')
class WaterLogs extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  DateTimeColumn get loggedAt => dateTime()();
  IntColumn get ml => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One thing you ate: a meal slot, what you typed and its protein (plus
/// optional carbs, fat and calories).
@DataClassName('MealLogRow')
class MealLogs extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  DateTimeColumn get loggedAt => dateTime()();

  /// "Breakfast", "Lunch", ... or a name you typed.
  TextColumn get slot => text().withLength(min: 1, max: 30)();
  TextColumn get description => text().withLength(min: 1, max: 200)();
  IntColumn get proteinG => integer()();
  IntColumn get carbsG => integer().nullable()();
  IntColumn get fatG => integer().nullable()();
  IntColumn get kcal => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A meal you starred for one-tap logging (one of My meals). It can be made
/// of foods ([SavedMealParts]); its protein, carbs, fat and calories are then
/// their sum, rounded.
@DataClassName('SavedMealRow')
class SavedMeals extends Table with SyncColumns {
  TextColumn get description => text().withLength(min: 1, max: 200)();

  /// The slot it is usually eaten in, if any.
  TextColumn get slot => text().nullable()();
  IntColumn get proteinG => integer()();
  IntColumn get carbsG => integer().nullable()();
  IntColumn get fatG => integer().nullable()();
  IntColumn get kcal => integer().nullable()();

  /// A key from the bundled food pictures, if you chose one.
  TextColumn get picture => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A workout you repeat, such as "Push day". Its days and time come from the
/// activity in your plan that schedules it; without one it is "any day".
@DataClassName('WorkoutPlanRow')
class WorkoutPlans extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// The scheduled activity (category workout) that sets its days and time.
  TextColumn get activityId => text().nullable()();
  TextColumn get iconKey => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// One exercise in a workout plan, with its targets.
@DataClassName('PlanExerciseRow')
class PlanExercises extends Table with SyncColumns {
  TextColumn get planId => text().references(WorkoutPlans, #id)();
  IntColumn get position => integer()();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get kind => textEnum<ExerciseKind>()();
  IntColumn get sets => integer()();

  /// Target reps (weighted and bodyweight exercises).
  IntColumn get reps => integer().nullable()();

  /// Starting weight; later sessions build on what you lifted last time.
  RealColumn get weightKg => real().nullable()();

  /// Target time in seconds (timed exercises).
  IntColumn get seconds => integer().nullable()();

  /// Rest after each set, in seconds.
  IntColumn get restSec => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One workout you did (or are doing: [endedAt] is null while it is live).
@DataClassName('SessionRow')
class WorkoutSessions extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  TextColumn get planId => text().nullable()();

  /// The activity in your plan that this workout ticked off, if any.
  TextColumn get activityId => text().nullable()();
  TextColumn get title => text().withLength(min: 1, max: 40)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();

  /// How it felt, 1 (rough) to 5 (great).
  IntColumn get feel => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One set in a session. Sets are created when the workout starts, filled in
/// as you go and marked [done]; sets left undone are dropped at the finish.
@DataClassName('SetLogRow')
class SetLogs extends Table with SyncColumns {
  TextColumn get sessionId => text().references(WorkoutSessions, #id)();
  TextColumn get exercise => text().withLength(min: 1, max: 60)();
  TextColumn get kind => textEnum<ExerciseKind>()();

  /// The exercise's place in the session, then the set's place within it.
  IntColumn get position => integer()();
  IntColumn get setIndex => integer()();
  IntColumn get reps => integer().nullable()();
  RealColumn get weightKg => real().nullable()();
  IntColumn get seconds => integer().nullable()();
  IntColumn get restSec => integer()();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
  DateTimeColumn get doneAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Something you are learning, such as "Go backend": modules of lessons,
/// run in order (active, up next, done).
@DataClassName('PrepTrackRow')
class PrepTracks extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get iconKey => text().nullable()();

  /// The ready-made track it was built from, if any.
  TextColumn get templateKey => text().nullable()();
  TextColumn get status => textEnum<TrackStatus>()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  /// "yyyy-mm-dd" you want to finish by.
  TextColumn get targetDay => text().nullable()();

  /// How your AI tutor should teach a lesson; null uses the default.
  TextColumn get teachingStyle => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PrepModuleRow')
class PrepModules extends Table with SyncColumns {
  TextColumn get trackId => text().references(PrepTracks, #id)();
  IntColumn get position => integer()();
  TextColumn get title => text().withLength(min: 1, max: 120)();

  @override
  Set<Column> get primaryKey => {id};
}

/// A lesson, project, assessment or milestone in a module.
@DataClassName('PrepLessonRow')
class PrepLessons extends Table with SyncColumns {
  TextColumn get moduleId => text().references(PrepModules, #id)();
  TextColumn get trackId => text()();
  IntColumn get position => integer()();
  TextColumn get title => text().withLength(min: 1, max: 160)();
  TextColumn get kind => textEnum<LessonKind>()();

  /// Learned, practised, notes saved and interview Q&A (see Ticks).
  IntColumn get ticks => integer().withDefault(const Constant(0))();
  DateTimeColumn get doneAt => dateTime().nullable()();

  /// Where it is in the revision schedule, and the day it comes back.
  IntColumn get revStep => integer().withDefault(const Constant(0))();
  TextColumn get nextReview => text().nullable()();

  /// Your notes for it, in Markdown (imported from your notes file).
  TextColumn get notes => text().nullable()();

  /// A link, such as a project's GitHub repository.
  TextColumn get link => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// An interview question and its answer, revised with its lesson.
@DataClassName('PrepCardRow')
class PrepCards extends Table with SyncColumns {
  TextColumn get lessonId => text().references(PrepLessons, #id)();
  IntColumn get position => integer()();
  TextColumn get question => text()();
  TextColumn get answer => text()();
  TextColumn get lastResult => textEnum<Recall>().nullable()();
  IntColumn get missedCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get reviewedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A focus block (live while [endedAt] is null) or time logged by hand.
@DataClassName('FocusRow')
class FocusSessions extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  TextColumn get trackId => text().nullable()();
  TextColumn get lessonId => text().nullable()();
  TextColumn get mode => textEnum<FocusMode>()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  IntColumn get plannedMin => integer()();

  /// Paused time so far, and when the current pause began.
  IntColumn get pausedSec => integer().withDefault(const Constant(0))();
  DateTimeColumn get pausedAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A coding exercise or problem you solved.
@DataClassName('PracticeRow')
class PracticeLogs extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  DateTimeColumn get loggedAt => dateTime()();
  TextColumn get trackId => text().nullable()();
  TextColumn get lessonId => text().nullable()();
  TextColumn get title => text().withLength(min: 1, max: 160)();
  TextColumn get link => text().nullable()();
  TextColumn get difficulty => textEnum<Difficulty>().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A score: a module assessment, quiz, mock interview or online test.
@DataClassName('PrepScoreRow')
class PrepScores extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  TextColumn get trackId => text().nullable()();
  TextColumn get moduleId => text().nullable()();
  TextColumn get kind => textEnum<ScoreKind>()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  RealColumn get score => real()();
  RealColumn get maxScore => real()();
  TextColumn get notes => text().nullable()();

  /// Lessons that went badly, comma-separated ids; they come back for revision.
  TextColumn get weakLessonIds => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A weigh-in, typed or read from Samsung Health, with optional measurements.
@DataClassName('BodyLogRow')
class BodyLogs extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  DateTimeColumn get loggedAt => dateTime()();
  RealColumn get weightKg => real()();
  RealColumn get waistCm => real().nullable()();
  RealColumn get bodyFatPct => real().nullable()();

  /// "manual" or "health" (see BodySource).
  TextColumn get source => text().withDefault(const Constant(BodySource.manual))();

  /// The Health Connect record a reading came from, so it is imported once.
  TextColumn get externalId => text().nullable()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A photo you took in the app. The picture itself is in [PhotoBlobs], so
/// lists of photos stay light. Photos stay on the phone and in backups; they
/// are never sent to a server.
@DataClassName('PhotoRow')
class Photos extends Table with SyncColumns {
  TextColumn get kind => textEnum<PhotoKind>()();

  /// What it belongs to: a meal log id, an exercise name (lower case) or a
  /// weigh-in id; null for profile pictures.
  TextColumn get refId => text().nullable()();

  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  DateTimeColumn get takenAt => dateTime()();

  /// Progress photos: front, side or back.
  TextColumn get pose => textEnum<BodyPose>().nullable()();
  IntColumn get width => integer().nullable()();
  IntColumn get height => integer().nullable()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The picture for a [Photos] row: a JPEG up to 1600 px and a small one for lists.
@DataClassName('PhotoBlobRow')
class PhotoBlobs extends Table {
  TextColumn get photoId => text()();
  BlobColumn get image => blob()();
  BlobColumn get thumb => blob()();

  @override
  Set<Column> get primaryKey => {photoId};
}

/// A day's steps, and the sleep that ended that morning, read from Samsung
/// Health through Health Connect.
@DataClassName('HealthDayRow')
class HealthDays extends Table with SyncColumns {
  /// "yyyy-mm-dd"
  TextColumn get day => text()();
  IntColumn get steps => integer().nullable()();

  /// Minutes asleep, and when that sleep started and ended.
  IntColumn get sleepMin => integer().nullable()();
  DateTimeColumn get sleepStart => dateTime().nullable()();
  DateTimeColumn get sleepEnd => dateTime().nullable()();
  DateTimeColumn get readAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {day},
      ];
}

/// A job you are going for, and where it stands.
@DataClassName('ApplicationRow')
class JobApplications extends Table with SyncColumns {
  TextColumn get company => text().withLength(min: 1, max: 80)();
  TextColumn get role => text().withLength(min: 1, max: 80)();
  TextColumn get stage => textEnum<AppStage>()();

  /// "yyyy-mm-dd" you applied.
  TextColumn get appliedDay => text().nullable()();
  TextColumn get link => text().nullable()();

  /// How you found it: a referral, a job site, the careers page.
  TextColumn get source => text().nullable()();
  TextColumn get location => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// The study track to revise for it (the Prep tab), if any.
  TextColumn get trackId => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// One round of an application: a test, a call or an interview.
@DataClassName('RoundRow')
class InterviewRounds extends Table with SyncColumns {
  TextColumn get applicationId => text().references(JobApplications, #id)();
  TextColumn get kind => textEnum<RoundKind>()();

  /// When it is (or was); null until a time is set.
  DateTimeColumn get at => dateTime().nullable()();
  IntColumn get durationMin => integer().withDefault(const Constant(60))();
  TextColumn get result => textEnum<RoundResult>()();

  /// What it covers, and who you meet.
  TextColumn get topics => text().nullable()();
  TextColumn get withWhom => text().nullable()();
  TextColumn get link => text().nullable()();
  TextColumn get notes => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Your review of a week: what went well, what to change and what to focus
/// on next.
@DataClassName('WeeklyReviewRow')
class WeeklyReviews extends Table with SyncColumns {
  /// Monday of the week reviewed, "yyyy-mm-dd".
  TextColumn get weekStart => text()();

  /// How the week felt, 1 (rough) to 5 (great).
  IntColumn get score => integer().nullable()();
  TextColumn get wentWell => text().nullable()();
  TextColumn get toChange => text().nullable()();

  /// The area to focus on next week (such as "water"), and your intention.
  TextColumn get focusArea => text().nullable()();
  TextColumn get intention => text().nullable()();
  DateTimeColumn get doneAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {weekStart},
      ];
}

// ---- Masters ----
//
// The built-in foods, exercises, activity types, starter routine and water
// sizes stay in the app's code. These tables hold only what you add, and your
// changes to a built-in one: a row whose id is "builtin:" and that one's name
// in lower case (builtinId in lib/domain/masters.dart), the same on every
// phone, so the newest change wins in sync. Names have no unique key, since
// sync would quietly drop one of two rows that shared a name.

/// A food you added, or your change to a built-in one. Its values are per
/// 100 g, or per 100 ml when it is [liquid].
@DataClassName('FoodItemRow')
class FoodItems extends Table with SyncColumns {
  @override
  String get tableName => 'foods';

  /// For a change to a built-in food, that food's name.
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Other names for it, as plain words with commas between: "chapati, phulka".
  TextColumn get aliases => text().withLength(max: 200).nullable()();

  /// A key from the food category list.
  TextColumn get category => text().nullable()();
  BoolColumn get liquid => boolean().withDefault(const Constant(false))();

  /// Grams of protein, carbs and fat, and calories, in 100 g (or 100 ml).
  /// Protein is always known (0 or more); the others can be left unknown.
  RealColumn get protein => real()();
  RealColumn get carbs => real().nullable()();
  RealColumn get fat => real().nullable()();
  RealColumn get kcal => real().nullable()();

  /// Grams (or ml) in one usual serving, and what it is called ("bowl").
  RealColumn get servingG => real().withDefault(const Constant(100.0))();
  TextColumn get servingLabel => text().nullable()();

  /// Grams in one piece, and what a piece is called: 40 and "roti".
  RealColumn get pieceG => real().nullable()();
  TextColumn get pieceWord => text().nullable()();

  /// A key from the bundled food pictures.
  TextColumn get picture => text().nullable()();

  /// Left out of pickers and suggestions; what you type still finds it.
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A food in one of your meals, with how much of it and what that amount
/// gives, as last worked out.
@DataClassName('SavedMealPartRow')
class SavedMealParts extends Table with SyncColumns {
  TextColumn get savedMealId => text().references(SavedMeals, #id)();
  IntColumn get position => integer()();

  /// One of your foods, or a built-in one by its builtinId ("builtin:paneer").
  TextColumn get foodId => text().nullable()();

  /// A copy of the food's name, so the meal keeps it if the food goes.
  TextColumn get foodName => text().withLength(min: 1, max: 60)();

  /// How much, in [unit]: "piece", "serving", "g" or "ml" (see PartUnit).
  RealColumn get amount => real()();
  TextColumn get unit => text()();

  /// That amount in grams (or ml), worked out when it was saved.
  RealColumn get grams => real()();
  RealColumn get protein => real()();
  RealColumn get carbs => real().nullable()();
  RealColumn get fat => real().nullable()();
  RealColumn get kcal => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// An exercise you added, or your change to a built-in one.
@DataClassName('CustomExerciseRow')
class CustomExercises extends Table with SyncColumns {
  /// For a change to a built-in exercise, that exercise's name.
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get aliases => text().withLength(max: 200).nullable()();

  /// How it is measured and its muscle group; your own exercises have both.
  TextColumn get kind => textEnum<ExerciseKind>().nullable()();
  TextColumn get muscle => textEnum<Muscle>().nullable()();

  /// The muscles it works, as MuscleRegion names with commas between: the
  /// main ones ([regions]) and the ones that help ([regions2]).
  TextColumn get regions => text().nullable()();
  TextColumn get regions2 => text().nullable()();

  /// A key from the equipment list.
  TextColumn get equipment => text().nullable()();

  /// A built-in exercise whose moving figure and form guide it borrows; null
  /// shows the plain figure and the general guide.
  TextColumn get movesLike => text().nullable()();

  /// What it starts with when you add it to a plan.
  IntColumn get sets => integer().nullable()();
  IntColumn get reps => integer().nullable()();
  IntColumn get seconds => integer().nullable()();
  IntColumn get restSec => integer().nullable()();
  RealColumn get weightStep => real().nullable()();
  TextColumn get notes => text().withLength(max: 500).nullable()();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A kind of activity you use again and again, or your change to a built-in
/// one. Picking it fills in a new activity, which keeps no link to it.
@DataClassName('ActivityTypeRow')
class ActivityTypes extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get category => textEnum<KCategory>()();

  /// A key into the activity icon set, and a bundled picture if chosen.
  TextColumn get icon => text()();
  TextColumn get picture => text().nullable()();

  /// How long it usually takes (5 to 600 minutes).
  IntColumn get minutes => integer()();

  /// As an activity's: null uses your usual lead time, 0 alerts at the
  /// start and -1 turns the alert off.
  IntColumn get alertBefore => integer().nullable()();
  TextColumn get note => text().withLength(max: 200).nullable()();

  /// Words in a title that pick it in smart entry, with commas between.
  TextColumn get words => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A day template, such as "Weekday" or "Travel day": timed items that can
/// be added to your plan on the days you choose.
@DataClassName('RoutineRow')
class Routines extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get icon => text().nullable()();

  /// The days it is usually for, as weekday bits (see DayMask).
  IntColumn get days => integer().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// One timed item in a routine.
@DataClassName('RoutineItemRow')
class RoutineItems extends Table with SyncColumns {
  TextColumn get routineId => text().references(Routines, #id)();
  IntColumn get position => integer()();
  TextColumn get title => text().withLength(min: 1, max: 60)();
  TextColumn get category => textEnum<KCategory>()();
  TextColumn get icon => text()();

  /// Minutes since midnight, and how long it takes.
  IntColumn get startMin => integer()();
  IntColumn get minutes => integer()();
  TextColumn get note => text().nullable()();

  /// As an activity's: null uses your usual lead time, 0 alerts at the
  /// start and -1 turns the alert off.
  IntColumn get alertBefore => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A water size you added, or your change to a built-in one.
@DataClassName('WaterPresetRow')
class WaterPresets extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// 50 to 2000 ml.
  IntColumn get ml => integer()();
  TextColumn get icon => text().nullable()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  /// The amount one-tap water adds: the home-screen widget, the alert's
  /// "+ water" button and a spoken "drank water". Only one is meant to be on;
  /// if sync leaves two, the newest wins, and with none it is a glass.
  BoolColumn get oneTap => boolean().withDefault(const Constant(false))();

  /// Words you might say for it, with commas between: "steel bottle".
  TextColumn get words => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [
  Profiles,
  AppSettings,
  Activities,
  Occurrences,
  WaterLogs,
  MealLogs,
  SavedMeals,
  WorkoutPlans,
  PlanExercises,
  WorkoutSessions,
  SetLogs,
  PrepTracks,
  PrepModules,
  PrepLessons,
  PrepCards,
  FocusSessions,
  PracticeLogs,
  PrepScores,
  BodyLogs,
  Photos,
  PhotoBlobs,
  HealthDays,
  JobApplications,
  InterviewRounds,
  WeeklyReviews,
  FoodItems,
  SavedMealParts,
  CustomExercises,
  ActivityTypes,
  Routines,
  RoutineItems,
  WaterPresets,
])
class OjasDatabase extends _$OjasDatabase {
  OjasDatabase([QueryExecutor? executor]) : super(executor ?? openOjasConnection());

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // Phase 2: scheduling and water logging.
            await m.createTable(activities);
            await m.createTable(occurrences);
            await m.createTable(waterLogs);
          }
          if (from < 3) {
            // Phase 4: meals, saved meals and manual carb/fat targets.
            await m.createTable(mealLogs);
            await m.createTable(savedMeals);
            await m.addColumn(profiles, profiles.carbsOverrideG);
            await m.addColumn(profiles, profiles.fatOverrideG);
          }
          if (from < 4) {
            // Phase 5: workout plans, sessions and sets.
            await m.createTable(workoutPlans);
            await m.createTable(planExercises);
            await m.createTable(workoutSessions);
            await m.createTable(setLogs);
          }
          if (from < 5) {
            // Phase 6: study tracks, focus time, revision cards and scores.
            await m.createTable(prepTracks);
            await m.createTable(prepModules);
            await m.createTable(prepLessons);
            await m.createTable(prepCards);
            await m.createTable(focusSessions);
            await m.createTable(practiceLogs);
            await m.createTable(prepScores);
            await m.addColumn(profiles, profiles.studyTargetMin);
          }
          if (from < 6) {
            // Phase 7: alert timing per activity, unless the table was
            // just made above with it.
            final columns = await customSelect('PRAGMA table_info(activities)').get();
            if (columns.isNotEmpty && !columns.any((c) => c.read<String>('name') == 'alert_before')) {
              await m.addColumn(activities, activities.alertBefore);
            }
          }
          if (from < 7) {
            // Weigh-ins, photos, Samsung Health days, job applications and
            // their rounds, and weekly reviews.
            await m.createTable(bodyLogs);
            await m.createTable(photos);
            await m.createTable(photoBlobs);
            await m.createTable(healthDays);
            await m.createTable(jobApplications);
            await m.createTable(interviewRounds);
            await m.createTable(weeklyReviews);
          }
          if (from < 8) {
            // Masters: your own foods, meals made of foods, exercises,
            // activity types, routines and water sizes, and your changes
            // to the built-in ones. Nothing is added to them here.
            await m.createTable(foodItems);
            await m.createTable(savedMealParts);
            await m.createTable(customExercises);
            await m.createTable(activityTypes);
            await m.createTable(routines);
            await m.createTable(routineItems);
            await m.createTable(waterPresets);
            // A picture for a saved meal, unless the table was just made
            // above with it.
            final columns = await customSelect('PRAGMA table_info(saved_meals)').get();
            if (columns.isNotEmpty && !columns.any((c) => c.read<String>('name') == 'picture')) {
              await m.addColumn(savedMeals, savedMeals.picture);
            }
          }
        },
        // A notification button can write from a background isolate while
        // the app is open: wait for the other connection instead of failing.
        beforeOpen: (_) async {
          await customStatement('PRAGMA busy_timeout = 5000');
          await _keepPhotosApart();
        },
      );

  /// Where the connection opened a photo file beside the database
  /// (attachPhotoFile), the bytes of your photos live there, so Android's
  /// cloud backup, which takes the database, leaves them on the phone. This
  /// makes the table there and moves any bytes kept in the database itself
  /// over to it. In the browser and in tests they stay in the database.
  ///
  /// It never keeps the app from opening. If a step fails (a full phone, or
  /// the files busy for too long), the pictures stay where they are, where
  /// every query still finds them (main is searched before attached files),
  /// and the next open tries again.
  Future<void> _keepPhotosApart() async {
    final schemas = await customSelect('PRAGMA database_list').get();
    if (!schemas.any((r) => r.data['name'] == 'photos')) return;
    Future<bool> blobsIn(String schema) async => (await customSelect(
          "SELECT 1 FROM $schema.sqlite_master WHERE type = 'table' AND name = 'photo_blobs'",
        ).get())
            .isNotEmpty;
    try {
      if (!await blobsIn('photos')) {
        // Set before the table is made, so the space of deleted photos goes
        // back at once. Only then: on a file with tables it writes each time.
        await customStatement('PRAGMA photos.auto_vacuum = FULL');
        await customStatement(
          'CREATE TABLE IF NOT EXISTS photos.photo_blobs '
          '("photo_id" TEXT NOT NULL, "image" BLOB NOT NULL, "thumb" BLOB NOT NULL, PRIMARY KEY ("photo_id"))',
        );
      }
      if (await blobsIn('main')) {
        // One transaction across both files: all of it or none of it, so a
        // photo saved meanwhile can't go with the old table.
        await transaction(() async {
          if (!await blobsIn('main')) return; // another connection moved them
          await customStatement(
            'INSERT OR REPLACE INTO photos.photo_blobs SELECT photo_id, image, thumb FROM main.photo_blobs',
          );
          await customStatement('DROP TABLE main.photo_blobs');
        });
      }
      // Only with every picture in the photo file.
      if (!await blobsIn('main')) await _matchPhotosToPictures();
    } on Object catch (e) {
      debugPrint('Photos stay where they are for now: $e');
    }
  }

  /// A photo whose picture is gone (Android's cloud backup brings back the
  /// database without the photo file) would show as a blank tile, and a
  /// picture whose photo is gone only takes space: neither stays. Most opens
  /// only read here, so the app and a button opening at once don't wait on
  /// each other.
  Future<void> _matchPhotosToPictures() async {
    const lost = 'FROM main.photos WHERE id NOT IN (SELECT photo_id FROM photos.photo_blobs)';
    const stray = 'FROM photos.photo_blobs WHERE photo_id NOT IN (SELECT id FROM main.photos)';
    final found =
        (await customSelect('SELECT EXISTS (SELECT 1 $lost) AS lost, EXISTS (SELECT 1 $stray) AS stray').getSingle()).data;
    if (found['lost'] == 1) await customStatement('DELETE $lost');
    if (found['stray'] == 1) await customStatement('DELETE $stray');
  }

  /// Gives the database file back the space its free pages take (the
  /// photos it once held, or a lot of removed data) when they are a good
  /// share of it. The app runs this at start; widget and alert buttons
  /// don't. After a VACUUM that failed (a full phone, say), the next try
  /// waits a day.
  Future<void> giveSpaceBack({DateTime? now}) async {
    final at = now ?? DateTime.now();
    Future<int> pragma(String name) async => (await customSelect('PRAGMA $name').getSingle()).data.values.first as int;
    try {
      final free = await pragma('main.freelist_count');
      // At least 64 pages (256 KB) and a quarter of the file.
      if (free < 64 || free * 4 < await pragma('main.page_count')) return;
      final last = await (select(appSettings)..where((s) => s.key.equals(vacuumFailedKey))).getSingleOrNull();
      final failed = DateTime.tryParse(last?.value ?? '');
      if (failed != null && at.difference(failed) < const Duration(days: 1)) return;
      try {
        await customStatement('VACUUM main');
      } on Object {
        await into(appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: vacuumFailedKey, value: at.toIso8601String(), updatedAt: Value(at)),
        );
        rethrow;
      }
    } on Object catch (e) {
      debugPrint('The database keeps its free space for now: $e');
    }
  }
}
