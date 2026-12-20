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

Program _program() => Program(
      id: 'missed-test',
      name: 'Тест пропусков',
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
  testWidgets('при открытии приложения предлагается перенос пропущенных',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    final now = DateTime.now();
    await repo.addPlan(
      programId: 'missed-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(now.year, now.month, now.day - 1, 18, 0),
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Пропущенные тренировки'), findsOneWidget);
    await tester.tap(find.text('Все на завтра'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final plans = await repo.allPlans();
    expect(plans.single.date.day, now.day + 1);
    expect(find.text('Пропущенные тренировки'), findsNothing);
  });

  testWidgets('пропущенный план переносится на выбранную дату одним тапом',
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
    final now = DateTime.now();
    await repo.addPlan(
      programId: 'missed-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(now.year, now.month, now.day - 1, 18, 0),
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Позже'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('На дату…'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // пикер даты открывается с сегодняшнего дня; подтверждаем
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final plans = await repo.allPlans();
    expect(plans.single.date.year, now.year);
    expect(plans.single.date.month, now.month);
    expect(plans.single.date.day, now.day);
    expect(plans.single.date.hour, 18);
  });
}
