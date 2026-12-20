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

Program _program() => Program(
      id: 'plan-test',
      name: 'Тест планов',
      weeks: 13,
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
  testWidgets('план из календаря: создание, отображение, удаление',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    if (find.text('Пропущенные тренировки').evaluate().isNotEmpty) {
      await tester.tap(find.text('Позже'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Запланировать'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Сохранить план'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final plans = await repo.allPlans();
    expect(plans.length, 1);
    expect(plans.single.date, DateTime(2026, 12, 6, 18, 0));
    expect(plans.single.week, 1);

    // план виден в дне календаря вместе с составом тренировки
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('План 18:00'), findsOneWidget);
    expect(find.textContaining('3×5 (75 кг)'), findsOneWidget);

    // удаление плана через меню (диалог дня поверх списков — последний popup)
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Удалить план'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repo.allPlans(), isEmpty);

    // будущий план виден в списке «Ближайшие планы»
    await repo.addPlan(
      programId: 'plan-test',
      week: 2,
      dayIndex: 0,
      date: DateTime.now().add(const Duration(days: 1)),
    );
    await tester.tap(find.byTooltip('Обновить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ближайшие планы'), findsOneWidget);
    expect(find.textContaining('неделя 2'), findsOneWidget);
  });

  testWidgets('выполнение тренировки снимает совпавший план', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    await repo.addPlan(
      programId: 'plan-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6, 18, 0),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(
          program: _program(),
          initialWeek: 5,
          date: DateTime(2026, 12, 6, 18, 0),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    for (var n = 1; n <= 3; n++) {
      final finder = find.textContaining('Рабочий $n • 85 кг');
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

    expect(await repo.allPlans(), isEmpty);
    await tester.pump(const Duration(seconds: 301));
  });
}
