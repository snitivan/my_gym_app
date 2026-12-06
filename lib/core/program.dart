import 'matrix.dart';

enum WeightMode {
  /// Штанга/гантели: вес = якорь + смещение матрицы.
  barbell,

  /// Свой вес: якорь = дополнительное отягощение (может быть отрицательным —
  /// помощь/резина); отрицательные расчётные значения допустимы.
  bodyweight,
}

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    this.weightMode = WeightMode.barbell,
    this.increment = 0,
  });

  final String id;
  final String name;
  final WeightMode weightMode;

  /// Шаг округления расчётных весов под доступные блины (0 — точно).
  final double increment;
}

class SetScheme {
  const SetScheme({
    required this.sets,
    required this.reps,
    this.matrix = false,
  });

  final int sets;

  /// Повторения: "5", "6", "20", "40-50", "max" (до отказа).
  final String reps;

  /// Схема матрицы: первые два сета разогревочные (1×reps), последние 3 —
  /// рабочие с весом колонки work.
  final bool matrix;

  static const matrix5x5 = SetScheme(sets: 5, reps: '5', matrix: true);
  static const matrix5x6 = SetScheme(sets: 5, reps: '6', matrix: true);
}

/// Вес как доля от весов другого упражнения: например, пятничный присед
/// этапа 2 = 75% понедельничного (книга: «на 20–30 процентов легче»).
class PercentRef {
  const PercentRef({
    required this.dayIndex,
    required this.slotIndex,
    required this.fraction,
  });

  final int dayIndex;
  final int slotIndex;
  final double fraction;
}

class ExerciseSlot {
  const ExerciseSlot({
    required this.exercise,
    required this.scheme,
    this.anchor,
    this.overrides = const {},
    this.percentOf,
    this.note,
  });

  final Exercise exercise;
  final SetScheme scheme;

  /// Задающее число матрицы: рабочий вес 5-й недели.
  /// null — расчётных весов нет (свой вес / фиксированный вес, писать факт).
  final double? anchor;
  final MatrixOverrides overrides;
  final PercentRef? percentOf;
  final String? note;

  WeightMatrix get matrix => WeightMatrix(
        anchor: anchor ?? 0,
        overrides: overrides,
        increment: exercise.increment,
      );
}

class ProgramDay {
  const ProgramDay({required this.name, required this.slots});

  final String name;
  final List<ExerciseSlot> slots;
}

class Program {
  const Program({
    required this.id,
    required this.name,
    required this.weeks,
    required this.days,
    this.restDaysAfter = 0,
    this.description = '',
    this.daysPerWeek,
  });

  final String id;
  final String name;
  final int weeks;
  final List<ProgramDay> days;

  /// Дни полного отдыха после цикла (по книге — 10 между этапами).
  final int restDaysAfter;
  final String description;

  /// Сколько дней в неделю тренируется пользователь. Если меньше, чем
  /// days.length, дни ротуются по кругу (комбинатор 3-дневной программы
  /// под 2 дня/нед). null — все дни каждую неделю.
  final int? daysPerWeek;
}

/// Индексы дней (в program.days), которые тренируются на данной неделе.
/// При daysPerWeek < days.length дни чередуются по кругу: для 3 дней и 2
/// тренировок неделя 1 = дни 0+1, неделя 2 = дни 2+0, неделя 3 = дни 1+2.
List<int> effectiveDayIndices(Program program, int week) {
  final d = program.days.length;
  final k = program.daysPerWeek;
  if (d == 0) return const [];
  if (k == null || k >= d) return [for (var i = 0; i < d; i++) i];
  return [for (var j = 0; j < k; j++) ((week - 1) * k + j) % d];
}

/// Предписание на неделю: вес каждого сета.
/// null — свой вес / фиксированный вес / без отягощения (записывать факт).
class SlotPrescription {
  const SlotPrescription({required this.slot, required this.weights});

  final ExerciseSlot slot;
  final List<double?> weights;
}

/// Расчёт весов всех упражнений программы на заданную неделю.
List<List<SlotPrescription>> resolveWeek(Program program, int week) {
  MatrixColumn columnForSet(int setIndex) => setIndex == 0
      ? MatrixColumn.warmup1
      : setIndex == 1
          ? MatrixColumn.warmup2
          : MatrixColumn.work;

  List<double?> weightsFor(int dayIndex, int slotIndex) {
    final slot = program.days[dayIndex].slots[slotIndex];
    final ref = slot.percentOf;
    final List<double?> base;
    if (ref != null) {
      final refWeights = weightsFor(ref.dayIndex, ref.slotIndex);
      base = [
        for (final w in refWeights)
          w == null
              ? null
              : roundToIncrement(w * ref.fraction, slot.exercise.increment),
      ];
    } else if (slot.scheme.matrix && slot.anchor != null) {
      base = [
        for (var i = 0; i < slot.scheme.sets; i++)
          roundToIncrement(
            slot.anchor! + matrixOffset(week, columnForSet(i)),
            slot.exercise.increment,
          ),
      ];
    } else {
      base = List<double?>.filled(slot.scheme.sets, null);
    }
    return [
      for (var i = 0; i < base.length; i++)
        slot.overrides[(week, columnForSet(i))] ?? base[i],
    ];
  }

  return [
    for (final d in effectiveDayIndices(program, week))
      [
        for (var s = 0; s < program.days[d].slots.length; s++)
          SlotPrescription(
            slot: program.days[d].slots[s],
            weights: weightsFor(d, s),
          ),
      ],
  ];
}
