import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program() => Program(
      id: 'sets-test',
      name: 'Сеты тест',
      weeks: 13,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: SetScheme.matrix5x5,
            anchor: 85,
          ),
        ]),
      ],
    );

void main() {
  late AppDatabase db;

  Future<void> pumpWorkout(WidgetTester tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(), initialWeek: 5),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> logSet(WidgetTester tester, String rowLabel,
      {String? weight}) async {
    final finder = find.textContaining(rowLabel);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    if (weight != null) {
      await tester.enterText(
          find.widgetWithText(TextField, 'Вес, кг'), weight);
    }
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
  }

  testWidgets('добавленный подход удаляется', (tester) async {
    await pumpWorkout(tester);
    await tester.tap(find.text('Добавить подход'));
    await tester.pump();
    expect(find.textContaining('Доп. подход 1'), findsOneWidget);

    await tester.tap(find.byTooltip('Удалить подход').last);
    await tester.pump();
    expect(find.textContaining('Доп. подход'), findsNothing);
    expect(find.textContaining('Разогрев 1'), findsOneWidget);
  });

  testWidgets('перенос подхода двигает план и факт вместе с ним',
      (tester) async {
    await pumpWorkout(tester);
    await logSet(tester, 'Разогрев 1 • 68 кг', weight: '60');
    await tester.tap(find.text('Пропустить'));
    await tester.pump();

    // первый подход (факт 60) меняем местами со вторым
    await tester.tap(find.byTooltip('Подход ниже').first);
    await tester.pump();
    expect(find.textContaining('Разогрев 1 • 77 кг'), findsOneWidget);
    expect(find.textContaining('Факт: 60 кг'), findsOneWidget);

    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Понятно'));
    await tester.pump();

    final workouts = await db.select(db.workouts).get();
    final sets = await (db.select(db.setLogs)
          ..where((t) => t.workoutId.equals(workouts.single.id))
          ..orderBy([(t) => OrderingTerm.asc(t.setIndex)]))
        .get();
    expect(sets.length, 5);
    expect(sets[0].plannedWeight, 77);
    expect(sets[1].plannedWeight, 68);
    expect(sets[1].weight, 60);
    expect(sets[2].isWork, isTrue);
    expect(sets[0].isWork, isFalse);
  });

  testWidgets('удаление записанного рабочего сета: подтверждение и зачёт недели',
      (tester) async {
    await pumpWorkout(tester);
    await logSet(tester, 'Рабочий 1 • 85 кг');
    await tester.tap(find.text('Пропустить'));
    await tester.pump();

    // удаляем записанный рабочий сет (строка 3, индекс 2)
    await tester.tap(find.byTooltip('Удалить подход').at(2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Удалить подход?'), findsOneWidget);
    await tester.tap(find.text('Удалить'));
    await tester.pump();
    expect(find.textContaining('Факт: 85 кг'), findsNothing);

    // оставшиеся два рабочих сета выполнены → неделя завершена
    await logSet(tester, 'Рабочий 1 • 85 кг');
    await tester.tap(find.text('Пропустить'));
    await tester.pump();
    await logSet(tester, 'Рабочий 2 • 85 кг');
    await tester.tap(find.text('Пропустить'));
    await tester.pump();

    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Неделя выполнена!'), findsOneWidget);
    await tester.tap(find.text('Понятно'));
    await tester.pump();

    final workouts = await db.select(db.workouts).get();
    final sets = await (db.select(db.setLogs)
          ..where((t) => t.workoutId.equals(workouts.single.id)))
        .get();
    expect(sets.length, 4);
    expect(sets.where((s) => s.isWork == true).length, 2);
    await tester.pump(const Duration(seconds: 301));
  });
}
