import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('восстановление из JSON-текста заменяет данные', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(const Program(
      id: 'old',
      name: 'Старая',
      weeks: 13,
      days: [ProgramDay(name: 'Д1', slots: [])],
    ));

    final db2 = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db2).saveProgram(const Program(
      id: 'new',
      name: 'Новая из бэкапа',
      weeks: 13,
      days: [ProgramDay(name: 'Д1', slots: [])],
    ));
    final json = await exportBackupJson(db2);
    await db2.close();

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Настройки'));
    await tester.pump();
    await tester.tap(find.text('Восстановить из JSON-текста'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), json);
    await tester.tap(find.text('Далее'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Заменить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(await repo.program('old'), isNull);
    expect(await repo.program('new'), isNotNull);

    await tester.tap(find.byIcon(Icons.list_alt));
    await tester.pump();
    expect(find.text('Новая из бэкапа'), findsOneWidget);
    expect(find.text('Старая'), findsNothing);
  });
}
