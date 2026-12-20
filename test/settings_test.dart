import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/fetch_text.dart';
import 'package:my_gym_app/data/repository.dart';
import 'package:my_gym_app/main.dart';
import 'package:my_gym_app/ui/providers.dart';

void main() {
  testWidgets('восстановление из JSON-текста заменяет данные', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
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

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pump();
    await tester.tap(find.text('Восстановить из JSON-текста'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
        find.widgetWithText(TextField, '{"version": 1, ...}'), json);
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

  testWidgets('LAN-ссылка: диалог открывается и принимает URL', (tester) async {
    tester.view.physicalSize = const Size(800, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const GymApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pump();
    await tester.tap(find.text('Восстановить из ссылки (LAN)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
        find.widgetWithText(
            TextField, 'http://192.168.3.50:8080/backup_2026_extra.json'),
        'http://127.0.0.1:1/b.json');
    await tester.tap(find.text('Отмена'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ссылка на JSON-бэкап'), findsNothing);
  });

  test('fetchText + importBackupJson с локального HTTP-сервера', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await GymRepository(db).setSetting('weightIncrement', '1');
    addTearDown(db.close);
    final json = File('backup_2026_extra.json').readAsStringSync();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response
        ..headers.contentType = ContentType.json
        ..write(json);
      req.response.close();
    });
    // binding suite подменяет HttpClient заглушкой (400) — снимаем подмену
    HttpOverrides.global = null;
    final text = await fetchText('http://127.0.0.1:${server.port}/b.json');
    await importBackupJson(db, text);
    await server.close();
    expect(await GymRepository(db).program('import-2026-extra'), isNotNull);
  });
}
