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
import 'package:my_gym_app/ui/workout_screen.dart';

Program _program({int benchOffset = 0}) => Program(
      id: 'feat-test',
      name: 'Тест возможностей',
      weeks: 17,
      days: [
        for (final day in StagePresets.stage1.days)
          ProgramDay(name: day.name, slots: [
            for (final slot in day.slots)
              ExerciseSlot(
                exercise: slot.exercise,
                scheme: slot.scheme,
                anchor: switch (slot.exercise.id) {
                  'squat' => 107,
                  'bench' => 85,
                  'pulldown' => 75,
                  'deadlift' => 125,
                  'shrug' => 100,
                  'pullup' => 20,
                  'closegrip' => 97,
                  _ => null,
                },
                weekOffset:
                    slot.exercise.id == 'bench' ? benchOffset : 0,
              ),
          ]),
      ],
    );

void main() {
  late AppDatabase db;
  late GymRepository repo;

  Future<void> pumpWithDb(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pumpApp(WidgetTester tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    repo = GymRepository(db);
    await pumpWithDb(tester);
  }

  Future<void> pumpWorkout(WidgetTester tester,
      {int week = 5, (int, int)? solo}) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        home: WorkoutScreen(
            program: _program(), initialWeek: week, solo: solo),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> logSet(WidgetTester tester, String rowLabel,
      {String? reps, bool forced = false}) async {
    final finder = find.textContaining(rowLabel);
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    if (reps != null) {
      await tester.enterText(
          find.widgetWithText(TextField, 'Повторения'), reps);
    }
    if (forced) {
      await tester.tap(find.text('Зачесть выполненным'));
      await tester.pump();
    }
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('таймер 3/5 мин продолжает идти в фоне и при блокировке',
      (tester) async {
    await pumpWorkout(tester);
    await logSet(tester, 'Разогрев 1 • 68 кг');
    expect(find.text('Отдых 3:00'), findsOneWidget);
    await tester.tap(find.text('Пропустить'));
    await tester.pump();
    await logSet(tester, 'Рабочий 1 • 85 кг');
    expect(find.text('Отдых 5:00'), findsOneWidget);

    // уход в фон: отсчёт не сбрасывается и продолжается (кадры в фоне не
    // рисуются, поэтому проверяем отображение после возврата)
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(seconds: 60));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Отдых 4:00'), findsOneWidget);

    // гасим остаток, чтобы не осталось pending-таймеров
    await tester.pump(const Duration(seconds: 241));
    expect(find.textContaining('Отдых'), findsNothing);
  });

  testWidgets('зачёт с меньшими повторами и дополнительный подход',
      (tester) async {
    await pumpWorkout(tester);
    await logSet(tester, 'Рабочий 1 • 85 кг', reps: '3', forced: true);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.textContaining('зачтено'), findsOneWidget);

    await tester.tap(find.text('Добавить подход').first);
    await tester.pump();
    expect(find.textContaining('Доп. подход 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('неделя сменяется только после последнего дня', (tester) async {
    await pumpWorkout(tester);
    for (final weight in ['107', '85', '75']) {
      for (var n = 1; n <= 3; n++) {
        await logSet(tester, 'Рабочий $n • $weight кг');
      }
    }
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Осталась тренировка «Пятница»'), findsOneWidget);
    expect(await repo.setting('currentWeek:feat-test'), '5');
    await tester.pump(const Duration(seconds: 301));
  });

  testWidgets('отдельная тренировка одного упражнения', (tester) async {
    await pumpWorkout(tester, solo: (0, 1));
    expect(find.text('Жим лёжа'), findsOneWidget);
    expect(find.text('Приседания (до параллели)'), findsNothing);
    for (var n = 1; n <= 3; n++) {
      await logSet(tester, 'Рабочий $n • 85 кг');
    }
    await tester.tap(find.text('Завершить тренировку'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Упражнение записано'), findsOneWidget);
    expect(await repo.setting('currentWeek:feat-test'), isNull);
    final workouts = await repo.workouts();
    expect(workouts.length, 1);
    expect(workouts.single.dayIndex, 0);
    await tester.pump(const Duration(seconds: 301));
  });

  test('сдвиг недели упражнения меняет расчёт матрицы', () {
    final p = _program(benchOffset: 2);
    // неделя программы 5 + сдвиг 2 = неделя матрицы 7: рабочий 85+3=88
    expect(resolveWeek(p, 5)[0][1].weights[2], 88);
    expect(resolveWeek(p, 5)[0][0].weights[2], 107);
  });

  testWidgets('история: удаление тренировки и очистка', (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    repo = GymRepository(db);
    for (var i = 0; i < 2; i++) {
      await repo.logWorkout(
        programId: 'feat-test',
        week: 5,
        dayIndex: 0,
        date: DateTime(2026, 12, 6 + i),
        sets: const [
          LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 85, reps: 5),
        ],
      );
    }
    await pumpWithDb(tester);
    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    expect(find.text('06.12.2026'), findsOneWidget);
    expect(find.text('07.12.2026'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Удалить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Удалить').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('07.12.2026'), findsNothing);

    await tester.tap(find.byTooltip('Очистить историю'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Очистить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Пока нет записанных тренировок'), findsOneWidget);
  });

  testWidgets('история: редактирование повторов сета', (tester) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    repo = GymRepository(db);
    await repo.logWorkout(
      programId: 'feat-test',
      week: 5,
      dayIndex: 0,
      date: DateTime(2026, 12, 6),
      sets: const [
        LoggedSet(exerciseId: 'bench', setIndex: 2, weight: 85, reps: 5),
      ],
    );
    await pumpWithDb(tester);
    await tester.tap(find.byIcon(Icons.history));
    await tester.pump();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Изменить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.widgetWithText(TextField, 'Повт.'), '3');
    await tester.tap(find.text('Сохранить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('06.12.2026'));
    await tester.pump();
    expect(find.textContaining('факт 85 кг × 3'), findsOneWidget);
  });

  testWidgets('1RM: калькулятор и запись замера', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.emoji_events));
    await tester.pump();
    await tester.tap(find.byTooltip('Калькулятор и замеры'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Эпли: 116.7 кг'), findsOneWidget);
    expect(find.text('Бжицки: 112.5 кг'), findsOneWidget);

    await tester.tap(find.text('Замер'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextField, 'Вес, кг')),
        '120');
    await tester.tap(find.text('Записать'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('120 кг × 1'), findsOneWidget);
    expect(find.textContaining('1RM (Эпли): 120 кг'), findsOneWidget);
  });
}
