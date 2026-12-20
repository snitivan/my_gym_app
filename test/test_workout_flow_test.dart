import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/test_workout_screen.dart';

void main() {
  testWidgets(
      'замер 1RM: пирамида → тренировка → журнал с собственным весом',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    // замер 110×4 → расчётный 1RM 124.67; цель должна округлиться до 125
    await repo.addMaxTest(
      exerciseId: 'bench',
      weight: 110,
      reps: 4,
      date: DateTime(2026, 12, 13),
    );
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: TestWorkoutScreen(date: DateTime(2026, 12, 20)),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // цель 1RM подставилась из замера и округлилась под кратность (1 кг)
    final targetField =
        tester.widget<TextField>(find.widgetWithText(TextField, 'Цель 1RM, кг'));
    expect(targetField.controller!.text, '125');
    expect(find.textContaining('Попытка 2'), findsOneWidget);
    // 48% от 125 = 60 — ступень лестницы при кратности 1 кг
    expect(find.widgetWithText(TextField, '60'), findsOneWidget);
    expect(find.textContaining('Разогрев'), findsNothing);

    await tester.tap(find.text('Начать тренировку'));
    await tester.pumpAndSettle();

    // тренировка: лестница с индивидуальными весами и повторами
    expect(find.textContaining('Разогрев 1 • 20 кг × 10'), findsOneWidget);
    expect(find.textContaining('Рабочий 1 • 120 кг × 1'), findsOneWidget);
    expect(find.textContaining('Рабочий 2 • 125 кг × 1'), findsOneWidget);
    expect(find.textContaining('Рабочий 3 • 128 кг × 1'), findsOneWidget);

    for (final label in ['Рабочий 1 • 120 кг', 'Рабочий 2 • 125 кг']) {
      final finder = find.textContaining(label);
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
    }

    await tester.ensureVisible(find.text('Завершить тренировку'));
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pumpAndSettle();
    expect(find.text('Тренировка записана'), findsOneWidget);
    await tester.tap(find.text('Понятно'));
    await tester.pumpAndSettle();

    // диалог сохранения замера: лучший подход 125×1, свой вес 90 кг
    expect(find.text('Замер: Жим лёжа'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Собственный вес, кг'), '90');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    // запись видна в журнале на экране
    expect(find.textContaining('Результат: 125 кг × 1'), findsOneWidget);
    expect(find.textContaining('вес тела 90 кг'), findsOneWidget);

    final rows = await repo.testWorkouts();
    expect(rows.single.resultWeight, 125);
    expect(rows.single.resultReps, 1);
    expect(rows.single.target1Rm, 125);
    expect(rows.single.bodyWeight, 90);
    expect(rows.single.workoutId, isNotNull);
    final tests = await repo.maxTests(exerciseId: 'bench');
    expect(tests.length, 2);
    expect(tests.first.weight, 125);
    expect(tests.first.reps, 1);
    expect(await repo.workouts(), hasLength(1));

    // тап по записи открывает детали тренировки из общей истории
    await tester.tap(find.textContaining('Результат: 125 кг × 1'));
    await tester.pumpAndSettle();
    expect(find.text('20.12.2026 • неделя 1'), findsOneWidget);
    expect(find.textContaining('факт 125 кг'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();

    // SnackBar завершения должен истечь до конца теста
    await tester.pump(const Duration(seconds: 5));
  });
}
