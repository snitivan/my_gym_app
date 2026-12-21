import 'dart:convert';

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
      id: 'rest-adjust-test',
      name: 'Этап 1 отдых',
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
  testWidgets('отдых: +30/−10 двигают таймер, минус до нуля завершает',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = GymRepository(db);
    await repo.setSetting('restWork', '10');
    await repo.setSetting('restWarmup', '10');
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(program: _program(), initialWeek: 5),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.textContaining('Рабочий 1 • 85 кг'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // отдых 10 с после рабочего сета
    expect(find.textContaining('Отдых 0:10'), findsOneWidget);

    await tester.tap(find.text('+30'));
    await tester.pump();
    expect(find.textContaining('Отдых 0:40'), findsOneWidget);

    await tester.tap(find.text('-10'));
    await tester.pump();
    expect(find.textContaining('Отдых 0:30'), findsOneWidget);

    // черновик хранит сдвинутый конец отдыха
    final draft = await repo.draftByKey('rest-adjust-test');
    expect(draft, isNotNull);
    final j = jsonDecode(draft!.stateJson) as Map<String, dynamic>;
    expect(j['restEndsAt'], isNotNull);

    // минус больше остатка — отдых завершается, баннер исчезает
    await tester.tap(find.text('-30'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Отдых 0:'), findsNothing);
    expect(find.text('Пропустить'), findsNothing);
  });
}
