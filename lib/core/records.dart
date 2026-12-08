import 'dart:math' as math;

class SetLog {
  const SetLog({
    required this.weight,
    required this.reps,
    required this.date,
    this.programId,
  });

  final double weight;
  final int reps;
  final DateTime date;

  /// Программа-источник записи (в т.ч. уникальные тренировки).
  final String? programId;
}

/// Расчётный 1RM по Эпли: w × (1 + r/30); для 1 повторения — сам вес.
double epley1Rm(double weight, int reps) {
  if (reps < 1) {
    throw ArgumentError.value(reps, 'reps', 'Должно быть >= 1');
  }
  if (reps == 1) return weight;
  return weight * (1 + reps / 30.0);
}

/// Якорь матрицы (рабочий вес 3×5 на 5-й неделе) из замера:
/// при 5 повторениях — сам вес (5RM), иначе оценка 5RM из расчётного 1RM
/// по обратной формуле Эпли.
double anchorFromTest(double weight, int reps) {
  if (reps == 5) return weight;
  return epley1Rm(weight, reps) / (1 + 5 / 30.0);
}

/// Расчётный 1RM по Бжицки: w × 36 / (37 − r); точен до ~10 повторений.
double brzycki1Rm(double weight, int reps) {
  if (reps < 1 || reps >= 37) {
    throw ArgumentError.value(reps, 'reps', 'Должно быть в [1, 36]');
  }
  if (reps == 1) return weight;
  return weight * 36.0 / (37 - reps);
}

/// Расчётный 1RM по Ломбарди: w × r^0.10.
double lombardi1Rm(double weight, int reps) {
  if (reps < 1) {
    throw ArgumentError.value(reps, 'reps', 'Должно быть >= 1');
  }
  if (reps == 1) return weight;
  return weight * math.pow(reps, 0.10);
}

/// Рекорд по максимальному весу; при равном весе — больше повторений.
SetLog? heaviestSet(Iterable<SetLog> logs) {
  SetLog? best;
  for (final log in logs) {
    if (best == null ||
        log.weight > best.weight ||
        (log.weight == best.weight && log.reps > best.reps)) {
      best = log;
    }
  }
  return best;
}

/// Рекорд по расчётному 1RM.
SetLog? bestEstimated1Rm(Iterable<SetLog> logs) {
  SetLog? best;
  var bestValue = 0.0;
  for (final log in logs) {
    final value = epley1Rm(log.weight, log.reps);
    if (best == null || value > bestValue) {
      best = log;
      bestValue = value;
    }
  }
  return best;
}
