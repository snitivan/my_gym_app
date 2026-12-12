import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/ui/anchor_setup_screen.dart';
import 'package:my_gym_app/ui/program_editor_screen.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('редактор в режиме возврата не пишет в БД и возвращает программу',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    Program? result;
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<Program>(
                    MaterialPageRoute(
                      builder: (_) => ProgramEditorScreen(
                        program: StagePresets.stage1,
                        returnResult: true,
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byTooltip('Готово'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(result, isNotNull);
    expect(result!.days.length, StagePresets.stage1.days.length);
    expect(await repo.programs(), isEmpty);
  });

  testWidgets('создание из пресета: перераспределение на 1 день до создания',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(home: AnchorSetupScreen(preset: StagePresets.stage1)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Настроить дни и упражнения'));
    await tester.pumpAndSettle();
    expect(find.text('Редактор программы'), findsOneWidget);

    // удаляем второй день (Пятница) — остаётся один тренировочный день
    final deleteDay = find.byTooltip('Удалить день').last;
    await tester.ensureVisible(deleteDay);
    await tester.tap(deleteDay);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Готово'));
    await tester.pumpAndSettle();

    expect(find.text('Пятница'), findsNothing);
    expect(find.text('Понедельник'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Создать программу'));
    await tester.pumpAndSettle();

    final programs = await repo.programs();
    expect(programs.single.days.length, 1);
    expect(programs.single.days.single.name, 'Понедельник');
    // планы создались только для оставшегося дня
    final plans = await repo.allPlans();
    expect(plans, isNotEmpty);
    expect(plans.every((p) => p.dayIndex == 0), isTrue);
  });
}
