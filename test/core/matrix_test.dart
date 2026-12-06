import 'package:flutter_test/flutter_test.dart';
import 'package:my_gym_app/core/matrix.dart';

/// Эталонные строки недель 1–13 из «Тренировки 2026 (3).xlsx» (без ручных правок).
final _expected = <double, List<List<num>>>{
  // Жим лёжа, якорь D7 = 85
  85: [
    [60, 66, 75], [61, 70, 77], [64, 73, 80], [66, 75, 82], [68, 77, 85],
    [70, 80, 86], [70, 82, 88], [70, 85, 91], [70, 85, 93], [70, 85, 94],
    [70, 85, 95], [70, 85, 96], [70, 85, 97],
  ],
  // Становая тяга, якорь I7 = 125
  125: [
    [100, 106, 115], [101, 110, 117], [104, 113, 120], [106, 115, 122],
    [108, 117, 125], [110, 120, 126], [110, 122, 128], [110, 125, 131],
    [110, 125, 133], [110, 125, 134], [110, 125, 135], [110, 125, 136],
    [110, 125, 137],
  ],
  // Присед, якорь D24 = 107
  107: [
    [82, 88, 97], [83, 92, 99], [86, 95, 102], [88, 97, 104], [90, 99, 107],
    [92, 102, 108], [92, 104, 110], [92, 107, 113], [92, 107, 115],
    [92, 107, 116], [92, 107, 117], [92, 107, 118], [92, 107, 119],
  ],
  // Шраги, якорь I24 = 100
  100: [
    [75, 81, 90], [76, 85, 92], [79, 88, 95], [81, 90, 97], [83, 92, 100],
    [85, 95, 101], [85, 97, 103], [85, 100, 106], [85, 100, 108],
    [85, 100, 109], [85, 100, 110], [85, 100, 111], [85, 100, 112],
  ],
  // Тяга книзу, якорь D41 = 75
  75: [
    [50, 56, 65], [51, 60, 67], [54, 63, 70], [56, 65, 72], [58, 67, 75],
    [60, 70, 76], [60, 72, 78], [60, 75, 81], [60, 75, 83], [60, 75, 84],
    [60, 75, 85], [60, 75, 86], [60, 75, 87],
  ],
  // Подтягивания, якорь I41 = 20 (доп. вес; минус в начале цикла допустим)
  20: [
    [-5, 1, 10], [-4, 5, 12], [-1, 8, 15], [1, 10, 17], [3, 12, 20],
    [5, 15, 21], [5, 17, 23], [5, 20, 26], [5, 20, 28], [5, 20, 29],
    [5, 20, 30], [5, 20, 31], [5, 20, 32],
  ],
  // Жим узким хватом, якорь I58 = 97
  97: [
    [72, 78, 87], [73, 82, 89], [76, 85, 92], [78, 87, 94], [80, 89, 97],
    [82, 92, 98], [82, 94, 100], [82, 97, 103], [82, 97, 105], [82, 97, 106],
    [82, 97, 107], [82, 97, 108], [82, 97, 109],
  ],
};

MatrixOverrides _ov(List<(int, MatrixColumn, double)> entries) => {
      for (final (week, column, weight) in entries) (week, column): weight,
    };

void main() {
  group('Матрица воспроизводит xlsx (недели 1–13)', () {
    _expected.forEach((anchor, rows) {
      test('якорь $anchor', () {
        final m = WeightMatrix(anchor: anchor);
        for (var week = 1; week <= 13; week++) {
          expect(m.weekRow(week), rows[week - 1], reason: 'неделя $week');
        }
      });
    });
  });

  group('Расширение цикла (неделя 14+)', () {
    test('рабочий вес +1 кг в неделю, разогревы заморожены', () {
      const m = WeightMatrix(anchor: 85);
      expect(m.weekRow(14), [70, 85, 98]);
      expect(m.weekRow(15), [70, 85, 99]);
      expect(m.weekRow(16), [70, 85, 100]);
    });

    test('становая: неделя 14 по умолчанию 138, в файле правка 140', () {
      const base = WeightMatrix(anchor: 125);
      expect(base.weightAt(14, MatrixColumn.work), 138);
      final overridden = WeightMatrix(
        anchor: 125,
        overrides: _ov([(14, MatrixColumn.work, 140)]),
      );
      expect(overridden.weightAt(14, MatrixColumn.work), 140);
    });
  });

  group('Ручные правки из журнала 2026', () {
    test('присед: разогрев1 75 (нед7) и 95 (нед8+), разогрев2 107.5 (нед9+)', () {
      final m = WeightMatrix(
        anchor: 107,
        overrides: _ov([
          (7, MatrixColumn.warmup1, 75),
          for (var w = 8; w <= 14; w++) (w, MatrixColumn.warmup1, 95),
          for (var w = 9; w <= 14; w++) (w, MatrixColumn.warmup2, 107.5),
        ]),
      );
      expect(m.weekRow(7), [75, 104, 110]);
      expect(m.weekRow(8), [95, 107, 113]);
      expect(m.weekRow(9), [95, 107.5, 115]);
      expect(m.weekRow(14), [95, 107.5, 120]);
    });

    test('шраги: разогрев1 87 (нед8+), разогрев2 93/95, неделя 14 = 114.5', () {
      final m = WeightMatrix(
        anchor: 100,
        overrides: _ov([
          for (var w = 8; w <= 14; w++) (w, MatrixColumn.warmup1, 87),
          (9, MatrixColumn.warmup2, 93),
          for (var w = 10; w <= 14; w++) (w, MatrixColumn.warmup2, 95),
          (14, MatrixColumn.work, 114.5),
        ]),
      );
      expect(m.weekRow(8), [87, 100, 106]);
      expect(m.weekRow(9), [87, 93, 108]);
      expect(m.weekRow(10), [87, 95, 109]);
      expect(m.weekRow(14), [87, 95, 114.5]);
    });

    test('подтягивания: разогрев1 −2.5/0/2.5, разогрев2 12/12.5', () {
      final m = WeightMatrix(
        anchor: 20,
        overrides: _ov([
          (7, MatrixColumn.warmup1, -2.5),
          (8, MatrixColumn.warmup1, 0),
          for (var w = 9; w <= 14; w++) (w, MatrixColumn.warmup1, 2.5),
          (9, MatrixColumn.warmup2, 12),
          for (var w = 10; w <= 14; w++) (w, MatrixColumn.warmup2, 12.5),
        ]),
      );
      expect(m.weekRow(7), [-2.5, 17, 23]);
      expect(m.weekRow(8), [0, 20, 26]);
      expect(m.weekRow(9), [2.5, 12, 28]);
      expect(m.weekRow(14), [2.5, 12.5, 33]);
    });

    test('жим узким: разогрев1 55 (нед8) и 85 (нед9+), разогрев2 97.5 (нед10+)', () {
      final m = WeightMatrix(
        anchor: 97,
        overrides: _ov([
          (8, MatrixColumn.warmup1, 55),
          for (var w = 9; w <= 14; w++) (w, MatrixColumn.warmup1, 85),
          for (var w = 10; w <= 14; w++) (w, MatrixColumn.warmup2, 97.5),
        ]),
      );
      expect(m.weekRow(8), [55, 97, 103]);
      expect(m.weekRow(9), [85, 97, 105]);
      expect(m.weekRow(10), [85, 97.5, 106]);
      expect(m.weekRow(14), [85, 97.5, 110]);
    });

    test('правка важнее округления', () {
      final m = WeightMatrix(
        anchor: 107,
        increment: 2.5,
        overrides: _ov([(9, MatrixColumn.warmup2, 107.5)]),
      );
      expect(m.weightAt(9, MatrixColumn.warmup2), 107.5);
    });
  });

  group('Округление под блины', () {
    test('шаг 2.5', () {
      expect(roundToIncrement(86, 2.5), 85);
      expect(roundToIncrement(87, 2.5), 87.5);
      expect(roundToIncrement(88.75, 2.5), 90);
    });

    test('шаг 0.5 и 1.25', () {
      expect(roundToIncrement(107.3, 0.5), 107.5);
      expect(roundToIncrement(107.2, 0.5), 107);
      expect(roundToIncrement(100.7, 1.25), 101.25);
    });

    test('шаг 0 — без округления', () {
      expect(roundToIncrement(107.3, 0), 107.3);
    });

    test('отрицательные веса (подтягивания с помощью)', () {
      expect(roundToIncrement(-2.5, 2.5), -2.5);
      expect(roundToIncrement(-3, 2.5), -2.5);
    });

    test('матрица с шагом 2.5', () {
      const m = WeightMatrix(anchor: 85, increment: 2.5);
      expect(m.weightAt(9, MatrixColumn.work), 92.5); // 93 -> 92.5
      expect(m.weightAt(5, MatrixColumn.work), 85);
    });
  });

  test('неделя < 1 — ошибка', () {
    expect(() => matrixOffset(0, MatrixColumn.work), throwsArgumentError);
  });
}
