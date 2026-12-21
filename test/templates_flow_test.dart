import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('шаблоны: создание, редактирование, запуск и удаление',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final repo = GymRepository(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // создание шаблона
    final createFinder = find.text('Создать шаблон');
    await tester.scrollUntilVisible(createFinder, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(createFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Новый шаблон'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Вес, кг'), '60');
    await tester.tap(find.text('Сохранить шаблон'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // шаблон появился на главном экране (вкладка «Программы»)
    expect(await repo.templates(), hasLength(1));
    final cardFinder = find.text('Мой шаблон');
    await tester.scrollUntilVisible(cardFinder, 100,
        scrollable: find.byType(Scrollable).first);
    expect(cardFinder, findsOneWidget);

    // редактирование: переименование
    await tester.tap(find.byTooltip('Редактировать шаблон'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
        find.widgetWithText(TextField, 'Название'), 'Переименованный');
    await tester.tap(find.text('Сохранить шаблон'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect((await repo.templates()).single.name, 'Переименованный');

    // запуск как разовой тренировки
    final renamedFinder = find.text('Переименованный');
    await tester.scrollUntilVisible(renamedFinder, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(renamedFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Завершить тренировку'), findsOneWidget);
    expect((await repo.programs(includeArchived: true)).length, 1);

    // выход через подтверждение (сброс черновика)
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Закончить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // удаление шаблона
    final deleteFinder = find.byTooltip('Удалить шаблон');
    await tester.scrollUntilVisible(deleteFinder, 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(deleteFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Удалить'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await repo.templates(), isEmpty);
  });
}
