import 'matrix.dart';

/// Тип замера: максимум на 1 раз или на 5 повторений (якорь матрицы).
enum TestKind { rm1, rm5 }

/// Шаг тренировки-замера 1RM: разминочный подход лестницы или попытка.
class TestWorkoutStep {
  const TestWorkoutStep({
    required this.label,
    required this.weight,
    required this.reps,
    required this.warmup,
    this.restAfterSeconds = 120,
    this.cue = '',
    this.optional = false,
  });

  final String label;
  final double weight;
  final int reps;
  final bool warmup;

  /// Отдых после шага (сек): таймер тренировки подхватывает его.
  final int restAfterSeconds;
  final String cue;

  /// Опционная попытка: только если предыдущая шла чисто.
  final bool optional;
}

/// Лестница к замеру: гриф ×2, разминочные ступени, калибровочный сингл и
/// попытки. 1RM: ступени 32/48/64/76%, синглы 84/90%, попытки 96/100/102% ×1.
/// 5RM: ступени 40/60/75/85%, сингл 92%, попытки 96/100/104% ×5.
/// Веса округляются под шаг блинов; ступени не выше предыдущего веса
/// пропускаются.
List<TestWorkoutStep> testWorkoutPlan(
  double target, {
  double increment = 2.5,
  double barWeight = 20,
  TestKind kind = TestKind.rm1,
}) {
  final steps = <TestWorkoutStep>[
    TestWorkoutStep(
        label: 'Гриф',
        weight: barWeight,
        reps: kind == TestKind.rm1 ? 10 : 5,
        warmup: true,
        restAfterSeconds: 60,
        cue: 'Хват, лопатки, траектория'),
    TestWorkoutStep(
        label: 'Гриф',
        weight: barWeight,
        reps: kind == TestKind.rm1 ? 10 : 5,
        warmup: true,
        restAfterSeconds: 60,
        cue: 'Второй проход техники'),
  ];
  var last = barWeight;
  final ladder = kind == TestKind.rm1
      ? const [
          (0.32, 5, 75, 'Лёгкий вес, скорость'),
          (0.48, 5, 90, 'Техника, без натуга'),
          (0.64, 3, 120, 'Взрывной подъём'),
          (0.76, 2, 150, 'Скорость, не до отказа'),
          (0.84, 1, 180, 'Калибровка: должен лететь'),
          (0.90, 1, 180, 'Последний сингл перед попытками'),
        ]
      : const [
          (0.60, 5, 90, 'Техника, без натуга'),
          (0.80, 3, 120, 'Взрывной подъём'),
        ];
  for (final (fraction, reps, rest, cue) in ladder) {
    final w = roundToIncrement(target * fraction, increment);
    if (w <= last) continue;
    steps.add(TestWorkoutStep(
        label: '${(fraction * 100).round()}%',
        weight: w,
        reps: reps,
        warmup: true,
        restAfterSeconds: rest,
        cue: cue));
    last = w;
  }
  final attemptReps = kind == TestKind.rm1 ? 1 : 5;
  final middleLabel = kind == TestKind.rm1 ? 'Попытка 2 = 1RM' : 'Попытка 2 = 5RM';
  final attempts = [
    (kind == TestKind.rm1 ? 0.96 : 0.95, 'Попытка 1'),
    (1.00, middleLabel),
    (kind == TestKind.rm1 ? 1.02 : 1.05, 'Попытка 3'),
  ];
  for (var i = 0; i < attempts.length; i++) {
    final (fraction, label) = attempts[i];
    var w = roundToIncrement(target * fraction, increment);
    if (w <= last) {
      w = last + (increment > 0 ? increment : 2.5);
    }
    steps.add(TestWorkoutStep(
        label: label,
        weight: w,
        reps: attemptReps,
        warmup: false,
        restAfterSeconds: i == 2 ? 0 : 270,
        cue: i == 2
            ? 'Опция: только если предыдущая попытка шла чисто'
            : kind == TestKind.rm1
                ? 'Максимум: читай скорость грифа'
                : '5 повторений: все чисто, без помощи',
        optional: i == 2));
    last = w;
  }
  return steps;
}

/// Поиск 5RM с нуля (истории нет): пустой гриф и ступени +4/8/12/16 шагов
/// блинов, все по 5 повторений. Дальше подходы добавляются в тренировке
/// кнопкой «+», пока пятёрка идёт чисто; лучший чистый сет ×5 = якорь.
List<TestWorkoutStep> testWorkoutSearch({
  double increment = 2.5,
  double barWeight = 20,
}) {
  final step = increment > 0 ? increment : 2.5;
  return [
    for (var i = 0; i < 5; i++)
      TestWorkoutStep(
        label: i == 0 ? 'Гриф' : 'Поиск $i',
        weight: barWeight + 4 * step * i,
        reps: 5,
        warmup: false,
        restAfterSeconds: 120,
        cue: i == 0
            ? 'С нуля: пустой гриф, техника'
            : '5 чисто — добавляйте подходы кнопкой «+»',
      ),
  ];
}
