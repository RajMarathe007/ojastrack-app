import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/profile_enums.dart';
import '../../domain/schedule_types.dart';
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

/// A meal you starred for one-tap logging.
@DataClassName('SavedMealRow')
class SavedMeals extends Table with SyncColumns {
  TextColumn get description => text().withLength(min: 1, max: 200)();

  /// The slot it is usually eaten in, if any.
  TextColumn get slot => text().nullable()();
  IntColumn get proteinG => integer()();
  IntColumn get carbsG => integer().nullable()();
  IntColumn get fatG => integer().nullable()();
  IntColumn get kcal => integer().nullable()();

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
])
class OjasDatabase extends _$OjasDatabase {
  OjasDatabase([QueryExecutor? executor]) : super(executor ?? openOjasConnection());

  @override
  int get schemaVersion => 4;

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
        },
      );
}
