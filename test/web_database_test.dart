@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/data/database.dart';

void main() {
  test('AppDatabase создаётся в вебе без ArgumentError (web-параметр задан)', () {
    expect(() => AppDatabase(), returnsNormally);
  });

  test('БД открывается и отвечает на запрос в вебе', () async {
    final db = AppDatabase();
    final rows = await db.select(db.programs).get();
    expect(rows, isEmpty);
    await db.close();
  });
}
