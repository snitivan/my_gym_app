import '../core/program.dart';
import 'repository.dart';
import 'rest_notification.dart';

/// Раскладывает весь цикл программы в календарь по датам (планы + напоминания).
/// Прошедшие моменты не планируются. [replaceExisting] снимает прежние планы
/// программы вместе с их напоминаниями.
Future<int> fillCalendar(
  GymRepository repo,
  Program program,
  DateTime startDate,
  int hour,
  int minute, {
  bool replaceExisting = false,
}) async {
  if (replaceExisting) {
    final ids = await repo.deletePlansForProgram(program.id);
    for (final id in ids) {
      await cancelPlanNotification(id);
    }
  }
  var count = 0;
  for (final (week, dayIndex, date) in scheduleDates(program, startDate)) {
    final day = program.days[dayIndex];
    final when = DateTime(date.year, date.month, date.day,
        day.hour ?? hour, day.minute ?? minute);
    if (when.isBefore(DateTime.now())) continue;
    final id = await repo.addPlan(
      programId: program.id,
      week: week,
      dayIndex: dayIndex,
      date: when,
    );
    await schedulePlanNotification(
      id,
      when,
      'Тренировка запланирована',
      '${program.name} • неделя $week • ${program.days[dayIndex].name}',
    );
    count++;
  }
  return count;
}
