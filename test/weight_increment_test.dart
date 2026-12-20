import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/matrix.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('первый запуск: опрос о кратности весов, выбор сохраняется',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => defaultWeightIncrement = 1);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Минимальный шаг веса в вашем зале'), findsOneWidget);
    await tester.tap(find.text('1 кг (по 0.5 с каждой стороны)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0.5 кг (по 0.25 с каждой стороны)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(await repo.setting('weightIncrement'), '0.5');
    expect(defaultWeightIncrement, 0.5);

    // повторный запуск: опрос больше не показывается
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Минимальный шаг веса в вашем зале'), findsNothing);
  });

  testWidgets('настройки: кратность меняется и сохраняется', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => defaultWeightIncrement = 1);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.setSetting('weightIncrement', '1');

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(find.text('Кратность весов'), findsOneWidget);
    await tester.tap(find.text('1 кг (по 0.5 с каждой стороны)'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.text('2.5 кг — стандарт (по 1.25 с каждой стороны)').last);
    await tester.pumpAndSettle();

    expect(await repo.setting('weightIncrement'), '2.5');
    expect(defaultWeightIncrement, 2.5);
    expect(find.text('Кратность весов сохранена'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('недопустимая сохранённая кратность откатывается к 1 кг',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => defaultWeightIncrement = 1);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.setSetting('weightIncrement', '1.25');

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Минимальный шаг веса в вашем зале'), findsNothing);
    expect(defaultWeightIncrement, 1);

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(
        find.text('1 кг (по 0.5 с каждой стороны)'), findsOneWidget);
  });

  test('матрица округляется под кратность зала', () {
    addTearDown(() => defaultWeightIncrement = 1);
    final program = Program(
      id: 'inc',
      name: 'inc',
      weeks: 6,
      days: [
        ProgramDay(name: 'd', slots: [
          ExerciseSlot(
            exercise: Exercises.bench,
            scheme: SetScheme.matrix5x5,
            anchor: 100,
          ),
        ]),
      ],
    );
    // неделя 6: рабочий вес 100 + 1 = 101
    defaultWeightIncrement = 1;
    expect(resolveWeek(program, 6)[0][0].weights[2], 101);
    defaultWeightIncrement = 2.5;
    expect(resolveWeek(program, 6)[0][0].weights[2], 100);
    defaultWeightIncrement = 0.5;
    expect(resolveWeek(program, 6)[0][0].weights[2], 101);
  });
}
