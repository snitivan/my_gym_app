import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/test_guide.dart';
import 'package:my_gym_app/core/test_workout.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  test('блины на сторону и пересчёт под новый 1RM', () {
    expect(platesText(platesPerSide(125, increment: 2.5)), '25+25+2.5');
    expect(platesText(platesPerSide(105, increment: 2.5)), '25+15+2.5');
    expect(platesText(platesPerSide(20, increment: 2.5)), 'гриф');
    // кратность 0.5: мельчайший блин 0.25
    expect(platesText(platesPerSide(68.5, increment: 0.5)), '20+2.5+1.25+0.5');

    final row = recalcRow(125, 2.5);
    expect(row.work, 105);
    expect(row.warm1, 72.5);
    expect(row.warm2, 87.5);
    expect(row.backLow, 87.5);
    expect(row.backHigh, 95);

    final table = recalcTable(125, 2.5);
    expect([for (final r in table) r.oneRm], [120, 122.5, 125, 127.5, 130]);
  });

  test('блоки после замера: объём и интенсивность', () {
    final volume = volumeBlock(125, 2.5);
    expect(volume.length, 6);
    expect([for (final w in volume.take(4)) w.work], [100, 102.5, 105, 107.5]);
    expect([for (final w in volume.take(4)) w.backWeight], [85, 87.5, 90, 92.5]);
    expect(volume[4].note, 'разгрузка');
    expect(volume[5].scheme, 'замер');

    final intensity = intensityBlock(125, 2.5);
    expect(intensity.length, 5);
    expect([for (final w in intensity.take(3)) w.work], [107.5, 110, 112.5]);
    expect([for (final w in intensity.take(3)) w.backWeight], [90, 92.5, 95]);
    expect(intensity[3].note, 'разгрузка');
    expect(intensity[4].scheme, 'замер');
  });

  test('дерево решений и минутные отметки лестницы', () {
    final dw = decisionWeights(125, 2.5);
    expect(dw.calibration, 105);
    expect(dw.single90, 112.5);
    expect(dw.attempt1, 120);
    expect(dw.fastNext, 122.5);
    expect(dw.slowNext, 117.5);
    expect(dw.cleanPlus, 125);
    expect(dw.grindPlus, 122.5);

    final minutes = ladderMinutes(testWorkoutPlan(125, increment: 2.5));
    expect(minutes.first, 0);
    for (var i = 1; i < minutes.length; i++) {
      expect(minutes[i], greaterThan(minutes[i - 1]));
    }
  });

  testWidgets('вкладка Инструкция: цель вручную, лестница, блоки без истории',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await GymRepository(db).setSetting('weightIncrement', '1');

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();
    expect(find.text('Инструкция замера 1RM'), findsOneWidget);
    expect(find.textContaining('Укажите цель 1RM'), findsOneWidget);

    // цель указывается вручную
    await tester.enterText(
        find.widgetWithText(TextField, 'Желаемый 1RM, кг'), '125');
    await tester.pump();
    expect(find.textContaining('105 кг × 1 • 84%'), findsOneWidget);
    expect(find.textContaining('Дерево решений'), findsOneWidget);
    expect(find.textContaining('Стоп-правила'), findsOneWidget);
    expect(find.textContaining('Как выполнять сам максимум'), findsOneWidget);
    expect(find.textContaining('Нет страхующего?'), findsOneWidget);
    expect(find.textContaining('Пересчёт программы'), findsOneWidget);
    // без истории — только интенсивность и подпись про объём
    expect(find.textContaining('Для варианта «объём» нужна история'),
        findsOneWidget);
    expect(find.textContaining('Вариант «интенсивность»'), findsOneWidget);
    expect(find.textContaining('Вариант «объём» (рекомендуется'), findsNothing);

    // инструкция становой: своя техника
    await tester.tap(find.text('Жим лёжа'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Становая тяга').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Гриф над серединой стопы'), findsOneWidget);
  });

  testWidgets('вкладка Инструкция: с историей показываются оба блока',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.setSetting('weightIncrement', '1');
    await repo.logWorkout(
      programId: 'p',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 10),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 100, reps: 5),
      ],
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.menu_book));
    await tester.pumpAndSettle();
    // цель подставилась из истории: 100×5 → 116.67 → 117 при кратности 1
    final targetField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Желаемый 1RM, кг'));
    expect(targetField.controller!.text, '117');
    expect(find.textContaining('Вариант «объём» (рекомендуется'), findsOneWidget);
    expect(find.textContaining('Для варианта «объём» нужна история'),
        findsNothing);
  });
}
