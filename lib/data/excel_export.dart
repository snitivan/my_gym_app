import 'package:excel/excel.dart';

import '../core/program.dart';

/// Экспорт в формате файла «Тренировки 2026 (3).xlsx»: блоки упражнений
/// парами (колонки A–D и F–I), строка 1 — название, строка 2 — заголовок
/// «Недели / 1х5 / 1х5 / 3х5», далее строки недель; между парами пустая строка.
List<int> exportProgramXlsx(Program program) {
  final excel = Excel.createExcel();
  final defaultName = excel.tables.keys.first;
  const sheetName = 'Тренировки';
  excel.rename(defaultName, sheetName);
  final sheet = excel[sheetName];

  final weeks = program.weeks;
  final byWeek = [for (var w = 1; w <= weeks; w++) resolveWeek(program, w)];
  final blockHeight = weeks + 2;

  void put(int col, int row, CellValue value) {
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row))
        .value = value;
  }

  var i = 0;
  for (var d = 0; d < program.days.length; d++) {
    for (var s = 0; s < program.days[d].slots.length; s++) {
      final slot = program.days[d].slots[s];
      final pair = i ~/ 2;
      final col = i.isEven ? 0 : 5;
      final top = pair * (blockHeight + 1);
      final reps = slot.scheme.reps;

      put(col, top, TextCellValue(slot.exercise.name));
      put(col, top + 1, TextCellValue('Недели'));
      put(col + 1, top + 1, TextCellValue('1х$reps'));
      put(col + 2, top + 1, TextCellValue('1х$reps'));
      put(col + 3, top + 1, TextCellValue('3х$reps'));
      for (var w = 1; w <= weeks; w++) {
        final row = top + 1 + w;
        put(col, row, IntCellValue(w));
        final weights = byWeek[w - 1][d][s].weights;
        for (var c = 0; c < 3; c++) {
          final weight = weights[c == 0 ? 0 : c == 1 ? 1 : 2];
          put(
            col + 1 + c,
            row,
            weight == null
                ? TextCellValue(slot.scheme.matrix ? '—' : 'свой вес')
                : DoubleCellValue(weight),
          );
        }
      }
      i++;
    }
  }
  return excel.save() ?? [];
}
