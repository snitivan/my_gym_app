import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'repository.dart';
import 'test_env.dart';

const _restNotificationId = 1001;
const _testNotificationId = 1002;

/// Режим, которым реально запланировано последнее уведомление
/// (service / alarmClock / inexact) — для диагностики на устройстве.
String lastScheduleMode = '';

const _restChannel = MethodChannel('my_gym_app/rest_timer');

/// Основной путь на Android: foreground-сервис постит обычное уведомление
/// в момент окончания отдыха без AlarmManager (vivo глушит будильники).
Future<bool> _serviceSchedule(DateTime when) async {
  try {
    await _restChannel.invokeMethod<bool>(
      'schedule',
      {'endMillis': when.millisecondsSinceEpoch},
    );
    lastScheduleMode = 'service';
    return true;
  } catch (e) {
    debugPrint('rest service schedule: $e');
    return false;
  }
}

final FlutterLocalNotificationsPlugin _plugin =
    FlutterLocalNotificationsPlugin();
bool _initialized = false;

Future<void> _ensureInit() async {
  if (_initialized) return;
  tzdata.initializeTimeZones();
  const settings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await _plugin.initialize(settings: settings);
  final android = _plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await android?.requestNotificationsPermission();
  await android?.requestExactAlarmsPermission();
  _initialized = true;
}

/// Инициализация при старте приложения (а не лениво при первом планировании):
/// разрешения запрашиваются сразу, пока пользователь видит экран.
Future<void> initNotifications() async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _ensureInit();
  } catch (e) {
    debugPrint('notifications init: $e');
  }
}

const _details = NotificationDetails(
  android: AndroidNotificationDetails(
    'rest_timer',
    'Таймер отдыха',
    channelDescription: 'Уведомление об окончании отдыха между подходами',
    importance: Importance.high,
    priority: Priority.high,
  ),
  iOS: DarwinNotificationDetails(),
);

/// Планирует уведомление «Отдых окончен» на момент [when].
/// Основной путь — foreground-сервис (обычное уведомление, без будильников);
/// fallback — alarmClock (setAlarmClock), затем inexactAllowWhileIdle.
Future<void> scheduleRestEnd(DateTime when) async {
  if (isFlutterTest || kIsWeb) return;
  if (await _serviceSchedule(when)) return;
  try {
    await _ensureInit();
    await _plugin.cancel(id: _restNotificationId);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: _restNotificationId,
        title: 'Отдых окончен',
        body: 'Пора выполнять следующий подход',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
      );
      lastScheduleMode = 'alarmClock';
    } on PlatformException {
      await _plugin.zonedSchedule(
        id: _restNotificationId,
        title: 'Отдых окончен',
        body: 'Пора выполнять следующий подход',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      lastScheduleMode = 'inexact';
    }
  } catch (e) {
    debugPrint('rest notification schedule: $e');
  }
}

Future<void> cancelRestEnd() async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _restChannel.invokeMethod<bool>('cancel');
  } catch (e) {
    debugPrint('rest service cancel: $e');
  }
  try {
    await _ensureInit();
    await _plugin.cancel(id: _restNotificationId);
  } catch (e) {
    debugPrint('rest notification cancel: $e');
  }
}

const _planDetails = NotificationDetails(
  android: AndroidNotificationDetails(
    'workout_plan',
    'План тренировок',
    channelDescription: 'Напоминания о запланированных тренировках',
    importance: Importance.high,
    priority: Priority.high,
  ),
  iOS: DarwinNotificationDetails(),
);

/// Напоминание о запланированной тренировке в назначенные дату и время.
Future<void> schedulePlanNotification(
    int planId, DateTime when, String title, String body) async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _ensureInit();
    final id = 2000 + planId;
    await _plugin.cancel(id: id);
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: _planDetails,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
      );
      lastScheduleMode = 'alarmClock';
    } on PlatformException {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: _planDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      lastScheduleMode = 'inexact';
    }
  } catch (e) {
    debugPrint('plan notification schedule: $e');
  }
}

Future<void> cancelPlanNotification(int planId) async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _ensureInit();
    await _plugin.cancel(id: 2000 + planId);
  } catch (e) {
    debugPrint('plan notification cancel: $e');
  }
}

/// Тестовое уведомление через 5 секунд — проверка доставки на устройстве.
/// Возвращает false, если запланировать не удалось ни одним режимом.
Future<bool> scheduleTestNotification() async {
  if (isFlutterTest || kIsWeb) return false;
  final when = DateTime.now().add(const Duration(seconds: 5));
  if (await _serviceSchedule(when)) return true;
  try {
    await _ensureInit();
    final scheduled = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    try {
      await _plugin.zonedSchedule(
        id: _testNotificationId,
        title: 'Тестовое уведомление',
        body: 'Уведомления работают',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
      );
      lastScheduleMode = 'alarmClock';
    } on PlatformException {
      await _plugin.zonedSchedule(
        id: _testNotificationId,
        title: 'Тестовое уведомление',
        body: 'Уведомления работают',
        scheduledDate: scheduled,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      lastScheduleMode = 'inexact';
    }
    return true;
  } catch (e) {
    debugPrint('test notification schedule: $e');
    return false;
  }
}

Future<bool> areNotificationsEnabled() async {
  if (isFlutterTest || kIsWeb) return false;
  try {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> canScheduleExactAlarms() async {
  if (isFlutterTest || kIsWeb) return false;
  try {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    return await android?.canScheduleExactNotifications() ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> requestNotificationPermission() async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _ensureInit();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
  } catch (e) {
    debugPrint('notification permission request: $e');
  }
}

Future<void> requestExactAlarmsPermission() async {
  if (isFlutterTest || kIsWeb) return;
  try {
    await _ensureInit();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestExactAlarmsPermission();
  } catch (e) {
    debugPrint('exact alarms permission request: $e');
  }
}

/// Стартовая синхронизация напоминаний: перепланирует все будущие планы
/// (восстановление после force-stop/перезагрузки/убийства процесса системой)
/// и отменяет «осиротевшие» уведомления удалённых планов.
Future<void> syncPlanNotifications(GymRepository repo) async {
  if (isFlutterTest || kIsWeb) return;
  try {
    final plans = await repo.allPlans();
    final programs = await repo.programs(includeArchived: true);
    final byId = {for (final p in programs) p.id: p};
    final currentIds = {for (final p in plans) p.id};
    final storedMax =
        int.tryParse(await repo.setting('scheduledPlanMaxId') ?? '') ?? 0;
    var maxId = storedMax;
    for (final id in currentIds) {
      if (id > maxId) maxId = id;
    }
    await _ensureInit();
    for (var id = 1; id <= maxId; id++) {
      if (!currentIds.contains(id)) {
        await _plugin.cancel(id: 2000 + id);
      }
    }
    final now = DateTime.now();
    for (final p in plans) {
      if (p.date.isBefore(now)) continue;
      final pr = byId[p.programId];
      final dayName = pr != null && p.dayIndex >= 0 &&
              p.dayIndex < pr.days.length
          ? pr.days[p.dayIndex].name
          : 'день ${p.dayIndex + 1}';
      await schedulePlanNotification(
        p.id,
        p.date,
        'Тренировка запланирована',
        '${pr?.name ?? p.programId} • неделя ${p.week} • $dayName',
      );
    }
    await repo.setSetting('scheduledPlanMaxId', '$maxId');
  } catch (e) {
    debugPrint('plan notifications sync: $e');
  }
}
