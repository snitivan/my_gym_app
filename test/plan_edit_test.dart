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

Program _program() => Program(
      id: 'edit-plan-test',
      name: 'Тест изменения плана',
      weeks: 13,
      days: [
        ProgramDay(name: 'Пн', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
        ProgramDay(name: 'Пт', slots: [
          ExerciseSlot(
              exercise: Exercises.bench,
              scheme: SetScheme.matrix5x5,
              anchor: 85),
        ]),
      ],
    );

void main() {
  testWidgets('изменение плана: обмен целевого дня, комментарий, перенос',
      (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.saveProgram(_program());
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 18, 0);
    final after = DateTime(now.year, now.month, now.day + 2, 18, 0);
    final idA = await repo.addPlan(
        programId: 'edit-plan-test', week: 5, dayIndex: 1, date: tomorrow);
    final idB = await repo.addPlan(
        programId: 'edit-plan-test', week: 5, dayIndex: 0, date: after);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // день завтрашнего плана: меняем Пт на Пн → планы обмениваются днями
    await tester.tap(find.text('${tomorrow.day}'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Изменить план'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Пн').last);
    await tester.pump();
    await tester.enterText(
        find.widgetWithText(TextField, 'Комментарий к плану'), 'замена дня');
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    var plans = await repo.allPlans();
    final a = plans.firstWhere((p) => p.id == idA);
    final b = plans.firstWhere((p) => p.id == idB);
    expect(a.dayIndex, 0);
    expect(b.dayIndex, 1);
    expect(a.note, 'замена дня');

    // перенос на завтра: план с послезавтра становится завтрашним
    await tester.tap(find.text('${after.day}'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Перенести на завтра'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    plans = await repo.allPlans();
    final moved = plans.firstWhere((p) => p.id == idB);
    expect(moved.date.day, tomorrow.day);

    // комментарий виден в дне плана
    await tester.tap(find.text('${tomorrow.day}'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Комментарий: замена дня')),
        findsOneWidget);
  });
}
