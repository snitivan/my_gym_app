import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
}
