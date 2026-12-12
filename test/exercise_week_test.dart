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
      id: 'week-test',
      name: 'Неделя тест',
      weeks: 17,
      days: [
        ProgramDay(name: 'Пн', weekday: 1, hour: 18, minute: 30, slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: SetScheme.matrix5x5,
            anchor: 85,
          ),
        ]),
      ],
    );

void main() {
  testWidgets('неделя упражнения меняется и сохраняется как сдвиг в программе',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(), initialWeek: 17),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // неделя 17: рабочий вес 85 + 12 + (17-13) = 101
    expect(find.textContaining('Рабочий 1 • 101 кг'), findsOneWidget);

    await tester.tap(find.text('Неделя 17').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Неделя • Жим лёжа'), findsOneWidget);

    // раскрываем выпадающий список недель в диалоге
    await tester.tap(find.byType(DropdownButton<int>).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Неделя 15').last);
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // неделя 15: рабочий вес 85 + 12 + 2 = 99
    expect(find.textContaining('Рабочий 1 • 99 кг'), findsOneWidget);
    expect(find.textContaining('Сдвиг недели -2'), findsOneWidget);

    final saved = await repo.program('week-test');
    expect(saved!.days.single.slots.single.weekOffset, -2);
    // дни недели и время тренировки не потерялись при сохранении
    expect(saved.days.single.weekday, 1);
    expect(saved.days.single.hour, 18);
    expect(saved.days.single.minute, 30);

    // следующая тренировка по расписанию: программа 18 → упражнение 16
    final resolved = resolveWeek(saved, 18);
    expect(resolved[0][0].weights[2], 100);
  });
}
