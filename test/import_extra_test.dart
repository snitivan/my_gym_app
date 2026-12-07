import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/backup.dart';
import 'package:my_gym_app/data/database.dart';
import 'package:my_gym_app/data/repository.dart';

void main() {
  test('импорт xlsx-бэкапа воспроизводит файл пользователя', () async {
    final json = File('backup_2026_extra.json').readAsStringSync();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await importBackupJson(db, json);
    final repo = GymRepository(db);
    final p = (await repo.program('import-2026-extra'))!;

    expect(p.weeks, 17);
    expect(p.days[0].slots.length, 4); // присед, жим, тяга книзу, икры
    expect(p.days[1].slots.length, 4); // тяга, шраги, подтягивания, жим узким
    expect(p.days[0].slots[3].scheme.reps, '20');

    // порядок слотов: Пн squat, bench, pulldown, calf; Пт deadlift, shrug, pullup, closegrip
    double work(int day, int slot, int week) =>
        resolveWeek(p, week)[day][slot].weights[2]!;

    expect(work(0, 1, 14), 105); // жим D16
    expect(work(0, 1, 16), 107.5); // жим D18
    expect(work(0, 1, 17), 110); // жим D19
    expect(work(0, 0, 12), 107.5); // присед D34
    expect(work(0, 0, 17), 118); // присед D39
    expect(work(0, 3, 14), 96); // икры D77
    expect(work(0, 3, 17), 100); // икры D80
    expect(work(1, 0, 15), 131); // становая I17
    expect(work(1, 0, 17), 135); // становая I19
    expect(work(1, 2, 13), 21); // подтягивания I56 (делоад)
    expect(work(1, 3, 16), 97.5); // жим узким I79
    // тяга книзу: фтические веса пользователя из колонки E (5 сетов)
    expect(resolveWeek(p, 1)[0][2].weights, [45, 50, 60, 60, 60]);
    expect(resolveWeek(p, 8)[0][2].weights, [55, 65, 70, 70, 70]);

    expect(await repo.setting('currentWeek:import-2026-extra'), '17');
    expect((await repo.programVersions('import-2026-extra')).length, 1);
    await db.close();
  });
}
