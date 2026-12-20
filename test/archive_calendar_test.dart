import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program({int weeks = 13}) => Program(
      id: 'arch-test',
      name: 'Тест архива',
      weeks: weeks,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    );

void main() {
  testWidgets('завершение цикла отправляет программу в архив', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program(weeks: 1));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(weeks: 1), initialWeek: 1),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    for (var n = 1; n <= 3; n++) {
      final finder = find.textContaining('Рабочий $n • 75 кг');
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Цикл завершён!'), findsOneWidget);

    final meta = await repo.programMeta('arch-test');
    expect(meta!.startedAt, isNotNull);
    expect(meta.completedAt, isNotNull);
    expect(meta.archivedAt, isNotNull);
    expect(await repo.programs(), isEmpty);
    expect(await repo.archivedPrograms(), hasLength(1));
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('из архива создаётся новый цикл', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    await repo.completeCycle('arch-test', DateTime(2026, 12, 6));
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Тест архива'), findsNothing);
    await tester.tap(find.byTooltip('Архив программ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Тест архива'), findsOneWidget);
    expect(find.textContaining('завершён 06.12.2026'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Новый цикл на основе'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final active = await repo.programs();
    expect(active.length, 1);
    expect(active.single.name, contains('(новый цикл)'));
    expect(await repo.setting('currentWeek:${active.single.id}'), '1');
  });

  testWidgets('календарь: добавление тренировки задним числом', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    await repo.logWorkout(
      programId: 'arch-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 85, reps: 5),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('неделя 5'), findsOneWidget);
    // тап по тренировке дня открывает её данные
    await tester.tap(find.textContaining('неделя 5'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('факт 85 кг × 5'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Добавить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Открыть тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final finder = find.textContaining('Рабочий 1 • 75 кг');
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final workouts = await repo.workouts();
    expect(workouts.length, 2);
    expect(workouts.first.date, DateTime(2026, 12, 6));
    await tester.pump(const Duration(seconds: 301));
  });
}
