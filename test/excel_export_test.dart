import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/presets.dart';
import 'package:my_gym_app/core/program.dart';
import 'package:my_gym_app/data/excel_export.dart';

Program _program() => Program(
      id: 'export-test',
      name: 'Экспорт',
      weeks: 14,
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
              ),
          ]),
      ],
    );

void main() {
  test('Excel-экспорт повторяет раскладку файла пользователя', () {
    final bytes = exportProgramXlsx(_program());
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['Тренировки'];
    double num(String cell) {
      final v = sheet.cell(CellIndex.indexByString(cell)).value;
      return switch (v) {
        DoubleCellValue d => d.value,
        IntCellValue i => i.value.toDouble(),
        _ => throw StateError('not numeric: $v'),
      };
    }
    String text(String cell) =>
        (sheet.cell(CellIndex.indexByString(cell)).value as TextCellValue)
            .value
            .text!;

    // первая пара блоков: присед (A–D) и жим (F–I)
    expect(text('A1'), 'Приседания (до параллели)');
    expect(text('F1'), 'Жим лёжа');
    expect(text('A2'), 'Недели');
    expect(text('D2'), '3х5');
    // неделя 1 = строка 3
    expect(num('B3'), 82);
    expect(num('C3'), 88);
    expect(num('D3'), 97);
    // неделя 5 = строка 7: якоря
    expect(num('D7'), 107);
    expect(num('I7'), 85);
    // неделя 14 = строка 16
    expect(num('D16'), 120);
    expect(num('I16'), 98);
    // вторая пара блоков: тяга книзу и становая, заголовок строка 18
    expect(text('A18'), 'Тяга книзу (до груди)');
    expect(text('F18'), 'Становая тяга');
    expect(num('D24'), 75);
    expect(num('I24'), 125);
  });
}
