/// Exports what you logged for use elsewhere: spreadsheets (one CSV file per
/// kind of entry) or JSON, each as one zip. Unlike a backup, an export leaves
/// out settings, photos and deleted entries, and can't be restored.
///
/// Plain Dart without Flutter, so it is easy to test.
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';

import '../../data/db/database.dart';
import '../../data/rows.dart';
import '../../domain/body_types.dart';
import '../../domain/exercise_book.dart' show Equipment, regionsLabel;
import '../../domain/food_estimate.dart' show FoodCategory;
import '../../domain/interview_types.dart';
import '../../domain/prep_types.dart';
import '../../domain/profile_enums.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training_types.dart';

/// The ways you can export your data.
enum ExportFormat {
  csv('Spreadsheet (CSV)', 'csv'),
  json('JSON', 'json');

  const ExportFormat(this.label, this.suffix);

  final String label;

  /// Ends the file name: "OjasTrack-export-2026-12-23-0215-csv.zip".
  final String suffix;
}

/// Tables that are not entries you logged: settings, and photos (which only
/// make sense with their pictures, kept in backups).
const _notExported = {'app_settings', 'photos', 'photo_blobs'};

/// Entries that belong to another, by the column naming it and that one's
/// table. Removing a workout keeps its sets (so it can come back), and an
/// activity keeps its outcomes; the app no longer shows them, so an export
/// leaves them out too. Each owner comes before its entries in the database.
const _owners = {
  'occurrences': ('activity_id', 'activities'),
  'plan_exercises': ('plan_id', 'workout_plans'),
  'set_logs': ('session_id', 'workout_sessions'),
  'prep_modules': ('track_id', 'prep_tracks'),
  'prep_lessons': ('module_id', 'prep_modules'),
  'prep_cards': ('lesson_id', 'prep_lessons'),
  'interview_rounds': ('application_id', 'job_applications'),
  'saved_meal_parts': ('saved_meal_id', 'saved_meals'),
  'routine_items': ('routine_id', 'routines'),
};

/// Columns that come last in a spreadsheet: they identify a row rather than
/// say something about it.
const _bookkeeping = ['id', 'created_at', 'updated_at'];

/// Whole numbers that are a time of day (minutes since midnight).
const _timeOfDay = {
  'profiles.wake_min',
  'profiles.sleep_min',
  'activities.start_min',
  'occurrences.start_min',
  'routine_items.start_min',
};

/// Whole numbers that are weekdays as bits (see DayMask).
const _dayMasks = {'activities.days_mask', 'routines.days'};

/// Headers that read better than the column name.
const _titles = {
  'id': 'ID',
  'ml': 'Amount (ml)',
  'kcal': 'Calories (kcal)',
  'at': 'When',
  'slot': 'Meal',
  'position': 'Order',
  'icon_key': 'Icon',
  'template_key': 'Template',
  'set_index': 'Set',
  'seconds': 'Time (s)',
  'feel': 'Feel (1 to 5)',
  'alert_before': 'Alert before (min)',
  'missed_count': 'Times missed',
  'rev_step': 'Revision step',
  'weak_lesson_ids': 'Weak lesson IDs',
  'applied_day': 'Applied on',
  'target_day': 'Finish by',
  'week_start': 'Week of',
  'profiles.wake_min': 'Wake time',
  'profiles.sleep_min': 'Bedtime',
  'activities.start_min': 'Start time',
  'activities.days_mask': 'Days',
  'activities.once_day': 'One-off date',
  'occurrences.start_min': 'New start time',
  'prep_lessons.ticks': 'Ticked',
  'body_logs.external_id': 'Health Connect ID',
  'aliases': 'Other names',
  'foods.liquid': 'Liquid (per 100 ml)',
  'foods.protein': 'Protein per 100 (g)',
  'foods.carbs': 'Carbs per 100 (g)',
  'foods.fat': 'Fat per 100 (g)',
  'foods.kcal': 'Calories per 100 (kcal)',
  'foods.serving_g': 'Serving (g or ml)',
  'foods.serving_label': 'Serving word',
  'saved_meal_parts.saved_meal_id': 'My meal ID',
  'saved_meal_parts.grams': 'Weight (g or ml)',
  'saved_meal_parts.protein': 'Protein (g)',
  'saved_meal_parts.carbs': 'Carbs (g)',
  'saved_meal_parts.fat': 'Fat (g)',
  'custom_exercises.regions': 'Main muscles',
  'custom_exercises.regions2': 'Helping muscles',
  'custom_exercises.weight_step': 'Weight step (kg)',
  'activity_types.minutes': 'Duration (min)',
  'activity_types.words': 'Title words',
  'routine_items.start_min': 'Start time',
  'routine_items.minutes': 'Duration (min)',
  'water_presets.words': 'Spoken words',
};

/// Column name endings that are units, shown as "Protein (g)".
const _units = [('_kg', 'kg'), ('_g', 'g'), ('_ml', 'ml'), ('_cm', 'cm'), ('_min', 'min'), ('_sec', 's'), ('_pct', '%')];

/// A readable header for [column] of [table]: "protein_g" becomes
/// "Protein (g)", "session_id" becomes "Session ID".
String columnTitle(String table, String column) {
  final special = _titles['$table.$column'] ?? _titles[column];
  if (special != null) return special;
  var name = column;
  String? unit;
  for (final (ending, u) in _units) {
    if (name.endsWith(ending) && name.length > ending.length) {
      name = name.substring(0, name.length - ending.length);
      unit = u;
      break;
    }
  }
  var text = name.replaceAll('_', ' ');
  if (text.endsWith(' id')) text = '${text.substring(0, text.length - 3)} ID';
  text = text[0].toUpperCase() + text.substring(1);
  return unit == null ? text : '$text ($unit)';
}

/// File names for the lists the app calls by another name.
const _tableTitles = {
  'custom_exercises': 'Exercises',
  'water_presets': 'Water sizes',
  'saved_meals': 'My meals',
  'saved_meal_parts': 'My meal parts',
};

/// A readable file name for [table]: "water_logs" becomes "Water logs",
/// and a list goes by the name the app shows ("Water sizes").
String tableTitle(String table) {
  final special = _tableTitles[table];
  if (special != null) return special;
  final text = table.replaceAll('_', ' ');
  return text[0].toUpperCase() + text.substring(1);
}

/// One CSV field, in quotes when it holds a comma, a quote or a line break,
/// with quotes doubled (RFC 4180).
String csvField(String value) =>
    value.contains(RegExp('[",\r\n]')) ? '"${value.replaceAll('"', '""')}"' : value;

/// Rows of fields as CSV text, with the Windows line ends that both Excel and
/// Google Sheets read.
String csvText(Iterable<List<String>> rows) {
  final out = StringBuffer();
  for (final r in rows) {
    out
      ..write(r.map(csvField).join(','))
      ..write('\r\n');
  }
  return out.toString();
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "2026-12-23 14:05" in this phone's time.
String _stamp(DateTime t) => '${dateKey(t)} ${_two(t.hour)}:${_two(t.minute)}';

/// A whole number without ".0", other numbers as they are.
String _number(num v) => v is double && v == v.roundToDouble() && v.abs() < 1e15 ? '${v.toInt()}' : '$v';

/// The name people know a stored choice by ("Lose fat" for loseFat).
String _choiceLabel(Enum e) => switch (e) {
      KCategory v => v.label,
      ExerciseKind v => v.label,
      Muscle v => v.label,
      TrackStatus v => v.label,
      LessonKind v => v.label,
      FocusMode v => v.label,
      Difficulty v => v.label,
      ScoreKind v => v.label,
      Recall v => v.label,
      PhotoKind v => v.label,
      BodyPose v => v.label,
      AppStage v => v.label,
      RoundKind v => v.label,
      RoundResult v => v.label,
      Sex v => v.label,
      Goal v => v.label,
      ActivityLevel v => v.label,
      _ => _words(e.name),
    };

/// "beforeRestore" → "Before restore".
String _words(String name) {
  final text = name.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// One value as a spreadsheet shows it: times as "2026-12-23 14:05", flags
/// as yes or no, choices by their names, empty for nothing.
String cellText(TableInfo<Table, dynamic> table, GeneratedColumn<Object> column, Object? value) {
  if (value == null) return '';
  final key = '${table.actualTableName}.${column.name}';
  if (value is int) {
    if (_timeOfDay.contains(key)) return '${_two(value ~/ 60 % 24)}:${_two(value % 60)}';
    if (_dayMasks.contains(key)) return DayMask.describe(value);
    if (key == 'prep_lessons.ticks') {
      return [for (final e in Ticks.labels.entries) if (Ticks.has(value, e.key)) e.value].join(', ');
    }
  }
  if (value is String) {
    // Your exercises' muscles and equipment by the names the app shows;
    // ones this version doesn't know stay as stored.
    if (key == 'custom_exercises.regions' || key == 'custom_exercises.regions2') return regionsLabel(value);
    if (key == 'custom_exercises.equipment' && Equipment.all.contains(value)) return Equipment.label(value);
    // A food's group the same way ("Dals & legumes").
    if (key == 'foods.category' && FoodCategory.all.contains(value.trim().toLowerCase())) {
      return FoodCategory.label(value);
    }
  }
  if (column is GeneratedColumnWithTypeConverter && value is String) {
    try {
      final choice = column.converter.fromSql(value);
      if (choice is Enum) return _choiceLabel(choice);
    } on Object {
      return value; // a choice this version doesn't know: as stored
    }
  }
  final type = column.type;
  if (type is DriftSqlType) {
    switch (type) {
      case DriftSqlType.dateTime when value is int:
        return _stamp(DateTime.fromMillisecondsSinceEpoch(value * 1000));
      case DriftSqlType.bool:
        return value == 1 || value == true ? 'yes' : 'no';
      case DriftSqlType.double when value is num:
        return _number(value);
      default:
        break;
    }
  }
  return value is num ? _number(value) : '$value';
}

/// Writes exports of the database.
class DataExporter {
  DataExporter(this.db) : rows = RowCodec(db);

  final OjasDatabase db;
  final RowCodec rows;

  /// The tables an export can hold: everything you logged.
  List<TableInfo<Table, dynamic>> get tables => [
        for (final t in rows.backupTables)
          if (!_notExported.contains(t.actualTableName)) t,
      ];

  /// Writes an export in [format] into [output] (a zip) and returns the rows
  /// in each table it holds, by table name. Deleted entries are left out, and
  /// so are entries that belong to a deleted one (a removed workout's sets)
  /// and tables with nothing in them; nothing to export gives an empty map
  /// and an empty zip. [output] stays open for the caller to close.
  Future<Map<String, int>> write(ExportFormat format, OutputStream output, {required DateTime now}) async {
    final data = <TableInfo<Table, dynamic>, List<Map<String, Object?>>>{};
    await db.transaction(() async {
      // The ids exported from each table so far, for the entries they own.
      final kept = <String, Set<Object?>>{};
      for (final t in tables) {
        final name = t.actualTableName;
        final owner = _owners[name];
        final ids = owner == null ? null : kept[owner.$2] ?? const <Object?>{};
        final list = [
          for (final r in await rows.read(t))
            if (r['deleted_at'] == null && (ids == null || ids.contains(r[owner!.$1]))) r,
        ];
        kept[name] = {for (final r in list) r['id']};
        if (list.isNotEmpty) data[t] = list;
      }
    });
    final zip = ZipEncoder()..startEncode(output, level: DeflateLevel.defaultCompression, modified: now);
    for (final e in data.entries) {
      final name = e.key.actualTableName;
      zip.add(switch (format) {
        // The byte order mark tells Excel the text is UTF-8.
        ExportFormat.csv => ArchiveFile.string('${tableTitle(name)}.csv', '\uFEFF${tableCsv(e.key, e.value)}'),
        ExportFormat.json => ArchiveFile.string('data/$name.json', const JsonEncoder.withIndent('  ').convert(e.value)),
      });
    }
    zip.endEncode();
    return {for (final e in data.entries) e.key.actualTableName: e.value.length};
  }

  /// [list] (rows of [table] as [RowCodec] reads them) as CSV text: a header
  /// row, then one row each, with pictures and the deleted marker left out
  /// and the row's ID and times at the end.
  String tableCsv(TableInfo<Table, dynamic> table, List<Map<String, Object?>> list) {
    final shown = [
      for (final c in table.$columns)
        if (c.type != DriftSqlType.blob && c.name != 'deleted_at' && !_bookkeeping.contains(c.name)) c,
      for (final name in _bookkeeping) ...table.$columns.where((c) => c.name == name),
    ];
    final name = table.actualTableName;
    return csvText([
      [for (final c in shown) columnTitle(name, c.name)],
      for (final r in list) [for (final c in shown) cellText(table, c, r[c.name])],
    ]);
  }
}
