import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/providers.dart';
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program() => Program(
      id: 'draft-test',
      name: 'Черновик тест',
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
  test('черновик: сохранение, чтение, удаление с фото; фото переезжают в журнал',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);

    await repo.saveDraft(
      key: 'draft-test',
      programId: 'draft-test',
      week: 5,
      dayIndex: 0,
      stateJson: '{"week":5}',
    );
    expect((await repo.draftByKey('draft-test'))?.week, 5);
    expect(await repo.allDrafts(), hasLength(1));

    final photoId = await repo.addPhoto(
      draftKey: 'draft-test',
      exerciseId: 'bench',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    expect(await repo.photosForDraft('draft-test'), hasLength(1));

    final workoutId = await repo.logWorkout(
      programId: 'draft-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 12),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 0, weight: 85, reps: 5,
            isWork: true),
      ],
    );
    await repo.attachPhotosToWorkout('draft-test', workoutId);
    await repo.deleteDraft('draft-test');

    expect(await repo.draftByKey('draft-test'), isNull);
    final attached = await repo.photosForWorkout(workoutId);
    expect(attached.single.id, photoId);
    expect(attached.single.draftKey, isNull);
    expect(attached.single.bytes, [1, 2, 3]);

    // удаление записи журнала убирает и её фото
    await repo.deleteWorkout(workoutId);
    expect(await repo.photosForWorkout(workoutId), isEmpty);
  });

  testWidgets('прерванная тренировка продолжается из черновика',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> pumpScreen({bool resume = false}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: WorkoutScreen(
            program: _program(),
            initialWeek: 5,
            resume: resume,
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    await pumpScreen();
    final row = find.textContaining('Рабочий 1 • 85 кг');
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final draft = await repo.draftByKey('draft-test');
    expect(draft, isNotNull);
    expect(draft!.week, 5);
    final state = jsonDecode(draft.stateJson) as Map<String, dynamic>;
    final sets = (state['slots'] as Map)['0']['sets'] as List<dynamic>;
    expect(sets[2]['logged'], isTrue);
    expect(sets[2]['weight'], 85);

    // «случайное закрытие»: экран уничтожен, черновик остался
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(await repo.draftByKey('draft-test'), isNotNull);

    await pumpScreen(resume: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Факт: 85 кг × 5'), findsOneWidget);
    expect(find.text('Тренировка • неделя 5'), findsOneWidget);

    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Понятно'));
    await tester.pump();

    expect(await repo.draftByKey('draft-test'), isNull);
    expect(await repo.workouts(), hasLength(1));
    await tester.pump(const Duration(seconds: 301));
  });
}
