import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/core/serialization.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/ui/program_editor_screen.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('редактор: добавить упражнение, удалить день, сохранить',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const program = Program(
      id: 'editor-test',
      name: 'Тест редактора',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: []),
        ProgramDay(name: 'День 2', slots: []),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ProgramEditorScreen(program: program)),
    ));
    await tester.pump();

    // добавляем упражнение в день 1 (диалог с умолчаниями: присед 5×5)
    await tester.tap(find.text('Добавить упражнение').first);
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    expect(find.text('Приседания (до параллели)'), findsOneWidget);

    // удаляем день 2
    await tester.tap(find.byTooltip('Удалить день').last);
    await tester.pump();
    expect(find.text('День 2'), findsNothing);

    // сохраняем программу
    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final rows = await db.select(db.programs).get();
    expect(rows.length, 1);
    final saved = decodeProgram(rows.single.structureJson);
    expect(saved.days.length, 1);
    expect(saved.days[0].slots.length, 1);
    expect(saved.days[0].slots[0].exercise.id, 'squat');
    expect(saved.days[0].slots[0].scheme.matrix, isTrue);
  });

  testWidgets('редактор: перенос упражнения между днями через меню',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const program = Program(
      id: 'move-test',
      name: 'Тест переноса',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: [
          ExerciseSlot(exercise: Exercises.squat, scheme: SetScheme.matrix5x5),
          ExerciseSlot(exercise: Exercises.bench, scheme: SetScheme.matrix5x5),
        ]),
        ProgramDay(name: 'День 2', slots: [
          ExerciseSlot(
              exercise: Exercises.deadlift, scheme: SetScheme.matrix5x5),
        ]),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ProgramEditorScreen(program: program)),
    ));
    await tester.pump();

    // меню первого упражнения дня 1 → «Перенести в день…» → День 2
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Перенести в день…'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('День 2').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final rows = await db.select(db.programs).get();
    final saved = decodeProgram(rows.single.structureJson);
    expect(saved.days[0].slots.map((s) => s.exercise.id), ['bench']);
    expect(saved.days[1].slots.map((s) => s.exercise.id),
        ['deadlift', 'squat']);
  });

  testWidgets('редактор: drag-and-drop упражнения между днями', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const program = Program(
      id: 'dnd-test',
      name: 'Тест перетаскивания',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: [
          ExerciseSlot(exercise: Exercises.squat, scheme: SetScheme.matrix5x5),
        ]),
        ProgramDay(name: 'День 2', slots: [
          ExerciseSlot(exercise: Exercises.bench, scheme: SetScheme.matrix5x5),
        ]),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ProgramEditorScreen(program: program)),
    ));
    await tester.pump();

    final source = tester.getCenter(find.text('Приседания (до параллели)'));
    final target = tester.getCenter(find.text('Жим лёжа'));
    final gesture = await tester.startGesture(source);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final rows = await db.select(db.programs).get();
    final saved = decodeProgram(rows.single.structureJson);
    expect(saved.days[0].slots, isEmpty);
    expect(saved.days[1].slots.map((s) => s.exercise.id), ['squat', 'bench']);
  });

  testWidgets('редактор: изменение якоря упражнения через меню', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const program = Program(
      id: 'edit-test',
      name: 'Тест изменения',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 80),
        ]),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ProgramEditorScreen(program: program)),
    ));
    await tester.pump();

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Изменить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // поле якоря содержит 80 → меняем на 85
    final anchorField =
        find.widgetWithText(TextField, 'Якорь: рабочий вес 5-й недели, кг');
    expect(anchorField, findsOneWidget);
    await tester.enterText(anchorField, '85');
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('якорь 85'), findsOneWidget);

    await tester.tap(find.byTooltip('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final rows = await db.select(db.programs).get();
    final saved = decodeProgram(rows.single.structureJson);
    expect(saved.days[0].slots[0].anchor, 85);
  });

  testWidgets('редактор: тап по упражнению открывает изменение', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const program = Program(
      id: 'tap-test',
      name: 'Тест тапа',
      weeks: 13,
      days: [
        ProgramDay(name: 'День 1', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 80),
        ]),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(home: ProgramEditorScreen(program: program)),
    ));
    await tester.pump();

    await tester.tap(find.text('Жим лёжа'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        find.widgetWithText(TextField, 'Якорь: рабочий вес 5-й недели, кг'),
        findsOneWidget);
  });
}
