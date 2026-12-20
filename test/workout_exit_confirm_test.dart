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
      id: 'workout-exit-test',
      name: 'Этап 1 тест',
      weeks: 13,
      days: [
        for (final day in StagePresets.stage1.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: slot.exercise.id == 'bench' ? 85 : null,
              ),
          ]),
      ],
    );

void main() {
  testWidgets('выход назад: Отмена остаётся, Закончить сбрасывает черновик',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        initialRoute: '/workout',
        routes: {
          '/': (_) => const Scaffold(body: SizedBox()),
          '/workout': (_) =>
              WorkoutScreen(program: _program(), initialWeek: 5),
        },
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // записываем подход, чтобы появился черновик
    await tester.tap(find.textContaining('Рабочий 1 • 85 кг'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));
    expect(await repo.draftByKey('workout-exit-test'), isNotNull);

    // назад → диалог подтверждения
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Закончить тренировку?'), findsOneWidget);
    expect(find.text('Данные будут утеряны.'), findsOneWidget);

    // Отмена — остаёмся в тренировке
    await tester.tap(find.text('Отмена'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Завершить тренировку'), findsOneWidget);
    expect(await repo.draftByKey('workout-exit-test'), isNotNull);

    // назад снова → Закончить: экран закрыт, черновик удалён
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Закончить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Завершить тренировку'), findsNothing);
    expect(await repo.draftByKey('workout-exit-test'), isNull);

    // dispose не должен воскресить черновик отложенной записью
    await tester.pump(const Duration(milliseconds: 500));
    expect(await repo.draftByKey('workout-exit-test'), isNull);
  });
}
