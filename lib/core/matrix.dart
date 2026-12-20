/// Колонки матрицы весов: два разогревочных сета 1×5 и рабочие сеты 3×5.
enum MatrixColumn { warmup1, warmup2, work }

/// Смещения (кг) от якоря — рабочего веса 5-й недели.
///
/// Матрица имеет единственное задающее число (ячейка D7 в
/// «матрица расчета веса.xlsx»); все остальные веса = якорь + смещение.
/// Недели 1–13 воспроизводят файл один в один.
const List<(int, int, int)> kMatrixOffsets = [
  (-25, -19, -10), // неделя 1
  (-24, -15, -8), // 2
  (-21, -12, -5), // 3
  (-19, -10, -3), // 4
  (-17, -8, 0), // 5 — якорь
  (-15, -5, 1), // 6
  (-15, -3, 3), // 7
  (-15, 0, 6), // 8
  (-15, 0, 8), // 9
  (-15, 0, 9), // 10
  (-15, 0, 10), // 11
  (-15, 0, 11), // 12
  (-15, 0, 12), // 13
];

/// Смещение для недели и колонки.
///
/// После 13-й недели разогревы заморожены, рабочий вес растёт на 1 кг в неделю
/// (расширение цикла до 14+ недель, как в журнале «Тренировки 2026»).
int matrixOffset(int week, MatrixColumn column) {
  if (week < 1) {
    throw ArgumentError.value(week, 'week', 'Неделя должна быть >= 1');
  }
  if (week <= kMatrixOffsets.length) {
    final (w1, w2, work) = kMatrixOffsets[week - 1];
    return switch (column) {
      MatrixColumn.warmup1 => w1,
      MatrixColumn.warmup2 => w2,
      MatrixColumn.work => work,
    };
  }
  return switch (column) {
    MatrixColumn.warmup1 => -15,
    MatrixColumn.warmup2 => 0,
    MatrixColumn.work => 12 + (week - kMatrixOffsets.length),
  };
}

/// Округление до шага блинов (0.5 / 1 / 2 / 2.5 кг). Шаг <= 0 — без округления.
double roundToIncrement(double weight, double increment) {
  if (increment <= 0) return weight;
  final rounded = (weight / increment).roundToDouble() * increment;
  return double.parse(rounded.toStringAsFixed(4));
}

/// Допустимые кратности зала: минимальный шаг — всегда пара блинов
/// (по одному с каждой стороны): 0.5 = 2×0.25, 1 = 2×0.5, 2 = 2×1, 2.5 = 2×1.25.
const List<double> kWeightIncrements = [0.5, 1, 2, 2.5];

/// Кратность весов зала (кг): минимальный шаг блинов. Задаётся при первом
/// запуске и в настройках, по умолчанию 1 кг. Упражнение со своим ненулевым
/// increment перекрывает это значение.
double defaultWeightIncrement = 1;

/// Точечные правки ячеек поверх расчёта: (неделя, колонка) -> вес.
typedef MatrixOverrides = Map<(int, MatrixColumn), double>;

class WeightMatrix {
  const WeightMatrix({
    required this.anchor,
    this.overrides = const {},
    this.increment = 0,
  });

  /// Задающее число: рабочий вес 3×5 на 5-й неделе (ячейка D7).
  final double anchor;

  /// Ручные переопределения ячеек; не округляются.
  final MatrixOverrides overrides;

  /// Шаг округления расчётных весов под доступные блины.
  final double increment;

  double weightAt(int week, MatrixColumn column) {
    final override = overrides[(week, column)];
    if (override != null) return override;
    return roundToIncrement(anchor + matrixOffset(week, column), increment);
  }

  List<double> weekRow(int week) =>
      [for (final column in MatrixColumn.values) weightAt(week, column)];
}
