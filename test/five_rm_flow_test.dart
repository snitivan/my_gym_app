import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/five_rm_screen.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets(
      'сессия 5RM с нуля: комбинирование, поиск веса, журнал и создание этапа',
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
      child: MaterialApp(home: FiveRmScreen(date: DateTime(2026, 12, 21))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // оставляем только жим (остальные упражнения этапа снимаем)
    for (final i in [0, 2, 3, 4, 5, 6]) {
      final box = find.byType(Checkbox).at(i);
      await tester.ensureVisible(box);
      await tester.tap(box);
      await tester.pump(const Duration(milliseconds: 200));
    }
    // истории нет → поиск с нуля: гриф и ступени +4 кг (кратность 1)
    expect(find.textContaining('20×5 → 24×5 → 28×5 → 32×5 → 36×5'),
        findsOneWidget);

    await tester.tap(find.text('Начать сессию замеров'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['Рабочий 4 • 32 кг', 'Рабочий 5 • 36 кг']) {
      final finder = find.textContaining(label);
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.ensureVisible(find.text('Завершить тренировку'));
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Понятно'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // диалог лучших сетов ×5: жим 36×5, вес тела 90
    expect(find.text('Замеры 5RM: лучшие чистые сеты ×5'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Собственный вес, кг'), '90');
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // выбор: создать этап с якорями и календарём
    await tester.tap(find.textContaining('Создать Этап 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final programs = await repo.programs();
    expect(programs.length, 1);
    final bench = programs.single.days[0].slots
        .firstWhere((s) => s.exercise.id == 'bench');
    expect(bench.anchor, 36);
    expect(await repo.allPlans(), isNotEmpty);

    final journal = await repo.testWorkouts();
    expect(journal.single.mode, '5rm');
    expect(journal.single.resultWeight, 36);
    expect(journal.single.resultReps, 5);
    expect(journal.single.bodyWeight, 90);
    final tests = await repo.maxTests(exerciseId: 'bench');
    expect(tests.single.weight, 36);
    expect(tests.single.reps, 5);

    await tester.pump(const Duration(seconds: 5));
  });
}
