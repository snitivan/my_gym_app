import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/anchor_setup_screen.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('этап 2 на 2 дня: перенос среды в понедельник, удаление среды',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(home: AnchorSetupScreen(preset: StagePresets.stage2)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // якорь приседа, чтобы проверить процентную ссылку пятницы
    final anchorField =
        find.widgetWithText(TextField, 'Приседания (до параллели)');
    await tester.scrollUntilVisible(anchorField, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(anchorField, '100');

    await tester.tap(find.text('Настроить дни и упражнения'));
    await tester.pumpAndSettle();

    // переносим все упражнения среды в понедельник через меню слота
    for (var i = 0; i < 6; i++) {
      final wedCard = find.widgetWithText(Card, 'Среда');
      final menu = find
          .descendant(
              of: wedCard, matching: find.byType(PopupMenuButton<String>))
          .first;
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Перенести в день…'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SimpleDialogOption, 'Понедельник'));
      await tester.pumpAndSettle();
    }

    // удаляем опустевшую среду
    final deleteDay = find.byTooltip('Удалить день').at(1);
    await tester.ensureVisible(deleteDay);
    await tester.tap(deleteDay);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Готово'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Создать программу'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final programs = await repo.programs();
    final program = programs.single;
    expect(program.days.length, 2);

    // ссылка пятничного приседа уцелела и указывает на понедельничный
    final fridaySquat = program.days[1].slots[0];
    expect(fridaySquat.percentOf, isNotNull);
    expect(fridaySquat.percentOf!.dayIndex, 0);
    expect(fridaySquat.percentOf!.slotIndex, 0);

    // день недели пятницы не съехал на среду
    expect(program.days[0].weekday, 1);
    expect(program.days[1].weekday, 5);

    // расчёт весов не падает; пятница = 75% от понедельника
    for (var w = 1; w <= program.weeks; w++) {
      resolveWeek(program, w);
    }
    final week5 = resolveWeek(program, 5);
    expect(week5[0][0].weights[2], 100);
    expect(week5[1][0].weights[2], 75);

    // планы созданы на правильные дни недели
    final plans = await repo.allPlans();
    expect(plans, isNotEmpty);
    for (final p in plans) {
      expect(p.date.weekday, p.dayIndex == 0 ? 1 : 5);
    }
  });

  test('resolveWeek переживает циклическую и битую percentOf-ссылку', () {
    final program = Program(
      id: 'cycle',
      name: 'cycle',
      weeks: 5,
      days: [
        ProgramDay(name: 'A', slots: [
          ExerciseSlot(
            exercise: Exercises.squat,
            scheme: SetScheme.matrix5x5,
            anchor: 100,
            percentOf: const PercentRef(dayIndex: 0, slotIndex: 0, fraction: 0.75),
          ),
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: SetScheme.matrix5x5,
            anchor: 80,
            percentOf: const PercentRef(dayIndex: 0, slotIndex: 2, fraction: 0.5),
          ),
          ExerciseSlot(
            exercise: Exercises.pulldown,
            scheme: SetScheme.matrix5x5,
            anchor: 70,
            percentOf: const PercentRef(dayIndex: 0, slotIndex: 1, fraction: 0.5),
          ),
          ExerciseSlot(
            exercise: Exercises.deadlift,
            scheme: SetScheme.matrix5x5,
            anchor: 120,
            percentOf: const PercentRef(dayIndex: 5, slotIndex: 9, fraction: 0.5),
          ),
        ]),
      ],
    );
    final week5 = resolveWeek(program, 5);
    // ссылка на себя → расчёт от якоря
    expect(week5[0][0].weights[2], 100);
    // взаимная ссылка 1↔2: узел с циклической ссылкой считается от якоря,
    // зависимый — от него (70 → 35), без бесконечной рекурсии
    expect(week5[0][2].weights[2], 70);
    expect(week5[0][1].weights[2], 35);
    // ссылка за границы структуры → расчёт от якоря
    expect(week5[0][3].weights[2], 120);
  });
}
