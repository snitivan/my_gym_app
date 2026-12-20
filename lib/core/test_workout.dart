import 'matrix.dart';

/// Шаг тренировки-замера 1RM: разминочный подход или попытка максимума.
class TestWorkoutStep {
  const TestWorkoutStep({
    required this.label,
    required this.weight,
    required this.reps,
    required this.warmup,
  });

  final String label;
  final double weight;
  final int reps;
  final bool warmup;
}

/// Пирамида к замеру 1RM: гриф, разминочные подходы по процентам от цели
/// и до 3 попыток (96/100/104%). Веса округляются под шаг блинов; ступени,
/// которые не превышают предыдущий вес, пропускаются.
List<TestWorkoutStep> testWorkoutPlan(
  double target1Rm, {
  double increment = 2.5,
  double barWeight = 20,
}) {
  final steps = <TestWorkoutStep>[
    TestWorkoutStep(
        label: 'Гриф', weight: barWeight, reps: 10, warmup: true),
    TestWorkoutStep(
        label: 'Гриф', weight: barWeight, reps: 10, warmup: true),
  ];
  var last = barWeight;
  const warmupPercents = [
    (0.40, 8),
    (0.55, 5),
    (0.70, 3),
    (0.77, 2),
    (0.85, 1),
    (0.90, 1),
  ];
  for (final (fraction, reps) in warmupPercents) {
    final w = roundToIncrement(target1Rm * fraction, increment);
    if (w <= last) continue;
    steps.add(TestWorkoutStep(
        label: '${(fraction * 100).round()}%',
        weight: w,
        reps: reps,
        warmup: true));
    last = w;
  }
  const attemptPercents = [0.96, 1.00, 1.04];
  for (var i = 0; i < attemptPercents.length; i++) {
    var w = roundToIncrement(target1Rm * attemptPercents[i], increment);
    if (w <= last) {
      w = last + (increment > 0 ? increment : 2.5);
    }
    steps.add(TestWorkoutStep(
        label: 'Попытка ${i + 1}', weight: w, reps: 1, warmup: false));
    last = w;
  }
  return steps;
}
