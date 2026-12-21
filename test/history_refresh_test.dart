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

void main() {
  testWidgets('история обновляется при переключении вкладки; замер помечен; '
      'тренировка сохраняется как шаблон', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // история пуста
    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Пока нет записанных тренировок'), findsOneWidget);

    // уходим на программы и «завершаем» тренировку-замер пока приложение открыто
    await tester.tap(find.byIcon(Icons.list_alt));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final program = Program(
      id: 'unique-test-hist',
      name: 'Замер 1RM: Жим лёжа',
      weeks: 1,
      days: [
        ProgramDay(name: 'Замер 1RM', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: const SetScheme(sets: 1, reps: '1'),
          ),
        ]),
      ],
    );
    await repo.saveProgram(program);
    await repo.archiveProgram(program.id);
    final workoutId = await repo.logWorkout(
      programId: program.id,
      week: 1,
      dayIndex: 0,
      date: DateTime(2026, 12, 21),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 0, weight: 125, reps: 1),
      ],
    );
    await repo.addTestWorkout(
      date: DateTime(2026, 12, 21),
      exerciseId: 'bench',
      resultWeight: 125,
      resultReps: 1,
      workoutId: workoutId,
    );

    // возвращаемся в историю — список перезагрузился сам, замер помечен
    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('21.12.2026'), findsOneWidget);
    expect(find.textContaining('Замер 1RM'), findsWidgets);

    // сохраняем тренировку как шаблон из деталей
    await tester.tap(find.text('21.12.2026'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Как шаблон'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repo.templates(), hasLength(1));
    await tester.tap(find.text('Закрыть'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // шаблон виден на главном экране
    await tester.tap(find.byIcon(Icons.list_alt));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final templateFinder = find.descendant(
      of: find.byType(Card),
      matching: find.textContaining('Замер 1RM: Жим лёжа •'),
    );
    await tester.scrollUntilVisible(templateFinder, 100,
        scrollable: find.byType(Scrollable).first);
    expect(templateFinder, findsOneWidget);
  });
}
