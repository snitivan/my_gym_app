import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

part 'database.g.dart';

/// Программы пользователя. Структура (дни/упражнения/якоря/правки) хранится
/// JSON-документом — редактор работает с ней целиком.
@DataClassName('ProgramRow')
class Programs extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get weeks => integer()();
  IntColumn get restDaysAfter => integer().withDefault(const Constant(0))();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get structureJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// Даты цикла: старт (первая тренировка) и завершение (последний день
  /// последней недели); archivedAt — программа ушла в архив.
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Версии программы: снимок структуры при каждом изменении.
@DataClassName('ProgramVersionRow')
class ProgramVersions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get programId => text().references(Programs, #id)();
  TextColumn get structureJson => text()();
  TextColumn get label => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
}

@DataClassName('WorkoutRow')
class Workouts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get programId => text()();
  IntColumn get week => integer()();
  IntColumn get dayIndex => integer()();
  DateTimeColumn get date => dateTime()();
  TextColumn get notes => text().withDefault(const Constant(''))();
}

@DataClassName('SetLogRow')
class SetLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get workoutId => integer().references(Workouts, #id)();
  TextColumn get exerciseId => text()();
  IntColumn get setIndex => integer()();
  RealColumn get plannedWeight => real().nullable()();
  RealColumn get weight => real().nullable()();
  IntColumn get reps => integer().nullable()();

  /// Зачёт сета выполненным даже при меньшем числе повторений (галочка).
  BoolColumn get forced => boolean().withDefault(const Constant(false))();
}

/// Комментарии к упражнениям внутри конкретной тренировки.
@DataClassName('ExerciseCommentRow')
class ExerciseComments extends Table {
  IntColumn get workoutId => integer().references(Workouts, #id)();
  TextColumn get exerciseId => text()();
  TextColumn get comment => text()();

  @override
  Set<Column> get primaryKey => {workoutId, exerciseId};
}

/// Замеры на максимум (попытки 1RM): отдельная страница истории максимумов.
@DataClassName('MaxTestRow')
class MaxTests extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get exerciseId => text()();
  RealColumn get weight => real()();
  IntColumn get reps => integer()();
  DateTimeColumn get date => dateTime()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Запланированные тренировки: напоминание в назначенные дату и время.
@DataClassName('PlannedWorkoutRow')
class PlannedWorkouts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get programId => text()();
  IntColumn get week => integer()();
  IntColumn get dayIndex => integer()();
  DateTimeColumn get date => dateTime()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

@DriftDatabase(tables: [
  Programs,
  ProgramVersions,
  Workouts,
  SetLogs,
  ExerciseComments,
  MaxTests,
  Settings,
  PlannedWorkouts,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase()
      : super(driftDatabase(
          name: 'my_gym_app',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
            onResult: (result) => debugPrint(
              'drift web: ${result.chosenImplementation}, '
              'missing features: ${result.missingFeatures}',
            ),
          ),
        ));

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(setLogs, setLogs.forced);
            await m.createTable(exerciseComments);
            await m.createTable(maxTests);
          }
          if (from < 3) {
            await m.addColumn(programs, programs.startedAt);
            await m.addColumn(programs, programs.completedAt);
            await m.addColumn(programs, programs.archivedAt);
          }
          if (from < 4) {
            await m.createTable(plannedWorkouts);
          }
          if (from == 4) {
            await m.addColumn(plannedWorkouts, plannedWorkouts.note);
          }
        },
      );
}
