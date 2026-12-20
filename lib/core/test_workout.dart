import 'matrix.dart';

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

/// Лестница к замеру 1RM: гриф ×2, ступени 32/48/64/76%, калибровочный
/// сингл 84%, сингл 90% и попытки 96/100/102%. Веса округляются под шаг
/// блинов; ступени не выше предыдущего веса пропускаются.
List<TestWorkoutStep> testWorkoutPlan(
  double target1Rm, {
  double increment = 2.5,
  double barWeight = 20,
}) {
  final steps = <TestWorkoutStep>[
    TestWorkoutStep(
        label: 'Гриф',
        weight: barWeight,
        reps: 10,
        warmup: true,
        restAfterSeconds: 60,
        cue: 'Хват, лопатки, траектория'),
    TestWorkoutStep(
        label: 'Гриф',
        weight: barWeight,
        reps: 10,
        warmup: true,
        restAfterSeconds: 60,
        cue: 'Второй проход техники'),
  ];
  var last = barWeight;
  const ladder = [
    (0.32, 5, 75, 'Лёгкий вес, скорость'),
    (0.48, 5, 90, 'Техника, без натуга'),
    (0.64, 3, 120, 'Взрывной подъём'),
    (0.76, 2, 150, 'Скорость, не до отказа'),
    (0.84, 1, 180, 'Калибровка: должен лететь'),
    (0.90, 1, 180, 'Последний сингл перед попытками'),
  ];
  for (final (fraction, reps, rest, cue) in ladder) {
    final w = roundToIncrement(target1Rm * fraction, increment);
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
  const attempts = [
    (0.96, 'Попытка 1'),
    (1.00, 'Попытка 2 = 1RM'),
    (1.02, 'Попытка 3'),
  ];
  for (var i = 0; i < attempts.length; i++) {
    final (fraction, label) = attempts[i];
    var w = roundToIncrement(target1Rm * fraction, increment);
    if (w <= last) {
      w = last + (increment > 0 ? increment : 2.5);
    }
    steps.add(TestWorkoutStep(
        label: label,
        weight: w,
        reps: 1,
        warmup: false,
        restAfterSeconds: i == 2 ? 0 : 270,
        cue: i == 2
            ? 'Опция: только если предыдущая попытка шла чисто'
            : 'Максимум: читай скорость грифа',
        optional: i == 2));
    last = w;
  }
  return steps;
}
