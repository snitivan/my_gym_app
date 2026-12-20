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

  /// Шаг округа с учётом кратности зала: своё значение упражнения,
  /// иначе общая настройка кратности.
  double get effectiveIncrement =>
      increment > 0 ? increment : defaultWeightIncrement;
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

/// Индивидуальный план подхода вне матрицы: свой вес и повторения
/// (пирамида разминки и попытки замера 1RM).
class PlannedSet {
  const PlannedSet({
    this.weight,
    required this.reps,
    this.warmup = false,
    this.restSeconds,
  });

  final double? weight;
  final int reps;
  final bool warmup;

  /// Отдых после подхода (сек) из лестницы замера; null — настройки таймера.
  final int? restSeconds;
}

class ExerciseSlot {
  const ExerciseSlot({
    required this.exercise,
    required this.scheme,
    this.anchor,
    this.overrides = const {},
    this.percentOf,
    this.note,
    this.weekOffset = 0,
    this.fixedWeight,
    this.plannedSets,
  });

  final Exercise exercise;
  final SetScheme scheme;

  /// Задающее число матрицы: рабочий вес 5-й недели.
  /// null — расчётных весов нет (свой вес / фиксированный вес, писать факт).
  final double? anchor;
  final MatrixOverrides overrides;
  final PercentRef? percentOf;
  final String? note;

  /// Индивидуальный сдвиг недели упражнения относительно недели программы
  /// (упражнения могут прогрессировать в разном темпе).
  final int weekOffset;

  /// Фиксированный вес всех сетов вне матрицы (уникальные тренировки).
  final double? fixedWeight;

  /// Индивидуальный план подходов (вес/повторения каждого сета). Если задан,
  /// тренировка строится по нему, а не по схеме и матрице.
  final List<PlannedSet>? plannedSets;

  WeightMatrix get matrix => WeightMatrix(
        anchor: anchor ?? 0,
        overrides: overrides,
        increment: exercise.effectiveIncrement,
      );
}

class ProgramDay {
  const ProgramDay({
    required this.name,
    required this.slots,
    this.weekday,
    this.hour,
    this.minute,
  });

  final String name;
  final List<ExerciseSlot> slots;

  /// День недели (1=Пн..7=Вс) для раскладки цикла по календарю.
  final int? weekday;

  /// Своё время тренировок этого дня (иначе общее время заполнения).
  final int? hour;
  final int? minute;
}

/// День недели из имени дня («Понедельник», «Пн», …).
int? weekdayFromName(String name) {
  const map = {
    'понедельник': 1, 'пн': 1,
    'вторник': 2, 'вт': 2,
    'среда': 3, 'ср': 3,
    'четверг': 4, 'чт': 4,
    'пятница': 5, 'пт': 5,
    'суббота': 6, 'сб': 6,
    'воскресенье': 7, 'вс': 7,
  };
  return map[name.trim().toLowerCase()];
}

/// Даты цикла по дням: неделя anchored на понедельник недели startDate;
/// включаются только даты не раньше startDate.
List<(int week, int dayIndex, DateTime date)> scheduleDates(
    Program program, DateTime startDate) {
  final start = DateTime(startDate.year, startDate.month, startDate.day);
  final monday = start.subtract(Duration(days: start.weekday - 1));
  final result = <(int week, int dayIndex, DateTime date)>[];
  for (var w = 1; w <= program.weeks; w++) {
    for (var d = 0; d < program.days.length; d++) {
      final wd = program.days[d].weekday ??
          weekdayFromName(program.days[d].name) ??
          ((start.weekday + d - 1) % 7 + 1);
      final date = monday.add(Duration(days: wd - 1 + (w - 1) * 7));
      if (!date.isBefore(start)) result.add((w, d, date));
    }
  }
  return result;
}

class Program {
  const Program({
    required this.id,
    required this.name,
    required this.weeks,
    required this.days,
    this.restDaysAfter = 0,
    this.description = '',
  });

  final String id;
  final String name;
  final int weeks;
  final List<ProgramDay> days;

  /// Дни полного отдыха после цикла (по книге — 10 между этапами).
  final int restDaysAfter;
  final String description;
}

/// Предписание на неделю: вес каждого сета.
/// null — свой вес / фиксированный вес / без отягощения (записывать факт).
class SlotPrescription {
  const SlotPrescription({required this.slot, required this.weights});

  final ExerciseSlot slot;
  final List<double?> weights;
}

/// Расчёт весов всех упражнений программы на заданную неделю.
List<List<SlotPrescription>> resolveWeek(Program program, int programWeek) {
  MatrixColumn columnForSet(int setIndex) => setIndex == 0
      ? MatrixColumn.warmup1
      : setIndex == 1
          ? MatrixColumn.warmup2
          : MatrixColumn.work;

  // Защита от битых percentOf-ссылок (цикл, ссылка на себя, выход за
  // границы структуры): такая ссылка игнорируется, вес считается от якоря.
  final visiting = <(int, int)>{};
  final cache = <(int, int), List<double?>>{};

  List<double?> weightsFor(int dayIndex, int slotIndex) {
    final cached = cache[(dayIndex, slotIndex)];
    if (cached != null) return cached;
    final slot = program.days[dayIndex].slots[slotIndex];
    final week = programWeek + slot.weekOffset;
    final ref = slot.percentOf;
    final coord = (dayIndex, slotIndex);
    final refValid = ref != null &&
        (ref.dayIndex, ref.slotIndex) != coord &&
        !visiting.contains((ref.dayIndex, ref.slotIndex)) &&
        ref.dayIndex >= 0 &&
        ref.dayIndex < program.days.length &&
        ref.slotIndex >= 0 &&
        ref.slotIndex < program.days[ref.dayIndex].slots.length;
    final List<double?> base;
    if (refValid) {
      visiting.add(coord);
      final refWeights = weightsFor(ref.dayIndex, ref.slotIndex);
      visiting.remove(coord);
      base = [
        for (final w in refWeights)
          w == null
              ? null
              : roundToIncrement(
                  w * ref.fraction, slot.exercise.effectiveIncrement),
      ];
    } else if (slot.scheme.matrix && slot.anchor != null) {
      base = [
        for (var i = 0; i < slot.scheme.sets; i++)
          roundToIncrement(
            slot.anchor! + matrixOffset(week, columnForSet(i)),
            slot.exercise.effectiveIncrement,
          ),
      ];
    } else if (slot.plannedSets != null) {
      base = [for (final p in slot.plannedSets!) p.weight];
    } else {
      base = List<double?>.filled(slot.scheme.sets, slot.fixedWeight);
    }
    final result = [
      for (var i = 0; i < base.length; i++)
        slot.overrides[(week, columnForSet(i))] ?? base[i],
    ];
    cache[coord] = result;
    return result;
  }

  return [
    for (var d = 0; d < program.days.length; d++)
      [
        for (var s = 0; s < program.days[d].slots.length; s++)
          SlotPrescription(
            slot: program.days[d].slots[s],
            weights: weightsFor(d, s),
          ),
      ],
  ];
}
