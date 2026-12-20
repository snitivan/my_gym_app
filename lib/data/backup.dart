import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

const backupVersion = 1;

/// Полный снимок базы: программы, версии, тренировки, сеты, настройки.
Future<String> exportBackupJson(AppDatabase db) async {
  final programs = await db.select(db.programs).get();
  final versions = await db.select(db.programVersions).get();
  final workouts = await db.select(db.workouts).get();
  final sets = await db.select(db.setLogs).get();
  final photos = await db.select(db.exercisePhotos).get();
  final testWorkouts = await db.select(db.testWorkouts).get();
  final settings = await db.select(db.settings).get();
  final data = {
    'version': backupVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'programs': [
      for (final r in programs)
        {
          'id': r.id,
          'name': r.name,
          'weeks': r.weeks,
          'restDaysAfter': r.restDaysAfter,
          'description': r.description,
          'structureJson': r.structureJson,
          'createdAt': r.createdAt.toIso8601String(),
          'updatedAt': r.updatedAt.toIso8601String(),
        },
    ],
    'programVersions': [
      for (final r in versions)
        {
          'id': r.id,
          'programId': r.programId,
          'structureJson': r.structureJson,
          'label': r.label,
          'createdAt': r.createdAt.toIso8601String(),
        },
    ],
    'workouts': [
      for (final r in workouts)
        {
          'id': r.id,
          'programId': r.programId,
          'week': r.week,
          'dayIndex': r.dayIndex,
          'date': r.date.toIso8601String(),
          'notes': r.notes,
        },
    ],
    'setLogs': [
      for (final r in sets)
        {
          'id': r.id,
          'workoutId': r.workoutId,
          'exerciseId': r.exerciseId,
          'setIndex': r.setIndex,
          'plannedWeight': r.plannedWeight,
          'weight': r.weight,
          'reps': r.reps,
          'forced': r.forced,
          if (r.isWork != null) 'isWork': r.isWork,
        },
    ],
    'exercisePhotos': [
      for (final r in photos)
        {
          'id': r.id,
          'workoutId': r.workoutId,
          'exerciseId': r.exerciseId,
          'bytes': base64Encode(r.bytes),
          'createdAt': r.createdAt.toIso8601String(),
        },
    ],
    'testWorkouts': [
      for (final r in testWorkouts)
        {
          'id': r.id,
          'date': r.date.toIso8601String(),
          'exerciseId': r.exerciseId,
          'target1Rm': r.target1Rm,
          'resultWeight': r.resultWeight,
          'resultReps': r.resultReps,
          'bodyWeight': r.bodyWeight,
          'note': r.note,
          'workoutId': r.workoutId,
          'mode': r.mode,
        },
    ],
    'settings': [
      for (final r in settings) {'key': r.key, 'value': r.value},
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(data);
}

/// Полная замена текущих данных содержимым бэкапа (в транзакции).
Future<void> importBackupJson(AppDatabase db, String json) async {
  final data = jsonDecode(json) as Map<String, dynamic>;
  if (data['version'] != backupVersion) {
    throw FormatException(
        'Неподдерживаемая версия бэкапа: ${data['version']}');
  }
  List<Map<String, dynamic>> rows(String key) =>
      (data[key] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
  DateTime dt(Object? v) => DateTime.parse(v as String);
  double? real(Object? v) => (v as num?)?.toDouble();
  int? integer(Object? v) => (v as num?)?.toInt();

  await db.transaction(() async {
    await db.delete(db.setLogs).go();
    await db.delete(db.exercisePhotos).go();
    await db.delete(db.testWorkouts).go();
    await db.delete(db.workoutDrafts).go();
    await db.delete(db.workouts).go();
    await db.delete(db.programVersions).go();
    await db.delete(db.programs).go();
    await db.delete(db.settings).go();
    for (final r in rows('programs')) {
      await db.into(db.programs).insert(ProgramsCompanion.insert(
            id: r['id'] as String,
            name: r['name'] as String,
            weeks: r['weeks'] as int,
            restDaysAfter: Value(integer(r['restDaysAfter']) ?? 0),
            description: Value(r['description'] as String? ?? ''),
            structureJson: r['structureJson'] as String,
            createdAt: dt(r['createdAt']),
            updatedAt: dt(r['updatedAt']),
          ));
    }
    for (final r in rows('programVersions')) {
      await db.into(db.programVersions).insert(ProgramVersionsCompanion.insert(
            id: Value(integer(r['id'])!),
            programId: r['programId'] as String,
            structureJson: r['structureJson'] as String,
            label: Value(r['label'] as String? ?? ''),
            createdAt: dt(r['createdAt']),
          ));
    }
    for (final r in rows('workouts')) {
      await db.into(db.workouts).insert(WorkoutsCompanion.insert(
            id: Value(integer(r['id'])!),
            programId: r['programId'] as String,
            week: r['week'] as int,
            dayIndex: r['dayIndex'] as int,
            date: dt(r['date']),
            notes: Value(r['notes'] as String? ?? ''),
          ));
    }
    for (final r in rows('setLogs')) {
      await db.into(db.setLogs).insert(SetLogsCompanion.insert(
            id: Value(integer(r['id'])!),
            workoutId: r['workoutId'] as int,
            exerciseId: r['exerciseId'] as String,
            setIndex: r['setIndex'] as int,
            plannedWeight: Value(real(r['plannedWeight'])),
            weight: Value(real(r['weight'])),
            reps: Value(integer(r['reps'])),
            forced: Value(r['forced'] as bool? ?? false),
            isWork: Value(r['isWork'] as bool?),
          ));
    }
    for (final r in rows('exercisePhotos')) {
      await db.into(db.exercisePhotos).insert(ExercisePhotosCompanion.insert(
            id: Value(integer(r['id'])!),
            workoutId: Value(integer(r['workoutId'])),
            exerciseId: r['exerciseId'] as String,
            bytes: base64Decode(r['bytes'] as String),
            createdAt: dt(r['createdAt']),
          ));
    }
    for (final r in rows('testWorkouts')) {
      await db.into(db.testWorkouts).insert(TestWorkoutsCompanion.insert(
            id: Value(integer(r['id'])!),
            date: dt(r['date']),
            exerciseId: r['exerciseId'] as String,
            target1Rm: Value(real(r['target1Rm'])),
            resultWeight: real(r['resultWeight'])!,
            resultReps: integer(r['resultReps'])!,
            bodyWeight: Value(real(r['bodyWeight'])),
            note: Value(r['note'] as String? ?? ''),
            workoutId: Value(integer(r['workoutId'])),
            mode: Value(r['mode'] as String? ?? '1rm'),
          ));
    }
    for (final r in rows('settings')) {
      await db.into(db.settings).insert(SettingsCompanion.insert(
            key: r['key'] as String,
            value: r['value'] as String,
          ));
    }
  });
}
