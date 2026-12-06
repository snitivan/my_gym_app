enum ProgressionAction { advanceWeek, repeatWeek, deload }

/// Правило прогрессии (как в StrongLifts): все рабочие сеты выполнены →
/// следующая неделя; иначе повтор недели; 3 неудачи подряд → делоад.
ProgressionAction decideProgression({
  required bool allWorkSetsCompleted,
  int consecutiveFailures = 0,
}) {
  if (allWorkSetsCompleted) return ProgressionAction.advanceWeek;
  if (consecutiveFailures >= 3) return ProgressionAction.deload;
  return ProgressionAction.repeatWeek;
}

/// Новый якорь после делоада: −10% по умолчанию.
double deloadAnchor(double anchor, {double fraction = 0.10}) {
  if (fraction < 0 || fraction >= 1) {
    throw ArgumentError.value(fraction, 'fraction', 'Должно быть в [0, 1)');
  }
  return anchor * (1 - fraction);
}
